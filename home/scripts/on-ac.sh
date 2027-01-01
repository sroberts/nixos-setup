# shellcheck shell=bash
# Shared helper: returns 0 when on AC power (or on a desktop with no Mains
# supply and no Battery), 1 when running on battery.
on_ac() {
  found_mains=0
  found_battery=0
  for ps in /sys/class/power_supply/*; do
    [ -r "$ps/type" ] || continue
    case "$(cat "$ps/type")" in
      Mains)
        found_mains=1
        [ -r "$ps/online" ] || continue
        [ "$(cat "$ps/online")" = "1" ] && return 0
        ;;
      Battery) found_battery=1 ;;
    esac
  done
  # No mains and no battery => desktop; treat as always on AC.
  [ "$found_mains" = "0" ] && [ "$found_battery" = "0" ] && return 0
  return 1
}
