# shellcheck shell=bash
# Offline Wayland screen OCR (#284): select a screen region with slurp,
# capture with grim, run tesseract (English), copy the extracted text to the
# Wayland clipboard, and show a Noctalia v5 notification with a preview.

notify() {
  noctalia msg notification-show "$1" "$2" >/dev/null 2>&1 || true
}

# Cancel (Esc in slurp) is a clean no-op.
region=$(slurp) || exit 0
[ -n "$region" ] || exit 0

text=$(
  grim -g "$region" - |
    tesseract stdin stdout -l eng --psm 6 2>/dev/null |
    sed -e 's/[[:space:]]*$//'
) || {
  notify "Screen OCR" "Capture or OCR failed"
  exit 1
}

# Strip leading/trailing blank lines while preserving internal line breaks.
trimmed=$(printf '%s\n' "$text" | awk '
  NF { found=1 }
  found { buf = buf (buf ? "\n" : "") $0; last = buf }
  END { if (found) print last }
')
# Remove any trailing blank lines from buf cleanly via reverse-trim
trimmed=$(printf '%s' "$trimmed" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}')

if [ -z "$trimmed" ]; then
  notify "Screen OCR" "No text detected in selection"
  exit 0
fi

printf '%s' "$trimmed" | wl-copy

preview=$(printf '%s' "$trimmed" | tr '\n' ' ' | sed 's/  */ /g')
if [ "${#preview}" -gt 120 ]; then
  preview="${preview:0:117}..."
fi
notify "Screen OCR (copied)" "$preview"
