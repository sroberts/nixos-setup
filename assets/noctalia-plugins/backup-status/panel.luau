--!nonstrict
-- Attached [[panel]] entry — restrained Time Machine-style popover: last backup
-- age + time, drive capacity, next run, and Back up now / Logs actions.

local fmt = require("./format.luau")

local tr = noctalia.tr
local isOpen = false

local BADGE_COLOR = {
  loading = "on_surface_variant",
  authenticating = "primary",
  running = "primary",
  ok = "primary",
  partial = "tertiary",
  stale = "tertiary",
  never = "tertiary",
  error = "error",
  unmounted = "on_surface_variant",
}

local function badge(text: string, color: string)
  return ui.row({
    fill = `{color}/0.16`,
    border = `{color}/0.28`,
    borderWidth = 1,
    radius = 8,
    paddingH = 7,
    paddingV = 2,
    align = "center",
  }, {
    ui.label({ text = text, fontSize = 11, fontWeight = "medium", color = color }),
  })
end

local function quoteShell(s: string): string
  return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function render()
  if not isOpen then
    return
  end

  local state = tostring(noctalia.state.get("state") or "loading")
  local authenticating = noctalia.state.get("authenticating") == true
  local running = noctalia.state.get("running") == true
  local busy = authenticating or running
  local mounted = noctalia.state.get("mounted") == true
  local disk = noctalia.state.get("disk")
  local lastEpoch = tonumber(noctalia.state.get("last_backup_epoch")) or 0
  local lastWarning = tostring(noctalia.state.get("last_warning") or "")
  local triggerError = tostring(noctalia.state.get("trigger_error") or "")
  local timerActive = noctalia.state.get("timer_active") == true
  local nextRun = fmt.nextRun(tostring(noctalia.state.get("next_run") or ""))
  local serviceUnit = tostring(noctalia.state.get("service_unit") or "restic-backups-home.service")
  local mountPath = tostring(noctalia.state.get("mount_path") or "/mnt/backup")

  local badgeColor = BADGE_COLOR[state] or "on_surface_variant"

  local heroText = tr("panel.never")
  if state == "loading" then
    heroText = tr("panel.checking")
  elseif lastEpoch > 0 then
    heroText = fmt.ageLong(lastEpoch)
  end

  local driveRight = tr("panel.not_mounted")
  if mounted then
    if type(disk) == "table" and type(disk.availableBytes) == "number" then
      driveRight = tr("panel.free", { free = fmt.bytes(disk.availableBytes) })
    else
      driveRight = tr("panel.mounted")
    end
  end

  local actionText = tr("panel.backup_now")
  if authenticating then
    actionText = tr("panel.awaiting_auth")
  elseif running then
    actionText = tr("panel.backing_up")
  end

  local children = {
    -- Header
    ui.row({ align = "center", justify = "space_between", gap = 8 }, {
      ui.row({ align = "center", gap = 8, flexGrow = 1 }, {
        ui.glyph({ name = "database", size = 16, color = "primary" }),
        ui.label({ text = tr("title"), fontSize = 15, fontWeight = "bold", color = "on_surface" }),
        badge(tr(`status.{state}`), badgeColor),
      }),
      ui.button({
        glyph = "refresh",
        variant = "ghost",
        controlSize = "sm",
        tooltip = tr("panel.refresh_tooltip"),
        onClick = function()
          noctalia.state.set("refresh_requested", (tonumber(noctalia.state.get("refresh_requested")) or 0) + 1)
        end,
      }),
      ui.button({
        glyph = "close",
        variant = "ghost",
        controlSize = "sm",
        onClick = panel.close,
      }),
    }),

    ui.separator({ thickness = 1, color = "outline_variant/0.35", spacing = 0 }),

    -- Last backup: relative age + compact timestamp on one row
    ui.row({ align = "center", justify = "space_between", gap = 8 }, {
      ui.label({
        text = heroText,
        fontSize = state == "loading" and 14 or 19,
        fontWeight = "bold",
        color = state == "loading" and "on_surface_variant" or "on_surface",
      }),
      ui.label({
        text = lastEpoch > 0 and fmt.timeCompact(lastEpoch) or "",
        fontSize = 12,
        color = "on_surface_variant",
      }),
    }),
  }

  -- Only show an inline diagnostic line when something actually needs attention.
  if state == "partial" then
    table.insert(children, ui.label({
      text = lastWarning ~= "" and lastWarning or tr("panel.partial_generic"),
      fontSize = 11,
      color = "tertiary",
      maxLines = 1,
    }))
  elseif state == "error" and lastWarning ~= "" then
    table.insert(children, ui.label({
      text = lastWarning,
      fontSize = 11,
      color = "error",
      maxLines = 1,
    }))
  end

  -- Drive row + hairline capacity bar
  table.insert(children, ui.row({ align = "center", justify = "space_between", gap = 8 }, {
    ui.label({
      text = mountPath,
      fontSize = 12,
      color = "on_surface_variant",
    }),
    ui.label({
      text = driveRight,
      fontSize = 12,
      fontWeight = mounted and "medium" or "normal",
      color = mounted and "on_surface" or "on_surface_variant",
    }),
  }))

  if mounted and type(disk) == "table" and type(disk.totalBytes) == "number" and disk.totalBytes > 0 then
    local usedPct = math.clamp((tonumber(disk.usagePercent) or 0) / 100, 0, 1)
    table.insert(children, ui.progress({
      height = 4,
      progress = usedPct,
      fill = usedPct >= 0.9 and "error" or "primary",
      track = "surface_container_highest",
      radius = 2,
    }))
  end

  if timerActive and nextRun ~= "" then
    table.insert(children, ui.row({ align = "center", justify = "space_between", gap = 8 }, {
      ui.label({ text = tr("panel.next_run"), fontSize = 12, color = "on_surface_variant" }),
      ui.label({ text = nextRun, fontSize = 12, color = "on_surface" }),
    }))
  end

  if triggerError ~= "" then
    table.insert(children, ui.label({
      text = triggerError,
      fontSize = 11,
      color = "error",
      maxLines = 1,
    }))
  end

  table.insert(children, ui.spacer({ flexGrow = 1 }))

  -- Actions
  table.insert(children, ui.row({ gap = 8, align = "center" }, {
    ui.button({
      key = "backup-now",
      text = actionText,
      glyph = busy and "refresh" or "player-play",
      variant = "primary",
      controlSize = "sm",
      enabled = mounted and not busy,
      flexGrow = 1,
      onClick = function()
        noctalia.state.set("trigger_requested", (tonumber(noctalia.state.get("trigger_requested")) or 0) + 1)
      end,
    }),
    ui.button({
      key = "view-logs",
      text = tr("panel.logs"),
      glyph = "terminal",
      variant = "outline",
      controlSize = "sm",
      tooltip = tr("panel.logs_tooltip"),
      onClick = function()
        noctalia.runInTerminal(`journalctl -u {quoteShell(serviceUnit)} -n 100 -e`)
        panel.close()
      end,
    }),
  }))

  panel.render(ui.column({
    flexGrow = 1,
    padding = 14,
    gap = 10,
    align = "stretch",
  }, children))
end

noctalia.state.watch("status_rev", function()
  render()
end)

function onOpen(_context)
  isOpen = true
  noctalia.state.set("refresh_requested", (tonumber(noctalia.state.get("refresh_requested")) or 0) + 1)
  render()
end

function onClose()
  isOpen = false
end
