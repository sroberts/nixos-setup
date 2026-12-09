# Umbriel Wayland compositor configuration (side-by-side with niri).
{
  config,
  lib,
  osConfig,
  ...
}:
{
  # Umbriel config — side-by-side compositor from the Noctalia ecosystem
  # (picked in noctalia-greeter via the session menu / F3). Mirrors the niri
  # setup above (outputs, touchpad, lid-close lock, screensaver rule, and the
  # full keybind muscle-memory map) while keeping Umbriel's own defaults for
  # scrolling layout, Noctalia layer blur, and portal helper floating rules.
  #
  # Unlike niri-nix, Umbriel's HM module does not run build-time validation
  # (upstream removed `validateConfig`); check changes with
  # `umbriel config validate` after building.
  programs.umbriel = {
    enable = true;
    # Same store path the NixOS module installs, so CLI and compositor stay in
    # lockstep (matching wayland.windowManager.niri.package above).
    package = osConfig.programs.umbriel.package;

    settings = {
      # Include Umbriel's bundled GLSL effects (`include.files`) alongside the
      # optional ~/.config/umbriel/noctalia.toml written by Noctalia's builtin
      # `umbriel` template. Keeping `include.optional.files` as this exact
      # single-entry array lets Noctalia's apply.sh `cmp -s` short-circuit
      # without touching the read-only HM store symlink (apply.sh leaves
      # user-owned entries in `[include].files` untouched).
      include = {
        files = [
          "${osConfig.programs.umbriel.package}/share/umbriel/effects/animation/workspace_wipe/effect.toml"
          "${osConfig.programs.umbriel.package}/share/umbriel/effects/border/pulse/effect.toml"
          "${osConfig.programs.umbriel.package}/share/umbriel/effects/screen/vignette/effect.toml"
        ];
        optional.files = [ "noctalia.toml" ];
      };

      # Noctalia runs as a systemd user unit bound to graphical-session.target
      # (which umbriel.service brings up once ready), so `general.autostart` is
      # deliberately omitted — no duplicate bars on rebuild.
      # `show_cheatsheet = false` matches niri's `hotkey-overlay.skip-at-startup`;
      # the cheatsheet is still one key away on Mod+Shift+Slash and the system menu.
      general.show_cheatsheet = false;

      # Lock on lid close on AC (same rationale as niri's switch-events.lid-close:
      # HandleLidSwitchExternalPower = "ignore" so swayidle's before-sleep never
      # fires when plugged in). Absolute store path so the hook does not depend
      # on PATH. Note: unlike niri (edge-triggered), Umbriel also runs the
      # matching lid event once at startup if the lid is already closed.
      events.lid_close = "${config.programs.noctalia.package}/bin/noctalia msg session lock";

      input.touchpad = {
        tap = true;
        natural_scroll = true;
        disable_while_typing = true;
      };

      # Monitor layout matching niri above (make + model + serial, matching
      # `umbriel outputs` Config name). Unlike niri, Umbriel defaults `scale`
      # to 1.0 instead of guessing from DPI, so the Framework 13 2.8K panel
      # (2880x1920) sets `scale = 2.0` explicitly to land on the same 1440x960
      # logical size and bottom-aligned y = 480 offset next to the Dell.
      #
      # Per-output layouts lean into Umbriel's multi-layout support: the wide
      # 32" Dell stays on scrolling ribbons, while the compact 13.5" Framework
      # panel defaults to dwindle tiling so windows fill the screen cleanly
      # without horizontal scrolling (any workspace can still flip on the fly
      # with Mod+Alt+T, the `manage` submap, or the Noctalia companion widget).
      output = {
        "Dell Inc. DELL P3221D C57ZQ83" = {
          position = [
            0
            0
          ];
          layout.mode = "scrolling";
        };
        "BOE NE135A1M-NY1 Unknown" = {
          scale = 2.0;
          position = [
            2560
            480
          ];
          layout.mode = "dwindle";
        };
      };

      layout = {
        extent_presets = [
          0.333
          0.5
          0.667
        ];
        scrolling = {
          default_extent_fraction = 0.5;
          center_on_overview_select = true;
        };
        dwindle.preserve_split = true;
        master.default_width_fraction = 0.55;
      };

      # SceneFX visual polish: crisp double borders, deeper multi-pass blur,
      # soft drop shadows, and translucent window drag feedback. Palette colors
      # come from Noctalia's generated ~/.config/umbriel/noctalia.toml.
      appearance = {
        prefer_no_csd = true;
        corner_radius = 10;
        border_width = 2;
        outer_border_width = 1;
        drag_opacity = 0.85;
        blur = {
          enabled = true;
          radius = 6;
          passes = 3;
          noise = 0.02;
          brightness = 0.9;
          contrast = 0.95;
          saturation = 1.15;
        };
        shadow = {
          enabled = true;
          softness = 16;
          offset_x = 0;
          offset_y = 4;
        };
      };

      # Bundled GLSL effects (included above):
      #   - border = "pulse": subtle palette-aware pulse on the focused window
      #     border (toggle on/off anytime with Mod+Alt+B).
      #   - screen_cast = "vignette": local-only vignette framing the shared
      #     output during portal screen shares (in_capture defaults to false).
      effects = {
        border = "pulse";
        screen_cast = "vignette";
      };

      animation = {
        dialogs.dim = 0.3;
        dim_unfocused.dim = 0.08;
        scratchpad = {
          blur = true;
          dim = 0.25;
        };
        workspaces = {
          style = "reveal";
          effect = "workspace_wipe";
          duration_ms = 260;
          curve = "easeout";
        };
      };

      # Top-left hot corner opens the workspace overview after a brief dwell.
      hot_corners.top_left = {
        enabled = true;
        delay_ms = 350;
        action = "overview-open";
      };

      # Scratchpads: `stash` for tucking arbitrary windows away (Mod+Grave),
      # plus `term` for a persistent drop-down Ghostty shell (Mod+Shift+Return).
      # Declaring any [[scratchpad]] turns off Umbriel's implicit unnamed
      # scratchpad (and reserves the name `default`), so `stash` is declared
      # explicitly and named in the binds below.
      scratchpad = [
        {
          name = "stash";
          proportional_size = true;
        }
        {
          name = "term";
          spawn_when_empty = "${lib.getExe config.programs.ghostty.package} --class=dev.sjr.scratchpad-term";
          hide_when_empty = true;
          proportional_size = true;
          modal = false;
        }
      ];

      # Window rules combine in order. Includes Umbriel's stock Noctalia/portal
      # floating rules, Umbriel-only Ghostty translucency+blur (leaving niri's
      # Ghostty untouched), the drop-down terminal scratchpad, 1Password
      # capture-blocking, and the fullscreen screensaver rule matching niri.
      window_rule = [
        { blur = true; }
        {
          match.app_id = "^(com\\.mitchellh\\.ghostty|dev\\.sjr\\.scratchpad-term)$";
          opacity = 0.92;
          blur = true;
        }
        {
          match.app_id = "^dev\\.sjr\\.scratchpad-term$";
          default_scratchpad = "term";
          default_floating_size = {
            width = 0.72;
            height = 0.65;
          };
        }
        {
          match.app_id = "^1password$";
          block_capture = true;
        }
        {
          match.app_id = "^dev\\.sjr\\.screensaver$";
          default_fullscreen = true;
          default_focused = true;
          opacity = 1.0;
        }
        {
          match.app_id = "^dev\\.noctalia\\.Noctalia$";
          default_floating = true;
          default_floating_size_px = {
            width = 1020;
            height = 900;
          };
        }
        {
          match.app_id = "^dev\\.noctalia\\.UmbrielSharePicker$";
          default_floating = true;
          default_floating_size_px = {
            width = 800;
            height = 600;
          };
        }
        {
          match.app_id = "^dev\\.noctalia\\.UmbrielShortcuts$";
          default_floating = true;
          default_floating_size_px = {
            width = 940;
            height = 640;
          };
        }
        {
          match.title = "^(Picture-in-Picture|Picture in picture)$";
          default_floating = true;
          default_maximize = false;
          default_position = {
            x = 20;
            y = 20;
            anchor = "bottom_right";
          };
        }
      ];

      # Noctalia shell layer blur (from upstream examples/config.toml), plus
      # hiding notifications from screenshots and portal screen shares.
      layer_rule = [
        {
          match.namespace = "^noctalia-(bar-[^\"]+|notification|dock|panel|attached-panel|osd|desktop-widget-[^\"]*)$";
          blur = true;
          blur_ignore_alpha = 0.4;
          blur_popups = true;
        }
        {
          match.namespace = "^noctalia-(notification|dock|panel|attached-panel|osd)$";
          blur_optimized = false;
        }
        {
          match.namespace = "^noctalia-notification$";
          block_capture = true;
        }
      ];

      # Defining [keybinds] replaces Umbriel's built-in bind set, so every
      # active bind is declared here — mirroring niri's binds 1:1, plus
      # Umbriel-native extras: workspace overview (Mod+O) & live window spread
      # (Mod+Alt+O), scratchpads (Mod+Grave / Mod+Shift+Return), per-workspace
      # layout toggle (Mod+Alt+T), border effect toggle (Mod+Alt+B), the modal
      # `manage` submap (Mod+M), and shortcuts-inhibit escape (Mod+Shift+Escape).
      keybinds = {
        # Help + menus + spawn
        "Mod+Shift+Slash" = {
          action = "spawn ${config.my.scripts.keybindsMenu}/bin/keybinds-menu";
          repeat = false;
        };
        "Mod+Alt+Space" = {
          action = "spawn ${config.my.scripts.systemMenu}/bin/system-menu";
          repeat = false;
        };
        "Mod+T" = {
          action = "spawn ghostty";
          repeat = false;
        };
        "Mod+Return" = {
          action = "spawn ghostty";
          repeat = false;
        };
        "Mod+Space" = {
          action = "spawn noctalia msg panel-toggle launcher";
          repeat = false;
        };
        "Mod+D" = {
          action = "spawn noctalia msg panel-toggle launcher";
          repeat = false;
        };
        "Mod+Ctrl+E" = {
          action = "spawn noctalia msg panel-toggle launcher '/emo '";
          repeat = false;
        };

        # Launch-or-focus app binds (same scripts and regexes as niri)
        "Mod+Shift+B" = {
          action = "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^chromium(-browser)?$' chromium";
          repeat = false;
        };
        "Mod+Shift+O" = {
          action = "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^(md\\.obsidian\\.)?obsidian$' obsidian";
          repeat = false;
        };
        "Mod+Shift+S" = {
          action = "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^slack$' slack";
          repeat = false;
        };
        "Mod+Shift+G" = {
          action = "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^signal(-desktop)?$' signal-desktop";
          repeat = false;
        };
        "Mod+Shift+M" = {
          action = "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^spotify$' spotify";
          repeat = false;
        };
        "Mod+Shift+N" = {
          action = "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^dev\\.noctalia\\.luciole$' luciole";
          repeat = false;
        };
        "Mod+Shift+A" = {
          action = "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^(hermes|com\\.nousresearch\\.hermes)$' hermes-desktop";
          repeat = false;
        };

        # Web apps
        "Mod+Shift+C" = {
          action = "spawn ${lib.getExe config.my.scripts.webappLaunch} 'https://claude.ai/'";
          repeat = false;
        };
        "Mod+Alt+W" = {
          action = "spawn ${lib.getExe config.my.scripts.webappMenu}";
          repeat = false;
        };

        # Window close
        "Mod+Q" = {
          action = "window-close";
          repeat = false;
        };

        # Column focus (arrows + vim keys)
        "Mod+Left" = "window-focus-left";
        "Mod+Right" = "window-focus-right";
        "Mod+H" = "window-focus-left";
        "Mod+L" = "window-focus-right";

        # Window focus within column (arrows) + vim J/K workspace switching
        "Mod+Down" = "window-focus-down";
        "Mod+Up" = "window-focus-up";
        "Mod+J" = "workspace-next";
        "Mod+K" = "workspace-previous";

        # Column / window move (Ctrl = move)
        "Mod+Ctrl+Left" = "column-move-left";
        "Mod+Ctrl+Right" = "column-move-right";
        "Mod+Ctrl+H" = "column-move-left";
        "Mod+Ctrl+L" = "column-move-right";
        "Mod+Ctrl+Down" = "window-move-down";
        "Mod+Ctrl+Up" = "window-move-up";
        "Mod+Ctrl+J" = "column-move-to-workspace-next";
        "Mod+Ctrl+K" = "column-move-to-workspace-previous";

        # First / last column
        "Mod+Home" = "column-focus-first";
        "Mod+End" = "column-focus-last";
        "Mod+Ctrl+Home" = "column-move-to-first";
        "Mod+Ctrl+End" = "column-move-to-last";

        # Monitor focus (Shift = monitor)
        "Mod+Shift+Left" = "output-focus-left";
        "Mod+Shift+Right" = "output-focus-right";
        "Mod+Shift+Down" = "output-focus-down";
        "Mod+Shift+Up" = "output-focus-up";
        "Mod+Shift+H" = "output-focus-left";
        "Mod+Shift+L" = "output-focus-right";
        "Mod+Shift+J" = "output-focus-down";
        "Mod+Shift+K" = "output-focus-up";

        # Move column to monitor (Shift+Ctrl)
        "Mod+Shift+Ctrl+Left" = "column-move-to-output-left";
        "Mod+Shift+Ctrl+Right" = "column-move-to-output-right";
        "Mod+Shift+Ctrl+Down" = "column-move-to-output-down";
        "Mod+Shift+Ctrl+Up" = "column-move-to-output-up";
        "Mod+Shift+Ctrl+H" = "column-move-to-output-left";
        "Mod+Shift+Ctrl+L" = "column-move-to-output-right";
        "Mod+Shift+Ctrl+J" = "column-move-to-output-down";
        "Mod+Shift+Ctrl+K" = "column-move-to-output-up";

        # Workspace focus / move (Page keys + U/I)
        "Mod+Page_Down" = "workspace-next";
        "Mod+Page_Up" = "workspace-previous";
        "Mod+U" = "workspace-next";
        "Mod+I" = "workspace-previous";
        "Mod+Ctrl+Page_Down" = "column-move-to-workspace-next";
        "Mod+Ctrl+Page_Up" = "column-move-to-workspace-previous";
        "Mod+Ctrl+U" = "column-move-to-workspace-next";
        "Mod+Ctrl+I" = "column-move-to-workspace-previous";
        "Mod+Shift+Page_Down" = "workspace-move-down";
        "Mod+Shift+Page_Up" = "workspace-move-up";
        "Mod+Shift+U" = "workspace-move-down";
        "Mod+Shift+I" = "workspace-move-up";

        # Scroll wheel = workspaces / columns
        "Mod+WheelDown" = {
          action = "workspace-next";
          cooldown_ms = 150;
        };
        "Mod+WheelUp" = {
          action = "workspace-previous";
          cooldown_ms = 150;
        };
        "Mod+Ctrl+WheelDown" = {
          action = "column-move-to-workspace-next";
          cooldown_ms = 150;
        };
        "Mod+Ctrl+WheelUp" = {
          action = "column-move-to-workspace-previous";
          cooldown_ms = 150;
        };
        "Mod+WheelRight" = "window-focus-right";
        "Mod+WheelLeft" = "window-focus-left";
        "Mod+Ctrl+WheelRight" = "column-move-right";
        "Mod+Ctrl+WheelLeft" = "column-move-left";
        "Mod+Shift+WheelDown" = "window-focus-right";
        "Mod+Shift+WheelUp" = "window-focus-left";
        "Mod+Ctrl+Shift+WheelDown" = "column-move-right";
        "Mod+Ctrl+Shift+WheelUp" = "column-move-left";

        # Numeric workspace switch + move (per-output dynamic slots)
        "Mod+1" = "workspace-switch --index 1";
        "Mod+2" = "workspace-switch --index 2";
        "Mod+3" = "workspace-switch --index 3";
        "Mod+4" = "workspace-switch --index 4";
        "Mod+5" = "workspace-switch --index 5";
        "Mod+6" = "workspace-switch --index 6";
        "Mod+7" = "workspace-switch --index 7";
        "Mod+8" = "workspace-switch --index 8";
        "Mod+9" = "workspace-switch --index 9";
        "Mod+Shift+1" = "column-move-to-workspace --index 1";
        "Mod+Shift+2" = "column-move-to-workspace --index 2";
        "Mod+Shift+3" = "column-move-to-workspace --index 3";
        "Mod+Shift+4" = "column-move-to-workspace --index 4";
        "Mod+Shift+5" = "column-move-to-workspace --index 5";
        "Mod+Shift+6" = "column-move-to-workspace --index 6";
        "Mod+Shift+7" = "column-move-to-workspace --index 7";
        "Mod+Shift+8" = "column-move-to-workspace --index 8";
        "Mod+Shift+9" = "column-move-to-workspace --index 9";

        # Previous workspace toggle + Umbriel overviews (workspace + live spread)
        "Mod+Tab" = "workspace-focus-last";
        "Mod+O" = {
          action = "overview-toggle";
          repeat = false;
        };
        "Mod+Alt+O" = {
          action = "overview-toggle spread";
          repeat = false;
        };

        # Scratchpads: Mod+Grave manages the `stash` scratchpad for tucking
        # any window away; Mod+Shift+Return summons the dedicated drop-down
        # Ghostty scratchpad (`term`).
        "Mod+Grave" = {
          action = "scratchpad-toggle stash";
          repeat = false;
        };
        "Mod+Shift+Grave" = {
          action = "window-move-to-scratchpad stash";
          repeat = false;
        };
        "Mod+Ctrl+Grave" = {
          action = "window-restore-from-scratchpad stash";
          repeat = false;
        };
        "Mod+Alt+Grave" = "scratchpad-focus-next stash";
        "Mod+Shift+Return" = {
          action = "scratchpad-toggle term";
          repeat = false;
        };

        # Consume / expel
        "Mod+BracketLeft" = "window-consume-or-expel-left";
        "Mod+BracketRight" = "window-consume-or-expel-right";
        "Mod+Period" = "window-consume-or-expel-right";

        # Sizing
        "Mod+R" = "window-cycle-primary-extent";
        "Mod+Shift+R" = "window-cycle-secondary-extent";
        "Mod+Ctrl+R" = "window-set-secondary-extent 0.5";
        "Mod+F" = {
          action = "window-toggle-maximize";
          repeat = false;
        };
        "Mod+Shift+F" = {
          action = "window-toggle-fullscreen";
          repeat = false;
        };
        "Mod+Ctrl+F" = {
          action = "window-toggle-maximize-to-edges";
          repeat = false;
        };
        "Mod+C" = "column-center";
        "Mod+Minus" = "window-modify-primary-extent -0.1";
        "Mod+Equal" = "window-modify-primary-extent +0.1";
        "Mod+Shift+Minus" = "window-modify-secondary-extent -0.1";
        "Mod+Shift+Equal" = "window-modify-secondary-extent +0.1";

        # Floating + tabbed display + per-workspace layout cycling
        "Mod+V" = {
          action = "window-toggle-floating";
          repeat = false;
        };
        "Mod+Shift+V" = {
          action = "window-focus-switch-floating";
          repeat = false;
        };
        "Mod+W" = {
          action = "column-toggle-tabbed";
          repeat = false;
        };
        "Mod+Alt+T" = {
          action = "workspace-set-layout toggle";
          repeat = false;
        };
        "Mod+Alt+B" = {
          action = "effect-border-toggle";
          repeat = false;
        };

        # Modal `manage` submap (Mod+M): quick resize, cross-monitor moves, and
        # direct layout/split control without 4-key chords. Exits on Escape,
        # Return, Mod+M, or after one-shot layout picks.
        "Mod+M" = {
          action = "submap manage";
          repeat = false;
        };
        "submap[manage],Escape" = "submap reset";
        "submap[manage],Return" = "submap reset";
        "submap[manage],Mod+M" = "submap reset";
        "submap[manage],H" = "window-modify-primary-extent -0.05";
        "submap[manage],L" = "window-modify-primary-extent +0.05";
        "submap[manage],K" = "window-modify-secondary-extent -0.05";
        "submap[manage],J" = "window-modify-secondary-extent +0.05";
        "submap[manage],Left" = "window-modify-primary-extent -0.05";
        "submap[manage],Right" = "window-modify-primary-extent +0.05";
        "submap[manage],Up" = "window-modify-secondary-extent -0.05";
        "submap[manage],Down" = "window-modify-secondary-extent +0.05";
        "submap[manage],Shift+H" = "column-move-to-output-left";
        "submap[manage],Shift+L" = "column-move-to-output-right";
        "submap[manage],Shift+K" = "column-move-to-output-up";
        "submap[manage],Shift+J" = "column-move-to-output-down";
        "submap[manage],1" = {
          action = "workspace-set-layout scrolling";
          submap = "reset";
        };
        "submap[manage],2" = {
          action = "workspace-set-layout dwindle";
          submap = "reset";
        };
        "submap[manage],3" = {
          action = "workspace-set-layout master";
          submap = "reset";
        };
        "submap[manage],4" = {
          action = "workspace-set-layout stacking";
          submap = "reset";
        };
        "submap[manage],S" = "layout-toggle-split";
        "submap[manage],BracketLeft" = "layout-master-count-decrease";
        "submap[manage],BracketRight" = "layout-master-count-increase";
        "submap[manage],C" = {
          action = "column-center";
          submap = "reset";
        };
        "submap[manage],P" = {
          action = "window-toggle-pinned";
          submap = "reset";
        };

        # Screenshots — routed through Noctalia (Umbriel has no built-in
        # screenshot action; shell.screenshot already targets ~/Pictures/Screenshots)
        "Print" = {
          action = "spawn noctalia msg screenshot-region";
          repeat = false;
        };
        "Ctrl+Print" = {
          action = "spawn noctalia msg screenshot-fullscreen";
          repeat = false;
        };
        "Alt+Print" = {
          action = "spawn noctalia msg screenshot-window";
          repeat = false;
        };
        "Mod+Alt+S" = {
          action = "spawn noctalia msg screenshot-region";
          repeat = false;
        };

        # Screen recording (Noctalia's screen_recorder plugin)
        "Mod+Alt+R" = {
          action = "spawn noctalia msg plugin noctalia/screen_recorder:service all toggle focused";
          repeat = false;
        };
        "Mod+Alt+Shift+R" = {
          action = "spawn noctalia msg plugin noctalia/screen_recorder:service all toggle region";
          repeat = false;
        };

        # Colour picker (hyprpicker on Umbriel, niri native on niri)
        "Mod+Alt+C" = {
          action = "spawn ${config.my.scripts.pickColor}/bin/pick-color";
          repeat = false;
        };

        # Session + lock + keep-awake
        "Mod+Shift+E" = {
          action = "session-quit";
          repeat = false;
        };
        "Mod+Shift+P" = {
          action = "dpms-off";
          repeat = false;
        };
        "Mod+Shift+Escape" = {
          action = "shortcuts-inhibit-toggle";
          allow_when_inhibited = true;
          repeat = false;
        };
        "Super+Alt+L" = {
          action = "spawn noctalia msg session lock";
          repeat = false;
        };
        "Mod+Alt+I" = {
          action = "spawn ${config.my.scripts.keepawake}/bin/config.my.scripts.keepawake --toggle";
          repeat = false;
        };

        # Media + brightness keys (allowed while locked, same utilities as niri)
        "XF86AudioRaiseVolume" = {
          action = "spawn wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+";
          allow_when_locked = true;
        };
        "XF86AudioLowerVolume" = {
          action = "spawn wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-";
          allow_when_locked = true;
        };
        "XF86AudioMute" = {
          action = "spawn wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
          allow_when_locked = true;
          repeat = false;
        };
        "XF86AudioMicMute" = {
          action = "spawn wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle";
          allow_when_locked = true;
          repeat = false;
        };
        "XF86AudioPlay" = {
          action = "spawn playerctl play-pause";
          allow_when_locked = true;
          repeat = false;
        };
        "XF86AudioNext" = {
          action = "spawn playerctl next";
          allow_when_locked = true;
        };
        "XF86AudioPrev" = {
          action = "spawn playerctl previous";
          allow_when_locked = true;
        };
        "XF86MonBrightnessUp" = {
          action = "spawn brightnessctl s 5%+";
          allow_when_locked = true;
        };
        "XF86MonBrightnessDown" = {
          action = "spawn brightnessctl s 5%-";
          allow_when_locked = true;
        };
      };
    };
  };
  xdg.configFile."umbriel/config.toml".force = true;

}
