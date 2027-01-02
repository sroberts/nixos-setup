# shellcheck shell=bash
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
