--!nonstrict
-- Bar [[widget]] entry — inherits bar's native glyph size and healthy icon
-- color so it blends with network/battery/tailscale. Left-click opens the
-- attached panel; right-click refreshes immediately.

local fmt = require("./format.luau")

local PANEL_ID = "sroberts/backup-status:panel"
local tr = noctalia.tr

-- Derive glyph from mount state and tint from health state so combinations
-- like "stale + unplugged" communicate both facts at a glance. Healthy states
-- leave color nil to inherit the bar's native widget foreground.
local function appearance(state: string, mounted: boolean): (string, string?)
  if state == "running" or state == "authenticating" then
    return "refresh", "primary"
  elseif state == "loading" then
    return "database", "on_surface_variant"
  elseif state == "error" then
    return "database-x", "error"
  elseif state == "stale" or state == "never" then
    return mounted and "database" or "database-off", "tertiary"
  elseif state == "unmounted" then
    return "database-off", "on_surface_variant"
  end
  return "database", nil
end

local function render()
  local state = tostring(noctalia.state.get("state") or "loading")
  local mounted = noctalia.state.get("mounted") == true
  local disk = noctalia.state.get("disk")
  local lastEpoch = tonumber(noctalia.state.get("last_backup_epoch")) or 0
  local nextRun = fmt.nextRun(tostring(noctalia.state.get("next_run") or ""))

  local glyphName, color = appearance(state, mounted)
  local showAge = noctalia.getConfig("show_age") == true
  local isVertical = barWidget.isVertical()
  local container = isVertical and ui.column or ui.row
  local layout = { gap = 4, align = "center" }
  if isVertical then
    layout.paddingV = 4
  else
    layout.paddingH = 4
  end

  local children = {
    ui.glyph({
      name = glyphName,
      color = color,
    }),
  }
  if showAge then
    local labelText = (state == "running" or state == "authenticating" or state == "loading")
        and "…"
      or fmt.ageCompact(lastEpoch)
    table.insert(children, ui.label({
      text = labelText,
      color = color,
    }))
  end

  barWidget.render(container(layout, children))

  -- Structured tooltip on hover.
  local lastVal = tr("tooltip.never")
  if state == "loading" then
    lastVal = tr("tooltip.checking")
  elseif lastEpoch > 0 then
    lastVal = `{fmt.ageLong(lastEpoch)} ({fmt.timeShort(lastEpoch)})`
  end

  local driveVal = tr("tooltip.not_mounted")
  if state == "loading" then
    driveVal = tr("tooltip.checking")
  elseif mounted then
    if type(disk) == "table" and type(disk.availableBytes) == "number" then
      driveVal = tr("tooltip.mounted_free", { free = fmt.bytes(disk.availableBytes) })
    else
      driveVal = tr("tooltip.mounted")
    end
  end

  local rows = {
    { key = tr("tooltip.status"), value = tr(`status.{state}`) },
    { key = tr("tooltip.last_backup"), value = lastVal },
    { key = tr("tooltip.drive"), value = driveVal },
  }
  if nextRun ~= "" then
    table.insert(rows, { key = tr("tooltip.next_run"), value = nextRun })
  end
  barWidget.setTooltip(rows)
end

noctalia.state.watch("status_rev", function()
  render()
end)

render()

function update()
  -- Keep the relative age text fresh between service polls.
  noctalia.setUpdateInterval(30000)
  render()
end

function onClick()
  noctalia.togglePanel(PANEL_ID)
end

function onRightClick()
  noctalia.state.set("refresh_requested", (tonumber(noctalia.state.get("refresh_requested")) or 0) + 1)
end

function onConfigChanged()
  render()
end
