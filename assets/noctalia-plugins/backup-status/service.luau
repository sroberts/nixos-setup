--!nonstrict
-- Headless [[service]] entry — polls systemd + mountpoint for the restic
-- backup unit, refreshes journalctl snapshot metadata only when the unit's
-- ExecMainExitTimestamp changes (or on startup / explicit refresh), and
-- triggers on-demand backups via Polkit-backed `systemctl start --no-block`.
--
-- Published state keys (status_rev is always updated LAST for atomic reads):
--   mounted            boolean
--   disk               { usagePercent, totalBytes, freeBytes, availableBytes }?
--   running            boolean
--   authenticating     boolean (Polkit prompt in flight before systemd starts)
--   state              "loading" | "authenticating" | "running" | "ok" | "partial" | "stale" | "error" | "never" | "unmounted"
--   last_backup_epoch  number (Unix seconds of last `snapshot <id> saved`, 0 if none)
--   last_snapshot_id   string
--   last_added         string (e.g. "3.808 MiB (366.018 KiB stored)")
--   last_warning       string (actionable error/warning detail from latest run)
--   next_run           string (raw NextElapseUSecRealtime from timer)
--   timer_active       boolean
--   exit_status        number
--   service_result     string
--   trigger_error      string
--   service_unit       string
--   mount_path         string
--   status_rev         number
--
-- Consumed state keys:
--   refresh_requested  monotonic nonce bumped by panel refresh / reopen / right-click
--   trigger_requested  monotonic nonce bumped by panel "Back up now"

local ACTIVE_POLL_MS = 3000
local DEFAULT_INTERVAL_S = 30
local MIN_INTERVAL_S = 5
local DEFAULT_STALE_H = 24
local CMD_TIMEOUT_MS = 10000
local START_TIMEOUT_MS = 60000

local tr = noctalia.tr

local polling = false
local pollGeneration = 0
local triggerInFlight = false
local triggeredBackup = false
local prevRunning = false
local prevSnapshotId = ""
local hasPolledJournal = false
local lastSeenExitTs = ""
local statusRev = 0

local lastRefreshNonce = tonumber(noctalia.state.get("refresh_requested")) or 0
local lastTriggerNonce = tonumber(noctalia.state.get("trigger_requested")) or 0

local function cfgString(key: string, fallback: string): string
  local v = noctalia.getConfig(key)
  if type(v) == "string" then
    local t = noctalia.string.trim(v)
    if t ~= "" then
      return t
    end
  end
  return fallback
end

local function readIntervalMs(): number
  local s = tonumber(noctalia.getConfig("refresh_interval")) or DEFAULT_INTERVAL_S
  return math.max(MIN_INTERVAL_S, s) * 1000
end

local function readStaleHours(): number
  local h = tonumber(noctalia.getConfig("stale_hours")) or DEFAULT_STALE_H
  return math.max(1, h)
end

local function parseKeyValues(text: string): { [string]: string }
  local out = {}
  for line in (text or ""):gmatch("[^\r\n]+") do
    local k, v = line:match("^([^=]+)=(.*)$")
    if k then
      out[k] = v
    end
  end
  return out
end

local function computeState(
  authenticating: boolean,
  running: boolean,
  mounted: boolean,
  lastEpoch: number,
  serviceResult: string,
  exitStatus: number
): string
  if authenticating then
    return "authenticating"
  end
  if running then
    return "running"
  end
  -- Restic exit code 3 means the snapshot was saved, with some unreadable files
  -- skipped (e.g. FUSE mounts). Treat any other non-zero exit as a real error.
  if serviceResult ~= "" and serviceResult ~= "success" and exitStatus ~= 0 and exitStatus ~= 3 then
    return "error"
  end
  if lastEpoch <= 0 then
    return mounted and "never" or "unmounted"
  end
  local nowSec = math.floor(noctalia.nowMs() / 1000)
  local ageHours = (nowSec - lastEpoch) / 3600
  if ageHours >= readStaleHours() then
    return "stale"
  end
  if not mounted then
    return "unmounted"
  end
  if exitStatus == 3 then
    return "partial"
  end
  return "ok"
end

