# shellcheck shell=bash
if on_ac; then
  echo "on AC — skipping idle suspend" >&2
  exit 0
fi
exec systemctl suspend-then-hibernate
