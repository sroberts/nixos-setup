# shellcheck shell=bash
# Invoked by `usbguard watch -w -e usbguard-notify` on every USBGuard IPC event.
# Notifies via Noctalia v5 ONLY when policy evaluation blocks or rejects a
# device, keeping allowed hubs/peripherals and suspend-resume silent (#254).

signal=${USBGUARD_IPC_SIGNAL:-}
target=${USBGUARD_DEVICE_TARGET_NEW:-}
rule=${USBGUARD_DEVICE_RULE:-}

[ "$signal" = "Device.PolicyApplied" ] || exit 0
case "$target" in
  block | reject) ;;
  *) exit 0 ;;
esac

vidpid="unknown"
name="Unknown USB device"
iface_raw=""

if [[ $rule =~ (^|[[:space:]])id[[:space:]]+([0-9a-fA-F]{4}:[0-9a-fA-F]{4}) ]]; then
  vidpid=${BASH_REMATCH[2]}
fi
if [[ $rule =~ name[[:space:]]+\"([^\"]*)\" ]] && [ -n "${BASH_REMATCH[1]}" ]; then
  name=${BASH_REMATCH[1]}
fi
if [[ $rule =~ with-interface[[:space:]]+(\{[[:space:]]*[^}]+\}|[0-9a-fA-F]{2}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}) ]]; then
  iface_raw=${BASH_REMATCH[1]}
fi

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

ifaces=$(describe_interfaces "$iface_raw")
body="$name ($vidpid · $ifaces) — press Mod+Alt+U to review"

noctalia msg notification-show "USBGuard Blocked" "$body" >/dev/null 2>&1 || true
