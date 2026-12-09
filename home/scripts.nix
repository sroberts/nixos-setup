# User-level helper scripts (writeShellApplication) shared across compositors,
# menus, idle hooks, and shell workflows.
{
  config,
  osConfig,
  pkgs,
  ...
}:
let
  inherit (import ./lib/compositor.nix) compositorDetectFn shQuoteCmdFn;
  # wishlist (charmbracelet) — an SSH directory: a TUI listing every endpoint
  # it knows about, so connecting is a pick rather than a remembered hostname.
  #
  # This wrapper exists because of one awkward asymmetry in its CLI: the two
  # Tailscale CREDENTIAL flags read from the environment
  # ($TAILSCALE_CLIENT_ID / $TAILSCALE_CLIENT_SECRET / $TAILSCALE_KEY), but
  # `--tailscale.net` has NO env var and must be passed as a flag. So the
  # tailnet has to come from somewhere at call time.
  #
  # It is derived from the running tailscaled rather than written down,
  # deliberately: THIS REPO IS PUBLIC, and a tailnet name is a private
  # identifier for a live network. Deriving it also means this works unchanged
  # on any host that joins a different tailnet. Override with
  # $WISHLIST_TAILNET if the API wants something other than the MagicDNS
  # suffix.
  #
  # The credential is NOT in the store either — Nix store paths are
  # world-readable, so a secret interpolated into this script would be
  # readable by every user on the machine. It is read at runtime from
  # ~/.config/wishlist-ts/oauth, which the wrapper refuses to use unless it
  # is mode 0600/0400. See TODO.md for creating it.
  #
  # That path is `wishlist-ts`, NOT `wishlist`, and the difference is
  # load-bearing. `~/.config/wishlist` (extensionless) is the SIXTH entry in
  # wishlist's own config search path (userConfigPaths, cmd/wishlist/main.go
  # v0.15.2), and getConfig only falls through to the next candidate on
  # os.ErrNotExist — any other error aborts the whole run. A directory there
  # yields EISDIR, so `wishlist` died with
  #   failed to read config: read ~/.config/wishlist: is a directory
  # and never reached ~/.ssh/config. An EMPTY directory is just as fatal, so
  # the migration hook below removes it rather than only moving the file.
  #
  # OAuth client rather than an API key on purpose: Tailscale API keys expire
  # after 90 days, so a key here would mean re-doing this four times a year.
  # An OAuth client secret does not expire, and needs only `devices:read`.
  #
  # Plain `wishlist` is also installed and still works on its own — with no
  # config file of its own it reads ~/.ssh/config, which is exactly what we
  # want: see the note below on why no wishlist.yaml is shipped.
  wishlistTailscale = pkgs.writeShellApplication {
    name = "wishlist-ts";
    runtimeInputs = with pkgs; [
      wishlist
      tailscale
      jq
      coreutils
    ];
    text = ''
      # NOT .../wishlist — see the comment above; that exact path is one of
      # wishlist's own config candidates and a directory there is fatal.
      CONF_DIR="''${XDG_CONFIG_HOME:-$HOME/.config}/wishlist-ts"
      CREDS="$CONF_DIR/oauth"

      if [ ! -r "$CREDS" ]; then
        echo "wishlist-ts: no Tailscale credential at $CREDS" >&2
        echo "" >&2
        echo "Create a Tailscale OAuth client (scope: devices:read) at" >&2
        echo "  https://login.tailscale.com/admin/settings/oauth" >&2
        echo "then write it, root-free and 0600:" >&2
        echo "  install -d -m 0700 $CONF_DIR" >&2
        echo "  umask 077; editor $CREDS" >&2
        echo "with two lines:" >&2
        echo "  TAILSCALE_CLIENT_ID=<id>" >&2
        echo "  TAILSCALE_CLIENT_SECRET=<secret>" >&2
        exit 1
      fi

      # A credential readable by group/world is worse than no credential.
      PERM=$(stat -c '%a' "$CREDS")
      case "$PERM" in
        600 | 400) ;;
        *)
          echo "wishlist-ts: $CREDS is mode $PERM, want 600" >&2
          echo "  chmod 600 $CREDS" >&2
          exit 1
          ;;
      esac

      set -a
      # shellcheck disable=SC1090
      . "$CREDS"
      set +a

      if [ -z "''${TAILSCALE_CLIENT_ID:-}" ] && [ -z "''${TAILSCALE_KEY:-}" ]; then
        echo "wishlist-ts: $CREDS sets neither TAILSCALE_CLIENT_ID nor TAILSCALE_KEY" >&2
        exit 1
      fi

      NET="''${WISHLIST_TAILNET:-}"
      if [ -z "$NET" ]; then
        NET=$(tailscale status --json 2>/dev/null | jq -r '.MagicDNSSuffix // empty')
      fi
      if [ -z "$NET" ]; then
        echo "wishlist-ts: could not determine the tailnet name." >&2
        echo "Is tailscaled running? \`tailscale status\` to check," >&2
        echo "or set WISHLIST_TAILNET=<tailnet> explicitly." >&2
        exit 1
      fi

      exec wishlist --tailscale.net="$NET" "$@"
    '';
  };

  # One-time setup for the credential wishlist-ts reads.
  #
  # This exists to avoid a specific footgun: writing the file with
  # `printf 'TAILSCALE_CLIENT_SECRET=...' > file` puts a long-lived secret
  # into ~/.zsh_history, where it persists in plaintext long after you have
  # forgotten it is there. TODO.md used to suggest exactly that. This prompts
  # instead — the secret is read with echo OFF, never appears as an argument,
  # and is never printed back.
  #
  # It is a package rather than a documented snippet so it survives a
  # reinstall, which is the whole point of this repo.
  wishlistTailscaleSetup = pkgs.writeShellApplication {
    name = "wishlist-ts-setup";
    runtimeInputs = with pkgs; [ coreutils ];
    text = ''
      # NOT .../wishlist — see the comment above; that exact path is one of
      # wishlist's own config candidates and a directory there is fatal.
      CONF_DIR="''${XDG_CONFIG_HOME:-$HOME/.config}/wishlist-ts"
      CREDS="$CONF_DIR/oauth"

      echo "Create the OAuth client first, if you have not:"
      echo "  https://login.tailscale.com/admin/settings/oauth"
      echo "  Generate OAuth client -> tick ONLY  Devices > Read  (devices:read)"
      echo "wishlist only enumerates nodes, so no other scope is needed."
      echo

      if [ -e "$CREDS" ]; then
        printf 'A credential already exists at %s. Replace it? [y/N] ' "$CREDS"
        IFS= read -r REPLY_RAW
        case "$REPLY_RAW" in
          y | Y | yes | YES) ;;
          *)
            echo "left unchanged"
            exit 0
            ;;
        esac
      fi

      install -d -m 0700 "$CONF_DIR"

      printf 'Client ID: '
      IFS= read -r CLIENT_ID
      printf 'Client secret (hidden): '
      IFS= read -rs CLIENT_SECRET
      echo

      if [ -z "$CLIENT_ID" ] || [ -z "$CLIENT_SECRET" ]; then
        echo "error: both values are required; nothing written" >&2
        exit 1
      fi

      # umask before the redirect so the file is never briefly world-readable.
      umask 077
      printf 'TAILSCALE_CLIENT_ID=%s\nTAILSCALE_CLIENT_SECRET=%s\n' \
        "$CLIENT_ID" "$CLIENT_SECRET" > "$CREDS"
      chmod 600 "$CREDS"

      echo "wrote $CREDS (mode $(stat -c '%a' "$CREDS"))"
      echo "id starts ''${CLIENT_ID:0:6}; secret not echoed"
      echo
      echo "Now run: wishlist-ts"
    '';
  };

  # Idle-sleep gate. Noctalia's idle manager cannot do this itself:
  # IdleBehaviorConfig (src/config/config_types.h) carries only name /
  # enabled / timeout / action / command / resumeCommand / lockBeforeSuspend
  # / lockedTimeoutSeconds, and idle_manager.cpp never looks at power state.
  # So the AC check has to live inside the command it runs.
  #
  # On AC: do nothing and exit 0. On battery: suspend-then-hibernate as
  # before. Only the SLEEP escalation is gated — the 10-min lock still fires
  # on AC, since locking an unattended desk machine is the point.
  #
  # Power state comes from sysfs rather than upower, to avoid a dbus
  # round-trip and a dependency for two file reads. Every type=Mains supply
  # is scanned instead of hardcoding this laptop's `ACAD`, because home.nix
  # is shared across hosts. Note USB-C charging DOES show up on ACAD here
  # (verified: charging over USB-C PD reads ACAD/online=1 while the
  # ucsi-source-psy-* ports report separately), so Mains alone is right and
  # the USB entries are deliberately ignored.
  #
  # A machine with no Mains supply AND no battery is a desktop: treated as
  # permanently on AC, so it never idle-suspends. Without that fallback the
  # loop would find nothing online and suspend a desktop every 15 minutes.
  # on_ac (shell function): the check itself, shared with idleTimeouts below.
  onAcFn = ''
    on_ac() {
      found_mains=0
      found_battery=0
      for ps in /sys/class/power_supply/*; do
        [ -r "$ps/type" ] || continue
        case "$(cat "$ps/type")" in
          Mains)
            found_mains=1
            [ -r "$ps/online" ] || continue
            [ "$(cat "$ps/online")" = "1" ] && return 0
            ;;
          Battery) found_battery=1 ;;
        esac
      done
      # No mains and no battery => desktop; treat as always on AC.
      [ "$found_mains" = "0" ] && [ "$found_battery" = "0" ] && return 0
      return 1
    }
  '';
  suspendUnlessOnAc = pkgs.writeShellApplication {
    name = "suspend-unless-on-ac";
    runtimeInputs = [ pkgs.systemd ];
    text = ''
      ${onAcFn}
      if on_ac; then
        echo "on AC — skipping idle suspend" >&2
        exit 0
      fi
      exec systemctl suspend-then-hibernate
    '';
  };

  # Idle timeouts by power source. Noctalia's idle behaviors can't be
  # conditioned on power (see above), so this rewrites their timeouts in
  # place whenever the power source may have changed, via `noctalia msg
  # config-set`. That writes Noctalia's override layer
  # (~/.local/state/noctalia/settings.toml) and the idle manager reloads its
  # behaviors live. Run from Noctalia's own hooks (programs.noctalia.settings
  # .hooks): `started` sets the right values at login, whatever an earlier
  # session left in the override file, and battery_charging /
  # battery_discharging / battery_plugged fire on plug and unplug.
  # battery_plugged is the charge-limit case: plugged in but not charging
  # reports pending_charge or fully_charged, not charging.
  #
  # The hooks are only a trigger: the script ignores which one fired and
  # reads sysfs itself, so a hook that fires twice or out of order can't
  # leave the wrong values. config-set is a no-op when the value is already
  # set, so the idle timers only restart on a real change.
  #
  #                 battery   AC
  #   screensaver    5 min   15 min
  #   lock          10 min   20 min
  #   screen off    11 min   21 min
  #   sleep         15 min   (never; suspendUnlessOnAc)
  #
  # The battery numbers must match the declared defaults in
  # programs.noctalia.settings.idle.behavior.
  idleTimeouts = pkgs.writeShellApplication {
    name = "idle-timeouts";
    runtimeInputs = [ config.programs.noctalia.package ];
    text = ''
      ${onAcFn}
      if on_ac; then
        screensaver=900 lock=1200 screen_off=1260
      else
        screensaver=300 lock=600 screen_off=660
      fi
      noctalia msg config-set idle.behavior.screensaver.timeout "$screensaver"
      noctalia msg config-set idle.behavior.lock.timeout "$lock"
      noctalia msg config-set idle.behavior.screen-off.timeout "$screen_off"
    '';
  };

  # Screen colour picker, bound to Mod+Alt+C in both niri and Umbriel (Omarchy
  # ships the same idea on hyprpicker).
  #
  # - On niri: uses niri's built-in `niri msg --json pick-color`, which hands
  #   the pointer to the compositor with no overlay of its own. `--json` avoids
  #   scraping human output; `{"rgb":[r,g,b]}` carries 0.0–1.0 floats, or
  #   literally `null` on Escape cancel.
  # - On Umbriel (no native pick-color IPC): falls back to hyprpicker (wlroots
  #   wlr-screencopy + layer-shell), printing #rrggbb on stdout or exiting empty
  #   on Escape/right-click cancel.
  #
  # Both paths normalize to lowercase `#rrggbb`, copy to the clipboard, post
  # the same notification, and exit 0 silently on cancel. Both compositor
  # binaries come from osConfig so IPC clients stay in lockstep with the
  # running compositor.
  pickColor = pkgs.writeShellApplication {
    name = "pick-color";
    runtimeInputs = [
      osConfig.programs.niri.package
      osConfig.programs.umbriel.package
      pkgs.hyprpicker
      pkgs.jq
      pkgs.wl-clipboard
      pkgs.libnotify
      pkgs.coreutils
    ];
    text = ''
      ${compositorDetectFn}

      case "$(active_compositor)" in
        niri)
          json=$(niri msg --json pick-color)

          if [ "$json" = "null" ]; then
            exit 0
          fi

          # One jq pass emits "r g b" as 0–255 integers.
          read -r r g b < <(
            jq -r '.rgb | map(if . < 0 then 0 elif . > 1 then 1 else . end * 255 | round) | @sh' <<<"$json"
          )

          hex=$(printf '#%02x%02x%02x' "$r" "$g" "$b")
          ;;
        *)
          picked=$(hyprpicker --no-fancy --format=hex 2>/dev/null || true)
          [ -n "$picked" ] || exit 0
          hex=$(printf '%s' "$picked" | tr '[:upper:]' '[:lower:]')
          r=$((16#''${hex:1:2}))
          g=$((16#''${hex:3:2}))
          b=$((16#''${hex:5:2}))
          ;;
      esac

      rgb="rgb($r, $g, $b)"

      printf '%s' "$hex" | wl-copy
      notify-send --app-name="Colour picker" "$hex" "$rgb — hex copied to clipboard"
      printf '%s\n' "$hex"
    '';
  };

  # launch-or-focus <app-id-regex> <command…> — the Omarchy-style "jump to
  # the app if it's open, start it if it isn't" that neither niri nor Umbriel
  # has a native action for. Bound to Mod+Shift+<letter> in both compositors.
  #
  # The regex is matched case-insensitively against each window's `.app_id`
  # (`niri msg -j windows` or `umbriel windows --json`). Case-insensitive and
  # anchored by the caller because Electron apps report a different app_id
  # depending on whether they run as native Wayland (lowercase desktop-file
  # name, e.g. `slack`) or through XWayland (WM_CLASS, e.g. `Slack`); one
  # pattern covers both.
  #
  # Several matching windows cycle: if one of them is already focused, focus
  # the next match by window id (wrapping), so repeated presses walk through
  # every Chromium window. If none is focused, niri jumps to the most recently
  # focused match (`focus_timestamp`) and Umbriel prefers a workspace-focused
  # match (`.focused`) before falling back to the first match by id.
  #
  # No match → spawn through the active compositor so the app inherits the
  # session environment and scope (no orphaned shell, no inherited stdio).
  launchOrFocus = pkgs.writeShellApplication {
    name = "launch-or-focus";
    # The exact compositor packages installed by NixOS, so IPC stays in sync.
    runtimeInputs = [
      osConfig.programs.niri.package
      osConfig.programs.umbriel.package
      pkgs.jq
    ];
    text = ''
      ${compositorDetectFn}
      ${shQuoteCmdFn}

      if [ "$#" -lt 2 ]; then
        echo "usage: launch-or-focus <app-id-regex> <command> [args…]" >&2
        exit 2
      fi
      pattern="$1"
      shift

      case "$(active_compositor)" in
        niri)
          target="$(niri msg -j windows | jq -r --arg re "$pattern" '
            [ .[] | select((.app_id // "") | test($re; "i")) ] as $m
            | if ($m | length) == 0 then empty
              else
                ($m | sort_by(.id)) as $s
                | ($s | map(.is_focused) | index(true)) as $i
                | if $i == null then
                    $m
                    | max_by(.focus_timestamp // { secs: 0, nanos: 0 } | [.secs, .nanos])
                    | .id
                  else
                    $s[($i + 1) % ($s | length)].id
                  end
              end
          ')"

          if [ -n "$target" ]; then
            exec niri msg action focus-window --id "$target"
          fi
          exec niri msg action spawn -- "$@"
          ;;
        umbriel)
          target="$(umbriel windows --json | jq -r --arg re "$pattern" '
            [ .[] | select((.app_id // "") | test($re; "i")) ] as $m
            | if ($m | length) == 0 then empty
              else
                ($m | sort_by(.id)) as $s
                | ($s | map(.active) | index(true)) as $i
                | if $i == null then
                    ($s | map(select(.focused)) | first // $s[0]).id
                  else
                    $s[($i + 1) % ($s | length)].id
                  end
              end
          ')"

          if [ -n "$target" ]; then
            exec umbriel msg window-focus "$target"
          fi
          exec umbriel msg spawn "$(sh_quote_cmd "$@")"
          ;;
        *)
          exec "$@"
          ;;
      esac
    '';
  };

  # Default URL handler (xdg.mimeApps below): open a link in Chromium AND
  # bring that window into view. Without this, a link clicked in a terminal
  # (Ghostty → xdg-open, Herdr → the OpenURI portal) does open, but silently:
  # when Chromium is already running, the second `chromium <url>` just hands
  # the URL to the running session ("Opening in existing browser session")
  # and exits. The tab lands in Chromium's last-active window, and that window
  # never takes focus (neither compositor steals focus without an activation
  # token, and neither the terminal nor the portal passes one through). In a
  # scrolling layout that window is usually an off-screen column, so the click
  # looks like it did nothing.
  #
  # So after the hand-off, focus the normal browser window (app-id
  # `chromium-browser`; --app web-app windows have their own app-ids and are
  # never where Chromium puts a tab). If no browser window exists, `chromium`
  # opens a new one, and the compositor focuses new windows by itself.
  openLink = pkgs.writeShellApplication {
    name = "open-link";
    runtimeInputs = [
      osConfig.programs.niri.package
      osConfig.programs.umbriel.package
      pkgs.chromium # same derivation profiles/desktop.nix installs
      pkgs.jq
    ];
    text = ''
      ${compositorDetectFn}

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
    '';
  };

  # Umbriel keybind cheatsheet (Mod+Shift+Slash, and "Show keybinds" in
  # systemMenu when running Umbriel). Umbriel's built-in `cheatsheet-toggle`
  # renders a fixed, non-scrolling overlay that overflows the 1440x960 laptop
  # panel and lists unbound built-in action slots plus raw /nix/store paths.
  # Feeding curated `title<TAB>shortcut · category` rows to `noctalia dmenu`
  # reuses the themed, scrollable, fuzzy-searchable launcher panel instead.
  # Read-only: both Enter and Escape dismiss cleanly with exit 0.
  keybindsMenu = pkgs.writeShellApplication {
    name = "keybinds-menu";
    runtimeInputs = [ config.programs.noctalia.package ];
    text = ''
      printf '%s\t%s\n' \
        'App launcher' 'Super+Space / Super+D · Apps & Menus' \
        'System menu' 'Super+Alt+Space · Apps & Menus' \
        'Web apps menu' 'Super+Alt+W · Apps & Menus' \
        'Emoji picker' 'Super+Ctrl+E · Apps & Menus' \
        'Keybinds cheatsheet' 'Super+Shift+/ · Apps & Menus' \
        'Terminal (Ghostty)' 'Super+Return / Super+T · Apps & Menus' \
        'Chromium' 'Super+Shift+B · Apps & Menus' \
        'Files (Luciole)' 'Super+Shift+N · Apps & Menus' \
        'Obsidian' 'Super+Shift+O · Apps & Menus' \
        'Claude' 'Super+Shift+C · Apps & Menus' \
        'Hermes' 'Super+Shift+A · Apps & Menus' \
        'Slack' 'Super+Shift+S · Apps & Menus' \
        'Signal' 'Super+Shift+G · Apps & Menus' \
        'Spotify' 'Super+Shift+M · Apps & Menus' \
        'Drop-down terminal (term)' 'Super+Shift+Return · Scratchpad' \
        'Toggle stash scratchpad' 'Super+` · Scratchpad' \
        'Move window to stash' 'Super+Shift+` · Scratchpad' \
        'Restore window from stash' 'Super+Ctrl+` · Scratchpad' \
        'Cycle stash windows' 'Super+Alt+` · Scratchpad' \
        'Workspace overview' 'Super+O / top-left hot corner · Overview' \
        'Live window spread' 'Super+Alt+O · Overview' \
        'Cycle workspace layout' 'Super+Alt+T · Layout' \
        'Toggle tabbed column' 'Super+W · Layout' \
        'Toggle floating window' 'Super+V · Layout' \
        'Switch tiled / floating focus' 'Super+Shift+V · Layout' \
        'Toggle focused border glow' 'Super+Alt+B · Layout' \
        'Manage mode (enter / exit)' 'Super+M (Esc / Return exits) · Manage' \
        'Resize column width ±5%' 'Manage: H / L or ← / → · Manage' \
        'Resize window height ±5%' 'Manage: K / J or ↑ / ↓ · Manage' \
        'Move column to monitor (manage)' 'Manage: Shift+H / J / K / L · Manage' \
        'Set layout: scrolling / dwindle / master / stacking' 'Manage: 1 / 2 / 3 / 4 (auto-exit) · Manage' \
        'Toggle dwindle split direction' 'Manage: S · Manage' \
        'Master window count - / +' 'Manage: [ / ] · Manage' \
        'Center column (manage)' 'Manage: C (auto-exit) · Manage' \
        'Toggle pinned window' 'Manage: P (auto-exit) · Manage' \
        'Close window' 'Super+Q · Windows' \
        'Focus column left / right' 'Super+H / L or ← / → · Windows' \
        'Focus window up / down in column' 'Super+↑ / ↓ · Windows' \
        'Focus first / last column' 'Super+Home / End · Windows' \
        'Move column left / right' 'Super+Ctrl+H / L or ← / → · Windows' \
        'Move window up / down in column' 'Super+Ctrl+↑ / ↓ · Windows' \
        'Move column to first / last' 'Super+Ctrl+Home / End · Windows' \
        'Consume / expel window into column' 'Super+[ / ] (or Super+.) · Windows' \
        'Center column' 'Super+C · Windows' \
        'Cycle column width presets' 'Super+R · Windows' \
        'Cycle window height presets' 'Super+Shift+R · Windows' \
        'Reset window height to 50%' 'Super+Ctrl+R · Windows' \
        'Resize column width ±10%' 'Super+- / = · Windows' \
        'Resize window height ±10%' 'Super+Shift+- / = · Windows' \
        'Maximize column' 'Super+F · Windows' \
        'Fullscreen window' 'Super+Shift+F · Windows' \
        'Maximize window to edges' 'Super+Ctrl+F · Windows' \
        'Next / previous workspace' 'Super+J / K (U/I, PgDn/PgUp, Wheel) · Workspaces' \
        'Switch to workspace 1–9' 'Super+1..9 · Workspaces' \
        'Previous active workspace' 'Super+Tab · Workspaces' \
        'Move column to next / prev workspace' 'Super+Ctrl+J / K (U/I, PgDn/PgUp, Ctrl+Wheel) · Workspaces' \
        'Move column to workspace 1–9' 'Super+Shift+1..9 · Workspaces' \
        'Reorder workspace down / up' 'Super+Shift+U / I (PgDn/PgUp) · Workspaces' \
        'Focus monitor' 'Super+Shift+H / J / K / L or Arrows · Monitors' \
        'Move column to monitor' 'Super+Shift+Ctrl+H / J / K / L or Arrows · Monitors' \
        'Screenshot region (annotated)' 'Print / Super+Alt+S · Capture' \
        'Screenshot fullscreen' 'Ctrl+Print · Capture' \
        'Screenshot window' 'Alt+Print · Capture' \
        'Record focused screen' 'Super+Alt+R · Capture' \
        'Record selected region' 'Super+Alt+Shift+R · Capture' \
        'Color picker' 'Super+Alt+C · Capture' \
        'Voice dictation (hold to talk)' 'Right Ctrl · Tools' \
        'Lock screen' 'Super+Alt+L · Session' \
        'Toggle keep-awake' 'Super+Alt+I · Session' \
        'Turn displays off (DPMS)' 'Super+Shift+P · Session' \
        'Toggle shortcuts inhibit (VMs / games)' 'Super+Shift+Esc · Session' \
        'Log out (quit Umbriel)' 'Super+Shift+E · Session' |
        noctalia dmenu --prompt "Keybinds" >/dev/null || true
    '';
  };

  # System menu (Mod+Alt+Space) — one key to a fuzzy list of session/system
  # actions, after Omarchy's menu. The picker is Noctalia's own launcher in
  # dmenu mode (`noctalia dmenu`, src/launcher/dmenu_cli.cpp): it reads
  # newline-separated items on stdin, shows them in the SAME launcher panel as
  # Mod+Space — same palette, same fuzzy matcher — and prints the pick on
  # stdout, exiting 1 with no output on cancel. That beats a second picker
  # like fuzzel, which is exactly the separately-themed launcher that was
  # dropped from Mod+D as redundant.
  #
  # Item format: `title<TAB>subtitle`. Noctalia renders the subtitle as a
  # second line, fuzzy-matches over both, and returns the RAW line — so the
  # dispatch below strips everything from the tab on and matches the title.
  # Typing something that matches nothing returns the typed text verbatim;
  # the `*)` arm reports that rather than guessing.
  #
  # Deliberately absent: anything needing sudo. "Run backup now" starts a
  # SYSTEM unit, which systemd's polkit policy allows an active local session
  # to do only after admin auth (auth_admin_keep) — so it raises Noctalia's
  # native polkit agent (fingerprint or password), not a sudo prompt. That is
  # why it is in and a rebuild entry is not.
  #
  # Every binary comes from runtimeInputs, all pinned to the same store paths
  # the session runs (noctalia, niri, umbriel, ghostty, power-profiles-daemon),
  # so the menu never depends on the compositor's spawn PATH.
  systemMenu = pkgs.writeShellApplication {
    name = "system-menu";
    runtimeInputs = [
      config.programs.noctalia.package
      osConfig.programs.niri.package
      osConfig.programs.umbriel.package
      config.programs.ghostty.package
      osConfig.services.power-profiles-daemon.package
      keybindsMenu
      config.my.scripts.screensaver
      pkgs.systemd
      pkgs.util-linux # mountpoint
    ];
    text = ''
      ${compositorDetectFn}

      notify() {
        noctalia msg notification-show "System" "$1" >/dev/null 2>&1 || true
      }

      # pick PROMPT — read items on stdin, print the chosen TITLE (subtitle
      # stripped). Non-zero exit on cancel, which callers turn into a no-op.
      pick() {
        local choice
        choice=$(noctalia dmenu --prompt "$1") || return 1
        [ -n "$choice" ] || return 1
        printf '%s\n' "''${choice%%$'\t'*}"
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
          "Lock" "Lock the session now" \
          "Screensaver" "Start the screensaver now (any key exits)" \
          "Show keybinds" "Compositor hotkey overlay (also Mod+Shift+/)" \
          "Power profile" "Currently: $profile" \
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
        "Lock")
          exec noctalia msg session lock
          ;;
        "Screensaver")
          exec screensaver
          ;;
        "Show keybinds")
          case "$comp" in
            umbriel) exec keybinds-menu ;;
            *) exec niri msg action show-hotkey-overlay ;;
          esac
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
        "Toggle keep-awake")
          # NOT Noctalia's caffeine: `caffeine-toggle` takes a logind `idle`
          # inhibitor, and Noctalia's idle manager skips EVERY idle step while
          # one is held — including the lock. keepawake (feat/keepawake, #134)
          # holds only sleep:handle-lid-switch, so the session still locks and
          # blanks. Resolved from PATH at runtime (writeShellApplication
          # prepends runtimeInputs, it doesn't replace PATH), so this menu
          # doesn't hard-depend on that branch landing first.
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
    '';
  };

  # keepawake — keep the machine from SLEEPING while still letting it LOCK.
  #
  #   keepawake <cmd…>   run cmd under a sleep inhibitor, released when it exits
  #   keepawake --toggle indefinite keep-awake on/off (Mod+Alt+I), with a notification
  #   keepawake --on / --off / --status
  #
  # The point is long AI jobs on battery or with the lid shut: on AC nothing
  # sleeps anyway (suspendUnlessOnAc + HandleLidSwitchExternalPower), so this
  # matters when unplugged — the 15-min idle suspend and a battery lid-close
  # suspend would both freeze the job.
  #
  # What it inhibits, and why exactly that:
  #   sleep              logind refuses Suspend/Hibernate/SuspendThenHibernate.
  #                      The 15-min idle step's `systemctl suspend-then-hibernate`
  #                      fails once with "Operation denied due to active block
  #                      inhibitor" (systemd 262, logind-shutdown.c: a strong
  #                      `block` lock rejects outright, no polkit prompt — and
  #                      systemctl skips its own client-side check when not on a
  #                      tty). Benign: Noctalia's idle manager runs a behavior's
  #                      command ONCE per idle period (phase Waiting → Idled,
  #                      re-armed only on input), so there is no retry loop.
  #   handle-lid-switch  logind skips HandleLidSwitch entirely (logind-action.c,
  #                      "If the key handling is inhibited, don't do anything").
  #                      That check ignores inhibitors from INACTIVE sessions, but
  #                      a process in the user manager (a systemd-run unit, a
  #                      ghostty window's app scope) has no session at all, which
  #                      logind counts as active everywhere — so it holds.
  #                      niri's switch-events.lid-close still LOCKS.
  #
  # It deliberately does NOT take `idle`. Noctalia's ScreenSaverService watches
  # logind's BlockInhibited and, if it contains `idle`, suppresses EVERY idle
  # behavior — lock and screen-off included (idle_manager.cpp, "suppressed
  # (screensaver inhibit locks=…)"). That is also why this is not Noctalia's
  # own caffeine (`noctalia msg caffeine-toggle`): caffeine takes exactly that
  # logind `idle` block (logind_service.cpp, who="noctalia" why="Caffeine"),
  # falling back to a Wayland idle inhibitor, and either one stops the 10-min
  # lock from ever firing. Here the session still locks at 10 min and blanks
  # at 11; only the sleep step is held off.
  #
  # The toggle is a transient USER unit (keepawake.service) rather than a
  # backgrounded process: it is addressable by name for on/off/status, survives
  # the terminal or bind that started it, and `--collect` stops a failed run
  # from wedging the unit name for the next start. Not persistent: it ends at
  # logout/reboot, which is the safe default for "don't let this laptop sleep".
  keepawake = pkgs.writeShellApplication {
    name = "keepawake";
    runtimeInputs = [
      pkgs.systemd
      pkgs.libnotify
    ];
    text = ''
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

      case "''${1:-}" in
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
    '';
  };

  # os-update — one command to bump every flake input and SEE what that does
  # before anything is activated. Same idea as Omarchy's `omarchy-update`,
  # reshaped for this repo's two hard rules: every change goes branch -> PR ->
  # merge (CONTRIBUTING.md), and the user runs `sudo nixos-rebuild` by hand.
  # So the script stops at "built, diffed, PR open" and prints the rebuild
  # command instead of running it. Rollback is NixOS generations, so there is
  # no separate snapshot step.
  #
  # Flow: refuse on a dirty tree -> fetch origin -> new branch
  # chore/flake-update-YYYY-MM-DD from origin/main in a TEMPORARY git
  # worktree -> `nix flake update` -> commit flake.lock -> `nom build` the
  # host toplevel -> `nvd diff /run/current-system <new>` + an input-rev
  # table -> y/N -> push + `gh pr create` with both in the PR body.
  #
  # Why a temporary worktree instead of switching branches in ~/nixos-setup:
  # the update, the (long) build and a "no" answer never touch the user's
  # checkout — whatever branch it is on stays put, and a declined or failed
  # run leaves no branch and no half-updated flake.lock behind (the EXIT
  # trap removes both). Only an accepted run keeps the branch; the worktree
  # is removed even then, because git refuses to check out a branch in a
  # second place while a worktree holds it.
  #
  # Why still refuse on a dirty tree, given the worktree is isolated: the
  # NEXT step is the user running `git switch <branch>` in ~/nixos-setup to
  # rebuild from it, and that is what local edits would block (or worse, get
  # carried along into the test build). Only tracked changes count —
  # untracked files (agent worktrees under .claude/, stray notes) do not
  # stop a switch, so they don't stop this either.
  #
  # The repo path comes from NH_FLAKE (set by programs.nh.flake in
  # profiles/base.nix), so there is one place that says where the repo
  # lives; $HOME/nixos-setup is the fallback for a shell that predates the
  # rebuild that introduced the variable.
  #
  # The script's own commit is authored by whoever runs it (plain `git
  # commit`, the user's own identity) — no tool attribution lines.
  osUpdateLockDiff = pkgs.writeText "os-update-lock-diff.jq" ''
    # Input-rev table between two flake.lock files: one line per locked node
    # whose rev (or narHash, for inputs without a rev) changed.
    def short: if . == null then "-" else .[0:7] end;
    def day: if . == null then "?" else todate[0:10] end;
    $old[0].nodes as $o
    | .nodes
    | to_entries[]
    | select(.value.locked != null)
    | .key as $k
    | .value.locked as $n
    | ($o[$k].locked // {}) as $p
    | select(($p.rev // $p.narHash) != ($n.rev // $n.narHash))
    | "\($k)  \($p.rev | short) (\($p.lastModified | day)) -> \($n.rev | short) (\($n.lastModified | day))"
  '';

  osUpdate = pkgs.writeShellApplication {
    name = "os-update";
    runtimeInputs = [
      pkgs.git
      pkgs.gh
      pkgs.nix
      pkgs.nvd
      pkgs.nix-output-monitor
      pkgs.jq
      pkgs.coreutils
    ];
    text = ''
      usage() {
        cat <<'EOF'
      os-update [HOST] — bump every flake input on a branch, build it, show
      what changes against the running system, and (on yes) open a PR.

      HOST defaults to this machine's hostname and must exist under hosts/.
      Nothing is activated: the script prints the rebuild command for you.
      EOF
      }
      die() {
        echo "os-update: $*" >&2
        exit 1
      }

      case "''${1:-}" in
        -h | --help)
          usage
          exit 0
          ;;
      esac

      repo="''${NH_FLAKE:-$HOME/nixos-setup}"
      host="''${1:-$(uname -n)}"

      git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1 ||
        die "$repo is not a git checkout (set NH_FLAKE)"
      [ -d "$repo/hosts/$host" ] || die "no hosts/$host in $repo"
      [ -e /run/current-system ] || die "/run/current-system missing — not a NixOS system?"

      if [ -n "$(git -C "$repo" status --porcelain --untracked-files=no)" ]; then
        git -C "$repo" status --short --untracked-files=no >&2
        die "uncommitted changes in $repo — commit or stash them first"
      fi

      echo "==> Fetching origin"
      git -C "$repo" fetch --quiet --prune origin

      # One branch per day; a second run the same day gets -2, -3, ...
      today="$(date +%F)"
      branch="chore/flake-update-$today"
      n=2
      while git -C "$repo" show-ref --quiet --verify "refs/heads/$branch" ||
        git -C "$repo" show-ref --quiet --verify "refs/remotes/origin/$branch"; do
        branch="chore/flake-update-$today-$n"
        n=$((n + 1))
      done

      tmp="$(mktemp -d -t os-update.XXXXXX)"
      wt="$tmp/nixos-setup"
      keep_branch=0
      cleanup() {
        git -C "$repo" worktree remove --force "$wt" >/dev/null 2>&1 || true
        git -C "$repo" worktree prune || true
        if [ "$keep_branch" = 0 ]; then
          git -C "$repo" branch -D "$branch" >/dev/null 2>&1 || true
        fi
        rm -rf "$tmp"
      }
      trap cleanup EXIT

      echo "==> Worktree for $branch (from origin/main) at $wt"
      git -C "$repo" worktree add --quiet --no-track -b "$branch" "$wt" origin/main
      cd "$wt"
      git show HEAD:flake.lock >"$tmp/old.lock"

      echo "==> nix flake update"
      nix flake update

      if git diff --quiet -- flake.lock; then
        echo "Every input is already at its latest revision — nothing to do."
        exit 0
      fi

      jq -r --slurpfile old "$tmp/old.lock" -f ${osUpdateLockDiff} flake.lock >"$tmp/inputs.txt"
      git add flake.lock
      git commit --quiet -F - <<EOF
      flake.lock: update all inputs ($today)

      $(cat "$tmp/inputs.txt")
      EOF

      echo "==> Building nixosConfigurations.$host"
      attr="$wt#nixosConfigurations.$host.config.system.build.toplevel"
      if command -v nom >/dev/null; then
        nom build "$attr" --out-link "$tmp/result"
      else
        nix build "$attr" --out-link "$tmp/result" --print-build-logs
      fi
      new="$(readlink -f "$tmp/result")"

      echo
      echo "==> Inputs changed (git diff flake.lock, by rev)"
      cat "$tmp/inputs.txt"
      git --no-pager diff --stat HEAD~1 -- flake.lock

      echo
      echo "==> nvd diff /run/current-system -> $new"
      nvd diff /run/current-system "$new"
      nvd --color never diff /run/current-system "$new" >"$tmp/nvd.txt"

      echo
      printf 'Push %s and open a PR? [y/N] ' "$branch"
      read -r reply || reply=""
      case "$reply" in
        y | Y | yes | YES) ;;
        *)
          echo "Discarded — no branch, no PR, your checkout is untouched."
          exit 0
          ;;
      esac

      # A GitHub PR body caps at 65536 chars; keep the nvd part well under.
      limit=50000
      {
        echo "## Summary"
        echo
        echo "\`nix flake update\` of every input, generated by \`os-update\` on \`$host\`."
        echo
        echo "## Inputs"
        echo
        echo '```text'
        cat "$tmp/inputs.txt"
        echo '```'
        echo
        echo "## Closure diff"
        echo
        echo "\`nvd diff /run/current-system <new $host toplevel>\`. The baseline is the system"
        echo "that was running, so anything activated but not yet on main shows up here too."
        echo
        echo '```text'
        head -c "$limit" "$tmp/nvd.txt"
        echo '```'
        if [ "$(wc -c <"$tmp/nvd.txt")" -gt "$limit" ]; then
          echo
          echo "_Truncated at $limit bytes — run \`os-diff\` after the rebuild for the full list._"
        fi
        echo
        echo "## Live test"
        echo
        echo "- [ ] \`git switch $branch && sudo nixos-rebuild switch --flake .#$host\`"
        echo "- [ ] Desktop comes back: niri, Noctalia bar, lock (Super+Alt+L) and unlock"
        echo "- [ ] If the kernel moved: suspend, wait out HibernateDelaySec, confirm a clean resume"
        echo "- [ ] \`gh pr merge --merge\`"
      } >"$tmp/pr.md"

      keep_branch=1
      git push --quiet -u origin "$branch"
      pr_url="$(gh pr create --base main --head "$branch" \
        --title "flake.lock: update all inputs ($today)" \
        --body-file "$tmp/pr.md")"

      cat <<EOF

      PR: $pr_url

      Nothing is activated yet. Next, from $repo:
        git switch $branch
        sudo nixos-rebuild switch --flake .#$host     (or: nh os switch)
      Test it on the real machine, then:
        gh pr merge --merge $pr_url && git switch main && git pull
      Bad update? sudo nixos-rebuild --rollback switch, then
        gh pr close --delete-branch $pr_url
      EOF
    '';
  };

  # os-diff — what did the last rebuild change? nvd diff between the system
  # generation before the running one and the running one. Defaults are the
  # generation-aware version of "previous vs current": after a rollback the
  # running system is not the newest generation, so it diffs against the
  # generation just below the running one, not the newest two. After a
  # `nixos-rebuild test` (activated, not a generation) it diffs the newest
  # generation against the running system.
  #   os-diff            previous generation -> running system
  #   os-diff N          generation N        -> running system
  #   os-diff N M        generation N        -> generation M
  # (any argument may also be a store path)
  osDiff = pkgs.writeShellApplication {
    name = "os-diff";
    runtimeInputs = [
      pkgs.nvd
      pkgs.coreutils
    ];
    text = ''
      profiles=/nix/var/nix/profiles
      resolve() {
        case "$1" in
          *[!0-9]*) readlink -f "$1" ;;
          *)
            [ -e "$profiles/system-$1-link" ] || {
              echo "os-diff: no system generation $1" >&2
              exit 1
            }
            readlink -f "$profiles/system-$1-link"
            ;;
        esac
      }

      cur="$(readlink -f /run/current-system)"
      case $# in
        0)
          mapfile -t gens < <(
            for l in "$profiles"/system-*-link; do
              g="''${l##*/system-}"
              echo "''${g%-link}"
            done | sort -n
          )
          [ "''${#gens[@]}" -gt 0 ] || {
            echo "os-diff: no system generations found" >&2
            exit 1
          }
          found=""
          for ((i = ''${#gens[@]} - 1; i >= 0; i--)); do
            if [ "$(resolve "''${gens[i]}")" = "$cur" ]; then
              found=$i
              break
            fi
          done
          if [ -z "$found" ]; then
            from="''${gens[-1]}"
            echo "Running system is not a generation (nixos-rebuild test?): generation $from -> running"
          elif [ "$found" -gt 0 ]; then
            from="''${gens[found - 1]}"
            echo "Generation $from -> ''${gens[found]} (running)"
          else
            echo "os-diff: the running system is the oldest generation; nothing to diff against" >&2
            exit 1
          fi
          a="$(resolve "$from")"
          b="$cur"
          ;;
        1)
          a="$(resolve "$1")"
          b="$cur"
          ;;
        2)
          a="$(resolve "$1")"
          b="$(resolve "$2")"
          ;;
        *)
          echo "usage: os-diff [FROM [TO]]  (generation numbers or store paths)" >&2
          exit 1
          ;;
      esac
      exec nvd diff "$a" "$b"
    '';
  };

  # Generalized single-line status bar for AI coding CLIs (Claude Code +
  # Antigravity CLI `agy`, plus any future agent emitting a compatible JSON
  # payload on stdin). Installed on PATH as `agent-statusline` so both CLIs
  # share one shellcheck-verified script with pinned core/jq/git/curl deps,
  # live Noctalia Material You theming, and matching segment layout.
  agentStatusline = pkgs.writeShellApplication {
    name = "agent-statusline";
    runtimeInputs = [
      pkgs.jq
      pkgs.gnused
      pkgs.gnugrep
      pkgs.gawk
      pkgs.coreutils
      pkgs.git
      pkgs.curl
    ];
    text = builtins.readFile ../assets/agent-statusline/statusline.sh;
  };

in
{
  my.scripts = {
    inherit
      wishlistTailscale
      wishlistTailscaleSetup
      suspendUnlessOnAc
      idleTimeouts
      pickColor
      launchOrFocus
      openLink
      keybindsMenu
      systemMenu
      keepawake
      osUpdate
      osDiff
      agentStatusline
      ;
  };
}