local function publish(snapshot: { [string]: any })
  for k, v in pairs(snapshot) do
    noctalia.state.set(k, v)
  end
  statusRev += 1
  noctalia.state.set("status_rev", statusRev)
end

local function startPoll(forceJournal: boolean?)
  if polling then
    return
  end

  local serviceUnit = cfgString("service_unit", "restic-backups-home.service")
  local timerUnit = cfgString("timer_unit", "restic-backups-home.timer")
  local mountPath = cfgString("mount_path", "/mnt/backup")

  if not noctalia.commandExists("systemctl") then
    publish({
      running = false,
      authenticating = false,
      state = "error",
      last_warning = tr("notify.systemctl_missing"),
      service_unit = serviceUnit,
      mount_path = mountPath,
    })
    return
  end

  polling = true
  pollGeneration += 1
  local gen = pollGeneration

  local phase1Pending = 3
  local svcProps: { [string]: string } = {}
  local timerProps: { [string]: string } = {}
  local mounted = false

  local lastEpoch = tonumber(noctalia.state.get("last_backup_epoch")) or 0
  local lastSnapshotId = tostring(noctalia.state.get("last_snapshot_id") or "")
  local lastAdded = tostring(noctalia.state.get("last_added") or "")
  local lastWarning = tostring(noctalia.state.get("last_warning") or "")

  local function finish(
    isRunning: boolean,
    serviceResult: string,
    exitStatus: number,
    timerActive: boolean,
    nextRun: string
  )
    polling = false

    -- Clear stale warnings once a clean (exit 0) backup completes.
    if exitStatus == 0 and serviceResult == "success" then
      lastWarning = ""
    end

    local disk = mounted and noctalia.diskStats(mountPath) or nil
    local state = computeState(triggerInFlight, isRunning, mounted, lastEpoch, serviceResult, exitStatus)

    noctalia.setUpdateInterval((isRunning or triggerInFlight) and ACTIVE_POLL_MS or readIntervalMs())

    -- Notify when a user-triggered backup transitions from running -> idle.
    local clearTriggerErr = false
    if prevRunning and not isRunning and not triggerInFlight and triggeredBackup then
      triggeredBackup = false
      clearTriggerErr = true
      if lastSnapshotId ~= "" and (lastSnapshotId ~= prevSnapshotId or exitStatus == 0 or exitStatus == 3) then
        if exitStatus == 3 then
          noctalia.notify(
            tr("notify.finished_partial_title"),
            tr("notify.finished_partial_body", { id = lastSnapshotId })
          )
        else
          noctalia.notify(tr("notify.finished_title"), tr("notify.finished_body", { id = lastSnapshotId }))
        end
      elseif state == "error" then
        noctalia.notifyError(tr("notify.failed_title"), tr("notify.failed_body", { unit = serviceUnit }))
      else
        noctalia.notify(tr("notify.finished_title"), tr("notify.finished_generic"))
      end
    end

    prevRunning = isRunning
    if lastSnapshotId ~= "" then
      prevSnapshotId = lastSnapshotId
    end

    local snapshot: { [string]: any } = {
      mounted = mounted,
      disk = disk,
      running = isRunning,
      authenticating = triggerInFlight,
      state = state,
      last_backup_epoch = lastEpoch,
      last_snapshot_id = lastSnapshotId,
      last_added = lastAdded,
      last_warning = lastWarning,
      next_run = nextRun,
      timer_active = timerActive,
      exit_status = exitStatus,
      service_result = serviceResult,
      service_unit = serviceUnit,
      mount_path = mountPath,
    }
    if clearTriggerErr or forceJournal == true then
      snapshot.trigger_error = ""
    end
    publish(snapshot)
  end

  local function runAsync(argv: { string }, onResult: (any) -> ())
    local started = noctalia.runAsync(argv, function(res)
      if gen ~= pollGeneration then
        return
      end
      onResult(res)
    end, CMD_TIMEOUT_MS)
    if not started then
      onResult({ exitCode = -1, stdout = "", stderr = "" })
    end
  end

  local function phase1Done()
    phase1Pending -= 1
    if phase1Pending > 0 then
      return
    end

    local activeState = svcProps["ActiveState"] or ""
    local isRunning = activeState == "activating" or activeState == "active"
    local serviceResult = svcProps["Result"] or ""
    local exitStatus = tonumber(svcProps["ExecMainStatus"]) or 0
    local exitTs = svcProps["ExecMainExitTimestamp"] or ""
    local timerActive = (timerProps["ActiveState"] or "") == "active"
    local nextRun = timerProps["NextElapseUSecRealtime"] or ""

    -- Only touch journalctl on first poll, manual refresh, or when systemd
    -- reports a new ExecMainExitTimestamp (avoids scanning journald every 30 s
    -- or every 3 s while a backup is in progress).
    local needJournal = (not hasPolledJournal)
      or (forceJournal == true)
      or (exitTs ~= "" and exitTs ~= lastSeenExitTs)
      or (prevRunning and not isRunning)

    if not needJournal or not noctalia.commandExists("journalctl") then
      finish(isRunning, serviceResult, exitStatus, timerActive, nextRun)
      return
    end

    hasPolledJournal = true
    if exitTs ~= "" then
      lastSeenExitTs = exitTs
    end

    local phase2Pending = 2
    local function phase2Done()
      phase2Pending -= 1
      if phase2Pending == 0 then
        finish(isRunning, serviceResult, exitStatus, timerActive, nextRun)
      end
    end

    -- 4. Last saved snapshot timestamp + id (bounded to 90 days; persists across
    --    reboots and drive unplugs).
    runAsync({
      "journalctl",
      "-u",
      serviceUnit,
      "--since",
      "-90 days",
      "-g",
      "snapshot [0-9a-f]+ saved",
      "-n",
      "1",
      "--no-pager",
      "-o",
      "json",
    }, function(res)
      if res.exitCode == 0 and res.stdout ~= "" then
        local firstLine = res.stdout:match("^[^\r\n]+")
        if firstLine then
          local decoded = noctalia.json.decode(firstLine)
          if type(decoded) == "table" then
            local usec = tonumber(decoded.__REALTIME_TIMESTAMP)
            if usec and usec > 0 then
              lastEpoch = math.floor(usec / 1000000)
            end
            local msg = tostring(decoded.MESSAGE or "")
            local id = msg:match("snapshot ([0-9a-f]+) saved")
            if id then
              lastSnapshotId = id
            end
          end
        end
      end
      phase2Done()
    end)

    -- 5. Recent journal lines: keep the specific error cause (e.g. lstat path)
    --    over restic's generic "at least one source file could not be read"
    --    summary, and preserve lastAdded when recent lines are condition-skips.
    runAsync({
      "journalctl",
      "-u",
      serviceUnit,
      "-n",
      "25",
      "--no-pager",
      "-o",
      "cat",
    }, function(res)
      if res.exitCode == 0 and res.stdout ~= "" then
        local foundAdded = ""
        local specificErr = ""
        local genericWarn = ""
        for line in res.stdout:gmatch("[^\r\n]+") do
          local added = line:match("Added to the repository:%s*(.+)$")
          if added then
            foundAdded = noctalia.string.trim(added)
          end
          local errMsg = line:match("^error:%s*(.+)$")
          if errMsg then
            specificErr = noctalia.string.trim(errMsg)
          else
            local warnMsg = line:match("^Warning:%s*(.+)$")
            if warnMsg then
              genericWarn = noctalia.string.trim(warnMsg)
            end
          end
        end
        if foundAdded ~= "" then
          lastAdded = foundAdded
        end
        if specificErr ~= "" then
          lastWarning = specificErr
        elseif genericWarn ~= "" then
          lastWarning = genericWarn
        end
      end
      phase2Done()
    end)
  end

  -- 1. Service properties
  runAsync({
    "systemctl",
    "show",
    serviceUnit,
    "--property=ActiveState,SubState,Result,ExecMainExitTimestamp,ExecMainStatus,ConditionResult",
  }, function(res)
    if res.exitCode == 0 then
      svcProps = parseKeyValues(res.stdout)
    end
    phase1Done()
  end)

  -- 2. Timer properties
  runAsync({
    "systemctl",
    "show",
    timerUnit,
    "--property=ActiveState,NextElapseUSecRealtime,LastTriggerUSec",
  }, function(res)
    if res.exitCode == 0 then
      timerProps = parseKeyValues(res.stdout)
    end
    phase1Done()
  end)

  -- 3. Mountpoint check
  if noctalia.commandExists("mountpoint") then
    runAsync({ "mountpoint", "-q", mountPath }, function(res)
      mounted = (res.exitCode == 0)
      phase1Done()
    end)
  else
    mounted = noctalia.diskStats(mountPath) ~= nil
    phase1Done()
  end
