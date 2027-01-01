# shellcheck shell=bash
if on_ac; then
  screensaver=900 lock=1200 screen_off=1260
  # Restore balanced on AC if we dropped to power-saver on battery, while
  # leaving an explicit manual `performance` selection untouched.
  current=$(powerprofilesctl get 2>/dev/null || true)
  if [ -z "$current" ] || [ "$current" = "power-saver" ]; then
    noctalia msg power-set balanced || true
  fi
else
  screensaver=300 lock=600 screen_off=660
  noctalia msg power-set power-saver || true
fi
noctalia msg config-set idle.behavior.screensaver.timeout "$screensaver"
noctalia msg config-set idle.behavior.lock.timeout "$lock"
noctalia msg config-set idle.behavior.screen-off.timeout "$screen_off"
