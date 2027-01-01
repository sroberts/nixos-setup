# shellcheck shell=bash
notify() {
  noctalia msg notification-show "System" "$1" >/dev/null 2>&1 || true
}

# pick PROMPT — read items on stdin, print the chosen TITLE (subtitle
# stripped). Non-zero exit on cancel, which callers turn into a no-op.
pick() {
  local choice
  choice=$(noctalia dmenu --prompt "$1") || return 1
  [ -n "$choice" ] || return 1
  printf '%s\n' "${choice%%$'\t'*}"
}

# Second-chance prompt for the actions that end the session. A stray
# Enter in a fuzzy list shouldn't be able to reboot the machine.
confirm() {
  local answer
  answer=$(printf '%s\n' "Cancel" "$1" | pick "$1?") || return 1
  [ "$answer" = "$1" ]
}

comp=$(active_compositor)
profile=$(powerprofilesctl get 2>/dev/null || echo unknown)

choice=$(
  printf '%s\t%s\n' \
    "Quick Ask" "Ask local Ollama first, one key to hand off to Claude (Mod+Alt+A)" \
    "Lock" "Lock the session now" \
    "Screensaver" "Start the screensaver now (any key exits)" \
    "Show keybinds" "Compositor hotkey overlay (also Mod+Shift+/)" \
    "Displays" "Umbriel display arrangement, scale & refresh rate" \
    "Notes" "Toggle Noctalia quick notes panel (or /nt in launcher)" \
    "Wallpaper depth" "Manage foreground depth masks for desktop widgets" \
    "Power profile" "Currently: $profile" \
    "USB devices" "Approve, block, or copy USBGuard rules (Mod+Alt+U)" \
    "Screen OCR" "Copy text from a screen region offline (Mod+Alt+Shift+S)" \
    "Night light" "Override colour temperature or toggle schedule" \
    "Toggle keep-awake" "Block sleep for long jobs; still locks + screen-off" \
    "Run backup now" "restic to the USB drive (asks for admin auth)" \
    "Open nixos-setup" "Terminal in ~/nixos-setup" \
    "Suspend" "Suspend, hibernating after the usual delay" \
    "Log out" "Quit $comp" \
    "Reboot" "Restart the machine" \
    "Power off" "Shut down the machine" |
    pick "System"
) || exit 0

case "$choice" in
  "Quick Ask")
    exec quick-ask --window
    ;;
  "Lock")
    exec noctalia msg session lock
    ;;
  "Screensaver")
    exec screensaver
    ;;
  "Show keybinds")
    case "$comp" in
      umbriel) exec noctalia msg panel-toggle soul/umbriel-keybinds:panel ;;
      *) exec niri msg action show-hotkey-overlay ;;
    esac
    ;;
  "Displays")
    exec noctalia msg panel-toggle prponkshe/umbriel-displays:panel
    ;;
  "Notes")
    exec noctalia msg panel-toggle noctalia/notes:panel
    ;;
  "Wallpaper depth")
    exec noctalia msg panel-toggle noctalia/wallpaper_depth:manager
    ;;
  "Power profile")
    # Through Noctalia rather than powerprofilesctl so its bar widget
    # and OSD stay in step with the change.
    new=$(
      printf '%s\n' performance balanced power-saver | pick "Power profile ($profile)"
    ) || exit 0
    case "$new" in
      performance | balanced | power-saver)
        noctalia msg power-set "$new"
        notify "Power profile: $new"
        ;;
      *) notify "Unknown power profile: $new" ;;
    esac
    ;;
  "USB devices")
    exec usbguard-menu
    ;;
  "Screen OCR")
    exec screen-ocr
    ;;
  "Night light")
    # Manual temperature overrides (Noctalia v5.7+ nightlight-temperature-set
    # / nightlight-temperature-clear) plus schedule/forced toggles.
    nl=$(
      printf '%s\t%s\n' \
        "Auto (clear override)" "Return to scheduled or forced temperature" \
        "Warm (3500K)" "Deep warm tint" \
        "Evening (4000K)" "Standard night temperature" \
        "Neutral (5000K)" "Mild warm tint" \
        "Daylight (6500K)" "Neutral daylight" \
        "Toggle schedule" "Enable or disable night light schedule" \
        "Toggle forced mode" "Force night light on or off" |
        pick "Night light"
    ) || exit 0
    case "$nl" in
      "Auto (clear override)")
        noctalia msg nightlight-temperature-clear
        notify "Night light: auto"
        ;;
      "Warm (3500K)")
        noctalia msg nightlight-temperature-set 3500
        notify "Night light: 3500K"
        ;;
      "Evening (4000K)")
        noctalia msg nightlight-temperature-set 4000
        notify "Night light: 4000K"
        ;;
      "Neutral (5000K)")
        noctalia msg nightlight-temperature-set 5000
        notify "Night light: 5000K"
        ;;
      "Daylight (6500K)")
        noctalia msg nightlight-temperature-set 6500
        notify "Night light: 6500K"
        ;;
      "Toggle schedule")
        noctalia msg nightlight-toggle
        notify "Night light schedule toggled"
        ;;
      "Toggle forced mode")
        noctalia msg nightlight-force-toggle
        notify "Night light forced mode toggled"
        ;;
      *) notify "Unknown night light option: $nl" ;;
    esac
    ;;
  "Toggle keep-awake")
    # NOT Noctalia's caffeine: `caffeine-toggle` takes a logind `idle`
    # inhibitor, and Noctalia's idle manager skips EVERY idle step while
    # one is held — including the lock. keepawake holds only
    # sleep:handle-lid-switch, so the session still locks and blanks.
    if command -v keepawake >/dev/null 2>&1; then
      exec keepawake --toggle
    fi
    notify "keepawake is not installed"
    ;;
  "Run backup now")
    # The unit is gated on ConditionPathIsMountPoint=/mnt/backup
    # (profiles/desktop.nix), so without the drive `systemctl start`
    # "succeeds" by skipping. Check first so that isn't reported as a
    # backup. Blocking start, so the result notification is real.
    if ! mountpoint -q /mnt/backup; then
      notify "Backup skipped: backup drive is not mounted"
      exit 0
    fi
    notify "Backup started"
    if systemctl start restic-backups-home.service; then
      notify "Backup finished"
    else
      notify "Backup failed — see: journalctl -u restic-backups-home"
    fi
    ;;
  "Open nixos-setup")
    exec ghostty --working-directory="$HOME/nixos-setup"
    ;;
  "Suspend")
    # suspend-then-hibernate, not plain suspend: the same escalation as
    # the idle timer and a battery lid close, so a menu-suspended laptop
    # can't drain flat. swayidle's before-sleep hook locks first.
    exec systemctl suspend-then-hibernate
    ;;
  "Log out")
    # Both compositors show their own "really exit?" dialog, so no confirm().
    case "$comp" in
      umbriel) exec umbriel msg session-quit ;;
      *) exec niri msg action quit ;;
    esac
    ;;
  "Reboot")
    confirm "Reboot" && exec systemctl reboot
    ;;
  "Power off")
    confirm "Power off" && exec systemctl poweroff
    ;;
  *)
    notify "Unknown action: $choice"
    ;;
esac
