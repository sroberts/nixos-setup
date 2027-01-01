# shellcheck shell=bash
case "$(active_compositor)" in
  niri)
    browsers() {
      niri msg -j windows | jq '[ .[] | select(.app_id == "chromium-browser") ]'
    }

    if [ "$(browsers | jq length)" -eq 0 ]; then
      exec chromium "$@"
    fi

    chromium "$@"
    target=$(browsers | jq -r '
      max_by(.focus_timestamp // { secs: 0, nanos: 0 } | [.secs, .nanos]) | .id
    ')
    exec niri msg action focus-window --id "$target"
    ;;
  umbriel)
    browsers() {
      umbriel windows --json | jq '[ .[] | select(.app_id == "chromium-browser") ]'
    }

    if [ "$(browsers | jq length)" -eq 0 ]; then
      exec chromium "$@"
    fi

    chromium "$@"
    target=$(browsers | jq -r '
      (map(select(.active)) | first)
      // (map(select(.focused)) | first)
      // first
      | .id // empty
    ')
    if [ -n "$target" ]; then
      exec umbriel msg window-focus "$target"
    fi
    ;;
  *)
    exec chromium "$@"
    ;;
esac
