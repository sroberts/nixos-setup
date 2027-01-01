# shellcheck shell=bash
if on_ac; then
  screensaver=900 lock=1200 screen_off=1260
else
  screensaver=300 lock=600 screen_off=660
fi
noctalia msg config-set idle.behavior.screensaver.timeout "$screensaver"
noctalia msg config-set idle.behavior.lock.timeout "$lock"
noctalia msg config-set idle.behavior.screen-off.timeout "$screen_off"