end

local function restartPoll(forceJournal: boolean?)
  if polling then
    polling = false
    pollGeneration += 1
  end
  startPoll(forceJournal)
end

local function triggerBackup()
  local serviceUnit = cfgString("service_unit", "restic-backups-home.service")
  local mountPath = cfgString("mount_path", "/mnt/backup")

  if triggerInFlight or noctalia.state.get("running") == true then
    return
  end

  if noctalia.state.get("mounted") ~= true then
    noctalia.notify(tr("notify.skipped_title"), tr("notify.skipped_body", { path = mountPath }))
    publish({ trigger_error = tr("notify.skipped_body", { path = mountPath }) })
    return
  end

  triggerInFlight = true
  triggeredBackup = true
  noctalia.setUpdateInterval(ACTIVE_POLL_MS)
  publish({
    authenticating = true,
    state = "authenticating",
    trigger_error = "",
  })

  local started = noctalia.runAsync({ "systemctl", "start", "--no-block", serviceUnit }, function(res)
    triggerInFlight = false
    if res.exitCode == 0 then
      prevRunning = true
      noctalia.notify(tr("notify.started_title"), tr("notify.started_body", { path = mountPath }))
      publish({
        authenticating = false,
        running = true,
        state = "running",
      })
      restartPoll(false)
    else
      triggeredBackup = false
      prevRunning = false
      noctalia.setUpdateInterval(readIntervalMs())
      local errLine = noctalia.string.trim(res.stderr or ""):match("^[^\r\n]+") or `systemctl exited {res.exitCode}`
      local lower = errLine:lower()
      if lower:find("dismiss", 1, true) or lower:find("cancel", 1, true) or lower:find("authentication", 1, true) then
        publish({ authenticating = false, trigger_error = tr("notify.auth_cancelled") })
      else
        noctalia.notifyError(tr("notify.start_failed_title"), errLine)
        publish({ authenticating = false, trigger_error = errLine })
      end
      restartPoll(false)
    end
  end, START_TIMEOUT_MS)

  if not started then
    triggerInFlight = false
    triggeredBackup = false
    prevRunning = false
    noctalia.setUpdateInterval(readIntervalMs())
    noctalia.notifyError(tr("notify.start_failed_title"), tr("notify.systemctl_missing"))
    publish({ authenticating = false, trigger_error = tr("notify.systemctl_missing") })
  end
