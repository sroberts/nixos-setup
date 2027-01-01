# shellcheck shell=bash
# Noctalia v5 dmenu picker for USBGuard devices (#254):
#   - Lists blocked devices first, then allowed devices
#   - Authorize blocked devices for the current session (`usbguard allow-device`)
#   - Block allowed devices (with confirmation so a stray Enter can't kill a dock)
#   - Copy a sanitized declarative rule (no serial/hash/port) for hosts/<host>/default.nix

notify() {
  noctalia msg notification-show "USBGuard" "$1" >/dev/null 2>&1 || true
}

pick_raw() {
  local choice
  choice=$(noctalia dmenu --prompt "$1") || return 1
  [ -n "$choice" ] || return 1
  printf '%s\n' "$choice"
}

pick_title() {
  local choice
  choice=$(pick_raw "$1") || return 1
  printf '%s\n' "${choice%%$'\t'*}"
}

confirm() {
  local answer
  answer=$(printf '%s\n' "Cancel" "$1" | pick_title "$1?") || return 1
  [ "$answer" = "$1" ]
}

describe_interfaces() {
  local raw=$1 tok label summary=""
  raw=${raw#\{}
  raw=${raw%\}}
  for tok in $raw; do
    case "$tok" in
      03:01:01) label="Keyboard" ;;
      03:01:02) label="Mouse" ;;
      03:*) label="HID" ;;
      08:*) label="Storage" ;;
      09:*) label="Hub" ;;
      02:* | 0a:*) label="Network" ;;
      0e:*) label="Video" ;;
      01:*) label="Audio" ;;
      0b:*) label="SmartCard" ;;
      06:*) label="Imaging" ;;
      e0:*) label="Wireless" ;;
      ff:*) label="Vendor" ;;
      *) label="${tok%:*}" ;;
    esac
    case ",$summary," in
      *",$label,"*) ;;
      *) summary="${summary:+$summary, }$label" ;;
    esac
  done
  printf '%s' "${summary:-USB}"
}

if ! raw_devices=$(usbguard list-devices 2>/dev/null); then
  notify "USBGuard is not running or IPC access is unavailable"
  exit 0
fi

if [ -z "$raw_devices" ]; then
  notify "No USB devices reported by USBGuard"
  exit 0
fi

declare -A dev_target dev_name dev_vidpid dev_rule
blocked_rows=()
allowed_rows=()

while IFS= read -r line; do
  [[ $line =~ ^([0-9]+):[[:space:]]+([a-z]+)[[:space:]]+(.*)$ ]] || continue
  id=${BASH_REMATCH[1]}
  target=${BASH_REMATCH[2]}
  rest=${BASH_REMATCH[3]}

  vidpid="unknown"
  name="Unknown USB device"
  has_name=0
  iface_raw=""

  if [[ $rest =~ (^|[[:space:]])id[[:space:]]+([0-9a-fA-F]{4}:[0-9a-fA-F]{4}) ]]; then
    vidpid=${BASH_REMATCH[2]}
  fi
  if [[ $rest =~ name[[:space:]]+\"([^\"]*)\" ]] && [ -n "${BASH_REMATCH[1]}" ]; then
    name=${BASH_REMATCH[1]}
    has_name=1
  fi
  if [[ $rest =~ with-interface[[:space:]]+(\{[[:space:]]*[^}]+\}|[0-9a-fA-F]{2}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}) ]]; then
    iface_raw=${BASH_REMATCH[1]}
  fi

  # Build a sanitized declarative rule (no serial, hash, parent-hash, or port).
  sanitized="allow id $vidpid"
  if [ "$has_name" -eq 1 ]; then
    sanitized+=" name \"$name\""
  fi
  if [ -n "$iface_raw" ]; then
    sanitized+=" with-interface $iface_raw"
  fi

  dev_target[$id]=$target
  dev_name[$id]=$name
  dev_vidpid[$id]=$vidpid
  dev_rule[$id]=$sanitized

  ifaces=$(describe_interfaces "$iface_raw")
  if [ "$target" = "allow" ]; then
    allowed_rows+=("[ALLOW] $name ($vidpid)"$'\t'"#$id · $ifaces · allowed")
  else
    blocked_rows+=("[BLOCKED] $name ($vidpid)"$'\t'"#$id · $ifaces · $target")
  fi
done <<<"$raw_devices"

rows=("${blocked_rows[@]}" "${allowed_rows[@]}")
[ "${#rows[@]}" -gt 0 ] || exit 0

selection=$(printf '%s\n' "${rows[@]}" | pick_raw "USB Devices (${#blocked_rows[@]} blocked)") || exit 0
subtitle=${selection#*$'\t'}
if [[ $subtitle =~ ^#([0-9]+) ]]; then
  chosen_id=${BASH_REMATCH[1]}
else
  notify "Unknown USB device selection"
  exit 0
fi

chosen_target=${dev_target[$chosen_id]:-}
chosen_name=${dev_name[$chosen_id]:-Unknown USB device}
chosen_vidpid=${dev_vidpid[$chosen_id]:-unknown}
chosen_rule=${dev_rule[$chosen_id]:-}
[ -n "$chosen_target" ] || exit 0

if [ "$chosen_target" = "allow" ]; then
  action=$(
    printf '%s\t%s\n' \
      "Copy declarative rule" "Copy sanitized allow rule (no serial/hash) to clipboard" \
      "Block device" "Revoke #$chosen_id ($chosen_vidpid) immediately" |
      pick_title "$chosen_name (#$chosen_id)"
  ) || exit 0
else
  action=$(
    printf '%s\t%s\n' \
      "Allow for this session" "Authorize #$chosen_id until unplug or reboot" \
      "Allow & copy declarative rule" "Authorize #$chosen_id and copy sanitized NixOS rule" \
      "Copy declarative rule" "Copy sanitized allow rule (no serial/hash) to clipboard" |
      pick_title "$chosen_name (#$chosen_id)"
  ) || exit 0
fi

case "$action" in
  "Allow for this session")
    if usbguard allow-device "$chosen_id"; then
      notify "Allowed $chosen_name ($chosen_vidpid) for this session"
    else
      notify "Failed to allow $chosen_name (#$chosen_id)"
    fi
    ;;
  "Allow & copy declarative rule")
    if usbguard allow-device "$chosen_id"; then
      printf '%s\n' "$chosen_rule" | wl-copy
      notify "Allowed $chosen_name & copied rule to clipboard"
    else
      notify "Failed to allow $chosen_name (#$chosen_id)"
    fi
    ;;
  "Copy declarative rule")
    printf '%s\n' "$chosen_rule" | wl-copy
    notify "Copied USBGuard rule for $chosen_name ($chosen_vidpid)"
    ;;
  "Block device")
    if confirm "Block $chosen_name (#$chosen_id)"; then
      if usbguard block-device "$chosen_id"; then
        notify "Blocked $chosen_name ($chosen_vidpid)"
      else
        notify "Failed to block $chosen_name (#$chosen_id)"
      fi
    fi
    ;;
  *)
    notify "Unknown action: $action"
    ;;
esac
