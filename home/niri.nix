# niri Wayland compositor configuration (side-by-side with Umbriel).
{
  config,
  lib,
  osConfig,
  ...
}:
{
  # niri config. Note the namespace: niri-nix uses
  # `wayland.windowManager.niri.*` on the home-manager side, where niri-flake
  # used `programs.niri.*`. The NixOS side is still `programs.niri.*` (see
  # profiles/desktop.nix).
  #
  # `settings` is NOT niri-flake's typed schema: it's freeform RFC 42 and
  # maps 1:1 onto KDL nodes — attr = node, `_args` = arguments, `_props` =
  # properties, `{ }` = bare flag node. So binds are `"Mod+Q".close-window`
  # (no `.action.`), and a node's name is the KDL name (`output`, not
  # `outputs`). Nothing is checked at eval time; the rendered file is run
  # through `niri validate` at build time, so a wrong shape fails the build
  # instead of silently dropping niri to its default config.
  wayland.windowManager.niri = {
    enable = true;
    # Same store path the NixOS module installs — used for build-time
    # validation, so the config is checked against the niri that runs it.
    package = osConfig.programs.niri.package;
    # Pull in the noctalia.kdl that noctalia's builtin `niri` template writes
    # at runtime. niri-nix's validation strips `include` lines before running
    # `niri validate`, so the not-yet-existing file doesn't fail the build.
    # apply.sh's grep pattern `^[[:space:]]*include([[:space:]].*)?"([^"]*/)?
    # noctalia\.kdl"([[:space:]]|$)` matches this line, so noctalia's
    # apply-time short-circuit fires and it never tries to write into
    # config.kdl (an HM store-path symlink).
    extraConfig = ''
      include "noctalia.kdl"
    '';
  };
  # niri writes its stock default config.kdl on any login where the file is
  # missing (which is how the misnamed niri-flake-era override left us on
  # defaults). Overwrite that rather than failing activation on a clobber.
  xdg.configFile."niri/config.kdl".force = true;

  wayland.windowManager.niri.settings = {
    # Screensaver windows (config.my.screensaverAppId in the let block) open
    # fullscreen and focused; the launcher then moves one to each output.
    window-rule = [
      # Every window: rounded corners clipped to the radius, plus niri 26.04+
      # background blur. xray off, per Noctalia's niri guide, so the blur
      # samples whatever is actually behind the window (other columns, the
      # bar) instead of the wallpaper alone, which also keeps wallpaper-
      # coloured pixels out of the anti-aliased corners. Blur only shows
      # through translucent surfaces; the Ghostty rule below supplies that.
      {
        geometry-corner-radius = 10; # same as Umbriel appearance.corner_radius
        clip-to-geometry = true;
        background-effect = {
          blur = true;
          xray = false;
        };
      }
      # Ghostty translucency, matching Umbriel's Ghostty rule (opacity 0.92
      # in home/umbriel.nix). Done per compositor rather than with Ghostty's
      # background-opacity, which would stack with Umbriel's rule and dim
      # the terminal twice there. The screensaver's app-id is different, so
      # it stays solid black.
      {
        match._props.app-id._raw = ''r#"^(com\.mitchellh\.ghostty|dev\.sjr\.scratchpad-(term|monitor))$"#'';
        opacity = 0.92;
      }
      {
        match._props.app-id._raw = ''r#"^dev\.sjr\.screensaver$"#'';
        open-fullscreen = true;
        open-focused = true;
      }
      {
        match._props.app-id._raw = ''r#"^dev\.sjr\.quick-ask$"#'';
        open-floating = true;
        open-focused = true;
        opacity = 0.94;
        default-column-width.fixed = 900;
        default-window-height.fixed = 620;
      }
      # Picture-in-Picture windows float in the bottom-right corner, matching
      # home/umbriel.nix (#286).
      {
        match._props.title._raw = ''r#"^(Picture-in-Picture|Picture in picture)$"#'';
        open-floating = true;
        default-floating-position._props = {
          x = 20;
          y = 20;
          relative-to = "bottom-right";
        };
      }
    ];
    # Noctalia publishes blur regions for its own layer surfaces whenever
    # ext-background-effect is available, so no rule is needed to turn blur
    # ON for them. These rules only switch xray off (same reason as the
    # window rule above) and opt the window switcher in, following the
    # namespaces in Noctalia's docs/user/compositor-settings/niri.mdx.
    # `niri msg layers` lists the live namespaces.
    layer-rule = [
      {
        match._props.namespace._raw = ''r#"^noctalia-(bar-[^"]+|notification|dock|panel|attached-panel|osd)$"#'';
        background-effect.xray = false;
      }
      {
        match._props.namespace._raw = ''r#"^noctalia-window-switcher$"#'';
        background-effect = {
          blur = true;
          xray = false;
        };
      }
    ];
    input.touchpad = {
      tap = { };
      natural-scroll = { };
      dwt = { };
    };
    # Monitor layout. Outputs are matched by "make model serial" (more
    # stable than connector names — surviving dock swaps / different DP
    # ports). The Dell sits at the origin; the laptop panel is placed to
    # its right at x=2560 (Dell's logical width at scale 1) and bottom-
    # aligned at y=480 (Dell 1440 − laptop 960) so crossing the boundary
    # matches the physical arrangement — laptop on the desk, Dell rising
    # above it. Discover identifier strings with `niri msg outputs`.
    output = [
      {
        _args = [ "Dell Inc. DELL P3221D C57ZQ83" ];
        position._props = {
          x = 0;
          y = 0;
        };
      }
      {
        _args = [ "BOE NE135A1M-NY1 Unknown" ];
        position._props = {
          x = 2560;
          y = 480;
        };
      }
    ];
    # Noctalia now runs as a systemd user unit tied to wayland.systemd.target
    # (see programs.noctalia.systemd.enable above), not a compositor spawn.
    # NOTE: v5 replaced the `noctalia ipc call <target> <fn>` surface with
    # `noctalia msg <command…>`. Discover commands with `noctalia msg --help`.
    # niri upstream default keybinds, verbatim, with the terminal binary
    # swapped from alacritty to ghostty. The session/media/lock/brightness
    # binds at the bottom of this block were previously owned by DMS's
    # `enableKeybinds`; with Noctalia in charge of the shell UI we wire
    # them directly to the underlying utilities (wpctl, playerctl,
    # brightnessctl, loginctl). Noctalia's own panels are driven over its
    # IPC surface (`noctalia msg <command…>`); Mod+Space toggles the
    # launcher below. Add settings/clipboard/etc. the same way —
    # `noctalia msg --help` lists every command.
    # Lock on lid close, whatever the power source. On battery logind
    # suspends on lid close and swayidle's before-sleep hook already locks —
    # but on AC HandleLidSwitchExternalPower = "ignore" (profiles/desktop.nix),
    # so nothing sleeps and before-sleep never fires. Without this a closed,
    # plugged-in laptop sat UNLOCKED until the 10-min idle lock. On battery
    # the two locks race harmlessly: locking an already-locked session is a
    # no-op.
    #
    # Absolute store path for the same reason as swayidle's hook: switch
    # actions spawn with niri's environment, and resolving noctalia by store
    # path removes any dependence on PATH.
    switch-events.lid-close.spawn = [
      "${config.programs.noctalia.package}/bin/noctalia"
      "msg"
      "session"
      "lock"
    ];

    # Keybind cheat sheet = niri's own hotkey overlay (Mod+Shift+/). It lists
    # a fixed set of built-in actions plus EVERY spawn bind — and a spawn bind
    # is shown as its raw argv ("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+")
    # unless the bind carries a `hotkey-overlay-title` property. So every
    # spawn bind below sets one, as a KDL property via `_props`, e.g.
    #   "Mod+T" = { _props.hotkey-overlay-title = "Open Terminal"; spawn = "ghostty"; };
    # renders `Mod+T hotkey-overlay-title="Open Terminal" { spawn "ghostty"; }`.
    # Add a title when you add a spawn bind, or the overlay shows the argv.
    #
    # skip-at-startup: niri otherwise pops the overlay on every login. With
    # the overlay one key away (and listed in the Mod+Alt+Space system menu)
    # the startup splash is just something to dismiss.
    hotkey-overlay.skip-at-startup = { };

    binds = {
      # Help + spawn
      "Mod+Shift+Slash".show-hotkey-overlay = [ ];
      # System menu — lock / power profile / keep-awake / backup / session
      # actions in one fuzzy list. See config.my.scripts.systemMenu in the let block.
      "Mod+Alt+Space" = {
        _props.hotkey-overlay-title = "System Menu";
        spawn = "${config.my.scripts.systemMenu}/bin/system-menu";
      };
      "Mod+T" = {
        _props.hotkey-overlay-title = "Open Terminal";
        spawn = "ghostty";
      };
      "Mod+Return" = {
        _props.hotkey-overlay-title = "Open Terminal";
        spawn = "ghostty";
      };
      # App launcher — Noctalia's, toggled over IPC. v5: `panel-toggle <id>`.
      "Mod+Space" = {
        _props.hotkey-overlay-title = "App Launcher";
        spawn = [
          "noctalia"
          "msg"
          "panel-toggle"
          "launcher"
        ];
      };
      # Mod+D is an alias for the same launcher — fuzzel used to live here as
      # a second, separately-themed launcher; it was dropped as redundant.
      "Mod+D" = {
        _props.hotkey-overlay-title = "App Launcher";
        spawn = [
          "noctalia"
          "msg"
          "panel-toggle"
          "launcher"
        ];
      };
      # Emoji picker (Omarchy's Super+Ctrl+E) — the same Noctalia launcher,
      # opened in its built-in emoji mode. The context argument is written
      # straight into the search box, so "/emo " (trailing space) lands in the
      # emoji provider ready for a query. A pick is copied to the clipboard and
      # auto-pasted into the focused window (`shell.launcher.auto_paste`,
      # default "auto"); with track_usage on, recent picks are listed first.
      "Mod+Ctrl+E" = {
        _props.hotkey-overlay-title = "Emoji Picker";
        spawn = [
          "noctalia"
          "msg"
          "panel-toggle"
          "launcher"
          "/emo "
        ];
      };

      # Launch-or-focus app binds (Omarchy-style Mod+Shift+<letter>): focus
      # the app if a window of it is open — cycling through them on repeat
      # presses — otherwise start it. See `config.my.scripts.launchOrFocus` in the let block.
      # The first argument is a case-insensitive, anchored app_id regex;
      # the rest is the launch command. app_ids come from `niri msg -j
      # windows` where the app was open, else from the package's desktop
      # file (StartupWMClass) — the alternations cover the Wayland vs.
      # XWayland naming split Electron apps have. `hotkey-overlay-title`
      # names each bind in the Mod+Shift+Slash overlay (spawn binds would
      # otherwise show the raw store-path command line).
      "Mod+Shift+B" = {
        _props.hotkey-overlay-title = "Browser (Chromium)";
        spawn = [
          "${config.my.scripts.launchOrFocus}/bin/launch-or-focus"
          "^chromium(-browser)?$"
          "chromium"
        ];
      };
      "Mod+Shift+O" = {
        _props.hotkey-overlay-title = "Obsidian";
        spawn = [
          "${config.my.scripts.launchOrFocus}/bin/launch-or-focus"
          "^(md\\.obsidian\\.)?obsidian$"
          "obsidian"
        ];
      };
      "Mod+Shift+S" = {
        _props.hotkey-overlay-title = "Slack";
        spawn = [
          "${config.my.scripts.launchOrFocus}/bin/launch-or-focus"
          "^slack$"
          "slack"
        ];
      };
      "Mod+Shift+G" = {
        _props.hotkey-overlay-title = "Signal";
        spawn = [
          "${config.my.scripts.launchOrFocus}/bin/launch-or-focus"
          "^signal(-desktop)?$"
          "signal-desktop"
        ];
      };
      "Mod+Shift+M" = {
        _props.hotkey-overlay-title = "Spotify";
        spawn = [
          "${config.my.scripts.launchOrFocus}/bin/launch-or-focus"
          "^spotify$"
          "spotify"
        ];
      };
      "Mod+Shift+N" = {
        _props.hotkey-overlay-title = "Files (Luciole)";
        spawn = [
          "${config.my.scripts.launchOrFocus}/bin/launch-or-focus"
          "^dev\\.noctalia\\.luciole$"
          "luciole"
        ];
      };
      # A for Agent: Super+Shift+H is taken by focus-monitor-left. Native
      # Wayland reports app-id `hermes`; the XWayland spelling is the
      # launcher's StartupWMClass.
      "Mod+Shift+A" = {
        _props.hotkey-overlay-title = "Hermes";
        spawn = [
          "${config.my.scripts.launchOrFocus}/bin/launch-or-focus"
          "^(hermes|com\\.nousresearch\\.hermes)$"
          "hermes-desktop"
        ];
      };

      # Web apps (webApps in the let block). Claude gets its own bind; the
      # rest are one picker away, so the Outpost apps don't use up letters.
      # webapp-launch does the launch-or-focus itself.
      "Mod+Shift+C" = {
        _props.hotkey-overlay-title = "Claude";
        spawn = [
          "${lib.getExe config.my.scripts.webappLaunch}"
          "https://claude.ai/"
        ];
      };
      "Mod+Alt+W" = {
        _props.hotkey-overlay-title = "Web Apps";
        spawn = "${lib.getExe config.my.scripts.webappMenu}";
      };
      "Mod+Alt+U" = {
        _props.hotkey-overlay-title = "USB devices (USBGuard)";
        spawn = "${lib.getExe config.my.scripts.usbguardMenu}";
      };

      # Window
      "Mod+Q".close-window = [ ];

      # Column focus (arrows + vim keys)
      "Mod+Left".focus-column-left = [ ];
      "Mod+Right".focus-column-right = [ ];
      "Mod+H".focus-column-left = [ ];
      "Mod+L".focus-column-right = [ ];

      # Window focus within column (arrows). Vim J/K is reassigned below
      # to workspace switching — niri's workspaces only run vertically,
      # so J/K is the natural fit for them.
      "Mod+Down".focus-window-down = [ ];
      "Mod+Up".focus-window-up = [ ];

      # Vim-style workspace focus. Mod+U/I below still works as a
      # secondary binding (niri upstream default).
      "Mod+J".focus-workspace-down = [ ];
      "Mod+K".focus-workspace-up = [ ];

      # Column / window move (Ctrl = move). Vim Ctrl+J/K mirrors the
      # focus binding above and moves the current column to the
      # workspace below/above. Arrow Ctrl+Down/Up keeps within-column
      # window movement so that primitive isn't lost.
      "Mod+Ctrl+Left".move-column-left = [ ];
      "Mod+Ctrl+Right".move-column-right = [ ];
      "Mod+Ctrl+H".move-column-left = [ ];
      "Mod+Ctrl+L".move-column-right = [ ];
      "Mod+Ctrl+Down".move-window-down = [ ];
      "Mod+Ctrl+Up".move-window-up = [ ];
      "Mod+Ctrl+J".move-column-to-workspace-down = [ ];
      "Mod+Ctrl+K".move-column-to-workspace-up = [ ];

      # First / last column
      "Mod+Home".focus-column-first = [ ];
      "Mod+End".focus-column-last = [ ];
      "Mod+Ctrl+Home".move-column-to-first = [ ];
      "Mod+Ctrl+End".move-column-to-last = [ ];

      # Monitor focus (Shift = monitor)
      "Mod+Shift+Left".focus-monitor-left = [ ];
      "Mod+Shift+Right".focus-monitor-right = [ ];
      "Mod+Shift+Down".focus-monitor-down = [ ];
      "Mod+Shift+Up".focus-monitor-up = [ ];
      "Mod+Shift+H".focus-monitor-left = [ ];
      "Mod+Shift+L".focus-monitor-right = [ ];
      "Mod+Shift+J".focus-monitor-down = [ ];
      "Mod+Shift+K".focus-monitor-up = [ ];

      # Move column to monitor (Shift+Ctrl)
      "Mod+Shift+Ctrl+Left".move-column-to-monitor-left = [ ];
      "Mod+Shift+Ctrl+Right".move-column-to-monitor-right = [ ];
      "Mod+Shift+Ctrl+Down".move-column-to-monitor-down = [ ];
      "Mod+Shift+Ctrl+Up".move-column-to-monitor-up = [ ];
      "Mod+Shift+Ctrl+H".move-column-to-monitor-left = [ ];
      "Mod+Shift+Ctrl+L".move-column-to-monitor-right = [ ];
      "Mod+Shift+Ctrl+J".move-column-to-monitor-down = [ ];
      "Mod+Shift+Ctrl+K".move-column-to-monitor-up = [ ];

      # Workspace focus / move (Page keys + u/i)
      "Mod+Page_Down".focus-workspace-down = [ ];
      "Mod+Page_Up".focus-workspace-up = [ ];
      "Mod+U".focus-workspace-down = [ ];
      "Mod+I".focus-workspace-up = [ ];
      "Mod+Ctrl+Page_Down".move-column-to-workspace-down = [ ];
      "Mod+Ctrl+Page_Up".move-column-to-workspace-up = [ ];
      "Mod+Ctrl+U".move-column-to-workspace-down = [ ];
      "Mod+Ctrl+I".move-column-to-workspace-up = [ ];
      "Mod+Shift+Page_Down".move-workspace-down = [ ];
      "Mod+Shift+Page_Up".move-workspace-up = [ ];
      "Mod+Shift+U".move-workspace-down = [ ];
      "Mod+Shift+I".move-workspace-up = [ ];

      # Scroll wheel = workspaces / columns
      "Mod+WheelScrollDown" = {
        _props.cooldown-ms = 150;
        focus-workspace-down = [ ];
      };
      "Mod+WheelScrollUp" = {
        _props.cooldown-ms = 150;
        focus-workspace-up = [ ];
      };
      "Mod+Ctrl+WheelScrollDown" = {
        _props.cooldown-ms = 150;
        move-column-to-workspace-down = [ ];
      };
      "Mod+Ctrl+WheelScrollUp" = {
        _props.cooldown-ms = 150;
        move-column-to-workspace-up = [ ];
      };
      "Mod+WheelScrollRight".focus-column-right = [ ];
      "Mod+WheelScrollLeft".focus-column-left = [ ];
      "Mod+Ctrl+WheelScrollRight".move-column-right = [ ];
      "Mod+Ctrl+WheelScrollLeft".move-column-left = [ ];
      "Mod+Shift+WheelScrollDown".focus-column-right = [ ];
      "Mod+Shift+WheelScrollUp".focus-column-left = [ ];
      "Mod+Ctrl+Shift+WheelScrollDown".move-column-right = [ ];
      "Mod+Ctrl+Shift+WheelScrollUp".move-column-left = [ ];

      # Numeric workspace switch + move
      "Mod+1".focus-workspace = 1;
      "Mod+2".focus-workspace = 2;
      "Mod+3".focus-workspace = 3;
      "Mod+4".focus-workspace = 4;
      "Mod+5".focus-workspace = 5;
      "Mod+6".focus-workspace = 6;
      "Mod+7".focus-workspace = 7;
      "Mod+8".focus-workspace = 8;
      "Mod+9".focus-workspace = 9;
      "Mod+Shift+1".move-column-to-workspace = 1;
      "Mod+Shift+2".move-column-to-workspace = 2;
      "Mod+Shift+3".move-column-to-workspace = 3;
      "Mod+Shift+4".move-column-to-workspace = 4;
      "Mod+Shift+5".move-column-to-workspace = 5;
      "Mod+Shift+6".move-column-to-workspace = 6;
      "Mod+Shift+7".move-column-to-workspace = 7;
      "Mod+Shift+8".move-column-to-workspace = 8;
      "Mod+Shift+9".move-column-to-workspace = 9;

      # Window switcher (Super+Tab) & previous workspace toggle (Alt+Tab),
      # matching Umbriel.
      "Mod+Tab" = {
        _props = {
          repeat = false;
          hotkey-overlay-title = "Window switcher";
        };
        spawn = [
          "noctalia"
          "msg"
          "window-switcher"
        ];
      };
      "Alt+Tab".focus-workspace-previous = [ ];

      # Consume / expel
      "Mod+BracketLeft".consume-or-expel-window-left = [ ];
      "Mod+BracketRight".consume-or-expel-window-right = [ ];
      "Mod+Period".expel-window-from-column = [ ];

      # Sizing
      "Mod+R".switch-preset-column-width = [ ];
      "Mod+Shift+R".switch-preset-window-height = [ ];
      "Mod+Ctrl+R".reset-window-height = [ ];
      "Mod+F".maximize-column = [ ];
      "Mod+Shift+F".fullscreen-window = [ ];
      "Mod+Ctrl+F".expand-column-to-available-width = [ ];
      "Mod+C".center-column = [ ];
      "Mod+Ctrl+C".center-visible-columns = [ ];
      "Mod+Minus".set-column-width = "-10%";
      "Mod+Equal".set-column-width = "+10%";
      "Mod+Shift+Minus".set-window-height = "-10%";
      "Mod+Shift+Equal".set-window-height = "+10%";

      # Floating + tabbed display
      "Mod+V".toggle-window-floating = [ ];
      "Mod+Shift+V".switch-focus-between-floating-and-tiling = [ ];
      "Mod+W".toggle-column-tabbed-display = [ ];

      # Screenshots
      "Print".screenshot = [ ];
      "Ctrl+Print".screenshot-screen = [ ];
      "Alt+Print".screenshot-window = [ ];
      # Region capture into Noctalia's annotation editor. Done saves to
      # ~/Pictures/Screenshots and copies to the clipboard. See
      # programs.noctalia.settings.shell.screenshot.
      "Mod+Alt+S" = {
        _props.hotkey-overlay-title = "Annotate Screenshot (region)";
        spawn = [
          "noctalia"
          "msg"
          "screenshot-region"
        ];
      };
      "Mod+Alt+Shift+S" = {
        _props.hotkey-overlay-title = "Screen OCR (copy text)";
        spawn = "${lib.getExe config.my.scripts.screenOcr}";
      };

      # Screen recording via the noctalia/screen_recorder plugin. Each bind is
      # a toggle: it starts a recording when idle and stops the current one
      # otherwise. The trailing word is the capture source for a START.
      # `focused` records the focused output. `region` opens a slurp picker
      # first. Recordings go to ~/Videos/Recordings, and stopping posts a
      # notification with the path.
      "Mod+Alt+R" = {
        _props.hotkey-overlay-title = "Toggle Screen Recording";
        spawn = [
          "noctalia"
          "msg"
          "plugin"
          "noctalia/screen_recorder:service"
          "all"
          "toggle"
          "focused"
        ];
      };
      "Mod+Alt+Shift+R" = {
        _props.hotkey-overlay-title = "Toggle Region Recording";
        spawn = [
          "noctalia"
          "msg"
          "plugin"
          "noctalia/screen_recorder:service"
          "all"
          "toggle"
          "region"
        ];
      };

      # Colour picker: Noctalia v5.7 native zoomable loupe, copies #rrggbb to
      # the clipboard across compositors (replaces the custom pick-color /
      # hyprpicker wrapper).
      "Mod+Alt+C" = {
        _props.hotkey-overlay-title = "Colour Picker";
        spawn = [
          "noctalia"
          "msg"
          "color-pick"
        ];
      };

      # Default dictation is hold-Right-Ctrl (push-to-talk via voxtype's evdev
      # listener). Mod+Alt+V toggles the `prompt` profile (#236), which runs
      # speech through the local fast Ollama model to format a clean coding-agent
      # prompt and types it into the focused window.
      "Mod+Alt+V" = {
        _props.hotkey-overlay-title = "Dictate Agent Prompt (Toggle)";
        spawn = [
          "${config.services.voxtype.package}/bin/voxtype"
          "record"
          "toggle"
          "--profile"
          "prompt"
        ];
      };
      "Mod+Alt+A" = {
        _props.hotkey-overlay-title = "Quick Ask (Local LLM → Claude)";
        spawn = [
          "${config.my.scripts.quickAsk}/bin/quick-ask"
          "--window"
        ];
      };

      # Session
      "Mod+Shift+E".quit = [ ];
      "Mod+Shift+P".power-off-monitors = [ ];
      "Mod+Ctrl+Shift+T".toggle-debug-tint = [ ];

      # Lock. Noctalia does NOT subscribe to logind's Lock signal, so
      # `loginctl lock-session` is a no-op here — lock through Noctalia's IPC,
      # which raises its WlSessionLock directly.
      "Super+Alt+L" = {
        _props.hotkey-overlay-title = "Lock Screen";
        spawn = [
          "noctalia"
          "msg"
          "session"
          "lock"
        ];
      };

      # Keep-awake toggle (Omarchy-style idle toggle, but sleep-only): holds a
      # logind sleep + lid-switch block in a transient keepawake.service until
      # pressed again. The 10-min lock and 11-min screen-off still fire — see
      # the keepawake script in home/scripts.nix for why this is not Noctalia's
      # caffeine. Absolute store path so the bind never depends on niri's PATH.
      "Mod+Alt+I" = {
        _props.hotkey-overlay-title = "Toggle Keep-Awake";
        spawn = [
          "${config.my.scripts.keepawake}/bin/keepawake"
          "--toggle"
        ];
      };

      # Media keys — PipeWire sinks via wpctl, transport via playerctl.
      #
      # These and the brightness keys are HIDDEN from the hotkey overlay
      # (hotkey-overlay-title=null). The overlay can only print a key as its
      # raw keysym (`XF86AudioLowerVolume`), which reads like a label rather
      # than a key. The F-row keys are labelled on the keyboard itself anyway.
      "XF86AudioRaiseVolume" = {
        _props.hotkey-overlay-title = null;
        spawn = [
          "wpctl"
          "set-volume"
          "@DEFAULT_AUDIO_SINK@"
          "5%+"
        ];
      };
      "XF86AudioLowerVolume" = {
        _props.hotkey-overlay-title = null;
        spawn = [
          "wpctl"
          "set-volume"
          "@DEFAULT_AUDIO_SINK@"
          "5%-"
        ];
      };
      "XF86AudioMute" = {
        _props.hotkey-overlay-title = null;
        spawn = [
          "wpctl"
          "set-mute"
          "@DEFAULT_AUDIO_SINK@"
          "toggle"
        ];
      };
      "XF86AudioMicMute" = {
        _props.hotkey-overlay-title = null;
        spawn = [
          "wpctl"
          "set-mute"
          "@DEFAULT_AUDIO_SOURCE@"
          "toggle"
        ];
      };
      "XF86AudioPlay" = {
        _props.hotkey-overlay-title = null;
        spawn = [
          "playerctl"
          "play-pause"
        ];
      };
      "XF86AudioNext" = {
        _props.hotkey-overlay-title = null;
        spawn = [
          "playerctl"
          "next"
        ];
      };
      "XF86AudioPrev" = {
        _props.hotkey-overlay-title = null;
        spawn = [
          "playerctl"
          "previous"
        ];
      };

      # Brightness — Framework keyboard top row.
      "XF86MonBrightnessUp" = {
        _props.hotkey-overlay-title = null;
        spawn = [
          "brightnessctl"
          "s"
          "5%+"
        ];
      };
      "XF86MonBrightnessDown" = {
        _props.hotkey-overlay-title = null;
        spawn = [
          "brightnessctl"
          "s"
          "5%-"
        ];
      };
    };
  };
}