end

noctalia.setUpdateInterval(readIntervalMs())

if noctalia.state.get("status_rev") == nil then
  publish({
    mounted = false,
    disk = nil,
    running = false,
    authenticating = false,
    state = "loading",
    last_backup_epoch = 0,
    last_snapshot_id = "",
    last_added = "",
    last_warning = "",
    next_run = "",
    timer_active = false,
    exit_status = 0,
    service_result = "",
    trigger_error = "",
    service_unit = cfgString("service_unit", "restic-backups-home.service"),
    mount_path = cfgString("mount_path", "/mnt/backup"),
  })
end

noctalia.state.watch("refresh_requested", function(val)
  local n = tonumber(val) or 0
  if n ~= lastRefreshNonce then
    lastRefreshNonce = n
    restartPoll(true)
  end
end)

noctalia.state.watch("trigger_requested", function(val)
  local n = tonumber(val) or 0
  if n ~= lastTriggerNonce then
    lastTriggerNonce = n
    triggerBackup()
  end
end)

startPoll(true)

function update()
  startPoll(false)
end

function onConfigChanged()
  hasPolledJournal = false
  lastSeenExitTs = ""
  noctalia.setUpdateInterval(readIntervalMs())
  restartPoll(true)
end

function onIpc(event, _payload)
  if event == "refresh" then
    restartPoll(true)
  elseif event == "run" then
    triggerBackup()
  end
end
