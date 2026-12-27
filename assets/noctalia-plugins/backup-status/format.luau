--!nonstrict
-- Shared formatting helpers for bar.luau and panel.luau.

local M = {}

function M.ageLong(epoch: number): string
  if type(epoch) ~= "number" or epoch <= 0 then
    return "Never"
  end
  local nowSec = math.floor(noctalia.nowMs() / 1000)
  local diff = math.max(0, nowSec - epoch)
  if diff < 60 then
    return "Just now"
  elseif diff < 3600 then
    local mins = math.floor(diff / 60)
    return `{mins}m ago`
  elseif diff < 86400 then
    local hrs = math.floor(diff / 3600)
    local mins = math.floor((diff % 3600) / 60)
    if mins > 0 and hrs < 6 then
      return `{hrs}h {mins}m ago`
    end
    return `{hrs}h ago`
  else
    local days = math.floor(diff / 86400)
    return `{days}d ago`
  end
end

function M.ageCompact(epoch: number): string
  if type(epoch) ~= "number" or epoch <= 0 then
    return "--"
  end
  local nowSec = math.floor(noctalia.nowMs() / 1000)
  local diff = math.max(0, nowSec - epoch)
  if diff < 60 then
    return "<1m"
  elseif diff < 3600 then
    return `{math.floor(diff / 60)}m`
  elseif diff < 86400 then
    return `{math.floor(diff / 3600)}h`
  else
    return `{math.floor(diff / 86400)}d`
  end
end

function M.bytes(n: number): string
  if type(n) ~= "number" or n < 0 then
    return "?"
  end
  local units = { "B", "KB", "MB", "GB", "TB" }
  local idx = 1
  local val = n
  while val >= 1024 and idx < #units do
    val /= 1024
    idx += 1
  end
  if idx >= 4 then
    return string.format("%.1f %s", val, units[idx])
  end
  return string.format("%.0f %s", val, units[idx])
end

function M.timestamp(epoch: number): string
  if type(epoch) ~= "number" or epoch <= 0 then
    return ""
  end
  return noctalia.formatTime("%a %b %d, %H:%M", epoch)
end

function M.timeShort(epoch: number): string
  if type(epoch) ~= "number" or epoch <= 0 then
    return ""
  end
  return noctalia.formatTime("%H:%M", epoch)
end

-- "00:00" when today, "Dec 23, 22:00" on earlier days.
function M.timeCompact(epoch: number): string
  if type(epoch) ~= "number" or epoch <= 0 then
    return ""
  end
  if noctalia.formatTime("%Y-%m-%d", epoch) == noctalia.formatTime("%Y-%m-%d") then
    return noctalia.formatTime("%H:%M", epoch)
  end
  return noctalia.formatTime("%b %d, %H:%M", epoch)
end

-- Extract "HH:MM" (or date+time if not today) from systemd's
-- NextElapseUSecRealtime string, e.g. "Thu 2026-12-24 01:00:00 EST".
function M.nextRun(raw: string): string
  if type(raw) ~= "string" or raw == "" or raw == "n/a" then
    return ""
  end
  local datePart, hm = raw:match("(%d%d%d%d%-%d%d%-%d%d)%s+(%d%d:%d%d)")
  if not hm then
    return raw
  end
  local today = noctalia.formatTime("%Y-%m-%d")
  if datePart == today then
    return hm
  end
  return `{datePart} {hm}`
end

return M
