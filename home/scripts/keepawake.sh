# shellcheck shell=bash
what="sleep:handle-lid-switch"
unit="keepawake.service"

is_on() { systemctl --user is-active --quiet "$unit"; }

notify() {
  # Best effort: no notification daemon (e.g. over ssh) is not an error.
  notify-send --app-name=keepawake "$@" 2>/dev/null || true
}

turn_on() {
  if is_on; then
    echo "keepawake: already on"
    return 0
  fi
  systemctl --user reset-failed "$unit" 2>/dev/null || true
  systemd-run --user --quiet --collect --unit="$unit" \
    --description="keepawake: block sleep + lid-switch suspend (lock still runs)" \
    systemd-inhibit --what="$what" --who=keepawake \
      --why="keep-awake toggle (Mod+Alt+I)" --mode=block \
      sleep infinity
  echo "keepawake: on"
  notify "Keep-awake on" "No sleep or lid-close suspend. The screen still locks."
}

turn_off() {
  if ! is_on; then
    echo "keepawake: already off"
    return 0
  fi
  systemctl --user stop "$unit"
  echo "keepawake: off"
  notify "Keep-awake off" "Normal idle sleep and lid-close suspend restored."
}

usage() {
  echo "usage: keepawake <cmd…> | --toggle | --on | --off | --status" >&2
  exit 2
}

case "${1:-}" in
  "") usage ;;
  --toggle)
    if is_on; then turn_off; else turn_on; fi
    exit 0
    ;;
  --on) turn_on; exit 0 ;;
  --off) turn_off; exit 0 ;;
  --status)
    if is_on; then echo "keepawake: on"; else echo "keepawake: off"; fi
    exit 0
    ;;
  --) shift ;; # `keepawake -- -cmd` runs a command whose name starts with -
  -*) usage ;;
esac

[ "$#" -gt 0 ] || usage
# Wrapper mode. systemd-inhibit exits with the command's own status, so
# this is transparent in scripts and `&&` chains.
exec systemd-inhibit --what="$what" --who=keepawake --why="$*" --mode=block "$@"
