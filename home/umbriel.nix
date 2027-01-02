# Umbriel Wayland compositor configuration (side-by-side with niri).
#
# Keybinds are declared once in `bindEntries` below and drive BOTH
# `programs.umbriel.settings.keybinds` and the `# Umbriel Config GUI keybind
# groups:` header comment consumed by Noctalia's `soul/umbriel-keybinds`
# hotkey overlay panel (Mod+Shift+/), so the overlay's category cards cannot
# drift from the active compositor binds.
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  noRepeat = action: {
    inherit action;
    repeat = false;
  };
  withCooldown = cooldown_ms: action: {
    inherit action cooldown_ms;
  };
  locked = action: {
    inherit action;
    allow_when_locked = true;
  };
  lockedNoRepeat = action: {
    inherit action;
    allow_when_locked = true;
    repeat = false;
  };
  resetSubmap = action: {
    inherit action;
    submap = "reset";
  };

  # Single source of truth for Umbriel keybinds and their overlay categories.
  # Each entry carries `binds` (merged into programs.umbriel.settings.keybinds)
  # and optionally `category` (emitted into the `# Umbriel Config GUI keybind
  # groups:` header comment read by Noctalia's `soul/umbriel-keybinds` panel).
  # Entries without `category` stay active in Umbriel under Ungrouped (e.g.
  # F-row media keys).
  bindEntries = [
    # ── Apps & Menus ────────────────────────────────────────────────────────
    {
      title = "App launcher";
      keys = "Super+Space / Super+D";
      category = "Apps & Menus";
      binds = {
        "Mod+Space" = noRepeat "spawn noctalia msg panel-toggle launcher";
        "Mod+D" = noRepeat "spawn noctalia msg panel-toggle launcher";
      };
    }
    {
      title = "System menu";
      category = "Apps & Menus";
      binds."Mod+Alt+Space" = noRepeat "spawn ${config.my.scripts.systemMenu}/bin/system-menu";
    }
    {
      title = "Web apps menu";
      category = "Apps & Menus";
      binds."Mod+Alt+W" = noRepeat "spawn ${lib.getExe config.my.scripts.webappMenu}";
    }
    {
      title = "USB devices (USBGuard)";
      category = "Apps & Menus";
      binds."Mod+Alt+U" = noRepeat "spawn ${lib.getExe config.my.scripts.usbguardMenu}";
    }
    {
      title = "Emoji picker";
      category = "Apps & Menus";
      binds."Mod+Ctrl+E" = noRepeat "spawn noctalia msg panel-toggle launcher '/emo '";
    }
    {
      title = "Keybinds overlay";
      category = "Apps & Menus";
      binds."Mod+Shift+Slash" = noRepeat "spawn noctalia msg panel-toggle soul/umbriel-keybinds:panel";
    }
    {
      title = "Terminal (Ghostty)";
      keys = "Super+Return / Super+T";
      category = "Apps & Menus";
      binds = {
        "Mod+Return" = noRepeat "spawn ghostty";
        "Mod+T" = noRepeat "spawn ghostty";
      };
    }
    {
      title = "Chromium";
      category = "Apps & Menus";
      binds."Mod+Shift+B" =
        noRepeat "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^chromium(-browser)?$' chromium";
    }
    {
      title = "Files (Luciole)";
      category = "Apps & Menus";
      binds."Mod+Shift+N" =
        noRepeat "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^dev\\.noctalia\\.luciole$' luciole";
    }
    {
      title = "Obsidian";
      category = "Apps & Menus";
      binds."Mod+Shift+O" =
        noRepeat "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^(md\\.obsidian\\.)?obsidian$' obsidian";
    }
    {
      title = "Claude";
      category = "Apps & Menus";
      binds."Mod+Shift+C" =
        noRepeat "spawn ${lib.getExe config.my.scripts.webappLaunch} 'https://claude.ai/'";
    }
    {
      title = "Hermes";
      category = "Apps & Menus";
      binds."Mod+Shift+A" =
        noRepeat "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^(hermes|com\\.nousresearch\\.hermes)$' hermes-desktop";
    }
    {
      title = "Slack";
      category = "Apps & Menus";
      binds."Mod+Shift+S" =
        noRepeat "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^slack$' slack";
    }
    {
      title = "Signal";
      category = "Apps & Menus";
      binds."Mod+Shift+G" =
        noRepeat "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^signal(-desktop)?$' signal-desktop";
    }
    {
      title = "Spotify";
      category = "Apps & Menus";
      binds."Mod+Shift+M" =
        noRepeat "spawn ${config.my.scripts.launchOrFocus}/bin/launch-or-focus '^spotify$' spotify";
    }

    # ── Scratchpads ─────────────────────────────────────────────────────────
    {
      title = "Drop-down terminal (term)";
      category = "Scratchpad";
      binds."Mod+Shift+Return" = noRepeat "scratchpad-toggle term";
    }
    {
      title = "System monitor scratchpad (btop)";
      category = "Scratchpad";
      binds."Mod+Alt+B" = noRepeat "scratchpad-toggle monitor";
    }
    {
      title = "Spotify scratchpad";
      category = "Scratchpad";
      binds."Mod+Alt+M" = noRepeat "scratchpad-toggle spotify";
    }
    {
      title = "Toggle stash scratchpad";
      category = "Scratchpad";
      binds."Mod+Grave" = noRepeat "scratchpad-toggle stash";
    }
    {
      title = "Move window to stash";
      category = "Scratchpad";
      binds."Mod+Shift+Grave" = noRepeat "window-move-to-scratchpad stash";
    }
    {
      title = "Restore window from stash";
      category = "Scratchpad";
      binds."Mod+Ctrl+Grave" = noRepeat "window-restore-from-scratchpad stash";
    }
    {
      title = "Cycle stash windows";
      category = "Scratchpad";
      binds."Mod+Alt+Grave" = "scratchpad-focus-next stash";
    }

    # ── Overviews & Layouts ─────────────────────────────────────────────────
    {
      title = "Workspace overview";
      keys = "Super+O / 4-finger ↑ / top-left corner";
      category = "Overview";
      binds."Mod+O" = noRepeat "overview-toggle";
    }
    {
      title = "Live window spread";
      keys = "Super+Alt+O / 4-finger ↓";
      category = "Overview";
      binds."Mod+Alt+O" = noRepeat "overview-toggle spread";
    }
    {
      title = "Cycle workspace layout";
      category = "Layout";
      binds."Mod+Alt+T" = noRepeat "workspace-set-layout toggle";
    }
    {
      title = "Toggle tabbed column";
      category = "Layout";
      binds."Mod+W" = noRepeat "column-toggle-tabbed";
    }
    {
      title = "Toggle floating window";
      category = "Layout";
      binds."Mod+V" = noRepeat "window-toggle-floating";
    }
    {
      title = "Switch tiled / floating focus";
      category = "Layout";
      binds."Mod+Shift+V" = noRepeat "window-focus-switch-floating";
    }

    # ── Modal `manage` submap (Mod+M) ───────────────────────────────────────
    {
      title = "Manage mode (enter / exit)";
      keys = "Super+M (Esc / Return exits)";
      category = "Manage";
      binds = {
        "Mod+M" = noRepeat "submap manage";
        "submap[manage],Escape" = "submap reset";
        "submap[manage],Return" = "submap reset";
        "submap[manage],Mod+M" = "submap reset";
      };
    }
    {
      title = "Resize column width ±5%";
      keys = "Manage: H / L or ← / →";
      category = "Manage";
      binds = {
        "submap[manage],H" = "window-modify-primary-extent -0.05";
        "submap[manage],L" = "window-modify-primary-extent +0.05";
        "submap[manage],Left" = "window-modify-primary-extent -0.05";
        "submap[manage],Right" = "window-modify-primary-extent +0.05";
      };
    }
    {
      title = "Resize window height ±5%";
      keys = "Manage: K / J or ↑ / ↓";
      category = "Manage";
      binds = {
        "submap[manage],K" = "window-modify-secondary-extent -0.05";
        "submap[manage],J" = "window-modify-secondary-extent +0.05";
        "submap[manage],Up" = "window-modify-secondary-extent -0.05";
        "submap[manage],Down" = "window-modify-secondary-extent +0.05";
      };
    }
    {
      title = "Move column to monitor (manage)";
      keys = "Manage: Shift+H / J / K / L";
      category = "Manage";
      binds = {
        "submap[manage],Shift+H" = "column-move-to-output-left";
        "submap[manage],Shift+L" = "column-move-to-output-right";
        "submap[manage],Shift+K" = "column-move-to-output-up";
        "submap[manage],Shift+J" = "column-move-to-output-down";
      };
    }
    {
      title = "Set layout: scrolling / dwindle / master / stacking";
      keys = "Manage: 1 / 2 / 3 / 4 (auto-exit)";
      category = "Manage";
      binds = {
        "submap[manage],1" = resetSubmap "workspace-set-layout scrolling";
        "submap[manage],2" = resetSubmap "workspace-set-layout dwindle";
        "submap[manage],3" = resetSubmap "workspace-set-layout master";
        "submap[manage],4" = resetSubmap "workspace-set-layout stacking";
      };
    }
    {
      title = "Toggle dwindle split direction";
      keys = "Manage: S";
      category = "Manage";
      binds."submap[manage],S" = "layout-toggle-split";
    }
    {
      title = "Master window count - / +";
      keys = "Manage: [ / ]";
      category = "Manage";
      binds = {
        "submap[manage],BracketLeft" = "layout-master-count-decrease";
        "submap[manage],BracketRight" = "layout-master-count-increase";
      };
    }
    {
      title = "Center column (manage)";
      keys = "Manage: C (auto-exit)";
      category = "Manage";
      binds."submap[manage],C" = resetSubmap "column-center";
    }
    {
      title = "Toggle pinned window";
      keys = "Manage: P (auto-exit)";
      category = "Manage";
      binds."submap[manage],P" = resetSubmap "window-toggle-pinned";
    }

    # ── Windows & Sizing ────────────────────────────────────────────────────
    {
      title = "Close window";
      category = "Windows";
      binds."Mod+Q" = noRepeat "window-close";
    }
    {
      title = "Focus column left / right";
      keys = "Super+H / L or ← / →";
      category = "Windows";
      binds = {
        "Mod+Left" = "window-focus-left";
        "Mod+Right" = "window-focus-right";
        "Mod+H" = "window-focus-left";
        "Mod+L" = "window-focus-right";
        "Mod+WheelRight" = "window-focus-right";
        "Mod+WheelLeft" = "window-focus-left";
        "Mod+Shift+WheelDown" = "window-focus-right";
        "Mod+Shift+WheelUp" = "window-focus-left";
      };
    }
    {
      title = "Focus window up / down in column";
      keys = "Super+↑ / ↓";
      category = "Windows";
      binds = {
        "Mod+Down" = "window-focus-down";
        "Mod+Up" = "window-focus-up";
      };
    }
    {
      title = "Focus first / last column";
      keys = "Super+Home / End";
      category = "Windows";
      binds = {
        "Mod+Home" = "column-focus-first";
        "Mod+End" = "column-focus-last";
      };
    }
    {
      title = "Move column left / right";
      keys = "Super+Ctrl+H / L or ← / →";
      category = "Windows";
      binds = {
        "Mod+Ctrl+Left" = "column-move-left";
        "Mod+Ctrl+Right" = "column-move-right";
        "Mod+Ctrl+H" = "column-move-left";
        "Mod+Ctrl+L" = "column-move-right";
        "Mod+Ctrl+WheelRight" = "column-move-right";
        "Mod+Ctrl+WheelLeft" = "column-move-left";
        "Mod+Ctrl+Shift+WheelDown" = "column-move-right";
        "Mod+Ctrl+Shift+WheelUp" = "column-move-left";
      };
    }
    {
      title = "Move window up / down in column";
      keys = "Super+Ctrl+↑ / ↓";
      category = "Windows";
      binds = {
        "Mod+Ctrl+Down" = "window-move-down";
        "Mod+Ctrl+Up" = "window-move-up";
      };
    }
    {
      title = "Move column to first / last";
      keys = "Super+Ctrl+Home / End";
      category = "Windows";
      binds = {
        "Mod+Ctrl+Home" = "column-move-to-first";
        "Mod+Ctrl+End" = "column-move-to-last";
      };
    }
    {
      title = "Consume / expel window into column";
      keys = "Super+[ / ] (or Super+.)";
      category = "Windows";
      binds = {
        "Mod+BracketLeft" = "window-consume-or-expel-left";
        "Mod+BracketRight" = "window-consume-or-expel-right";
        "Mod+Period" = "window-consume-or-expel-right";
      };
    }
    {
      title = "Center column";
      category = "Windows";
      binds."Mod+C" = "column-center";
    }
    {
      title = "Cycle column width presets";
      category = "Windows";
      binds."Mod+R" = "window-cycle-primary-extent";
    }
    {
      title = "Cycle window height presets";
      category = "Windows";
      binds."Mod+Shift+R" = "window-cycle-secondary-extent";
    }
    {
      title = "Reset window height to 50%";
      category = "Windows";
      binds."Mod+Ctrl+R" = "window-set-secondary-extent 0.5";
    }
    {
      title = "Resize column width ±10%";
      keys = "Super+- / =";
      category = "Windows";
      binds = {
        "Mod+Minus" = "window-modify-primary-extent -0.1";
        "Mod+Equal" = "window-modify-primary-extent +0.1";
      };
    }
    {
      title = "Resize window height ±10%";
      keys = "Super+Shift+- / =";
      category = "Windows";
      binds = {
        "Mod+Shift+Minus" = "window-modify-secondary-extent -0.1";
        "Mod+Shift+Equal" = "window-modify-secondary-extent +0.1";
      };
    }
    {
      title = "Maximize column";
      category = "Windows";
      binds."Mod+F" = noRepeat "window-toggle-maximize";
    }
    {
      title = "Fullscreen window";
      category = "Windows";
      binds."Mod+Shift+F" = noRepeat "window-toggle-fullscreen";
    }
    {
      title = "Maximize window to edges";
      category = "Windows";
      binds."Mod+Ctrl+F" = noRepeat "window-toggle-maximize-to-edges";
    }

    # ── Workspaces & Monitors ───────────────────────────────────────────────
    {
      title = "Next / previous workspace";
      keys = "Super+J / K (U/I, PgDn/PgUp, Wheel, 3-finger ↑/↓)";
      category = "Workspaces";
      binds = {
        "Mod+J" = "workspace-next";
        "Mod+K" = "workspace-previous";
        "Mod+Page_Down" = "workspace-next";
        "Mod+Page_Up" = "workspace-previous";
        "Mod+U" = "workspace-next";
        "Mod+I" = "workspace-previous";
        "Mod+WheelDown" = withCooldown 150 "workspace-next";
        "Mod+WheelUp" = withCooldown 150 "workspace-previous";
      };
    }
    {
      title = "Switch to workspace 1–9";
      keys = "Super+1..9";
      category = "Workspaces";
      binds = lib.listToAttrs (
        map (n: lib.nameValuePair "Mod+${toString n}" "workspace-switch --index ${toString n}") (
          lib.range 1 9
        )
      );
    }
    {
      title = "Window switcher";
      category = "Overview";
      binds."Mod+Tab" = noRepeat "spawn noctalia msg window-switcher";
    }
    {
      title = "Previous active workspace";
      category = "Workspaces";
      binds."Alt+Tab" = "workspace-focus-last";
    }
    {
      title = "Move column to next / prev workspace";
      keys = "Super+Ctrl+J / K (U/I, PgDn/PgUp, Ctrl+Wheel)";
      category = "Workspaces";
      binds = {
        "Mod+Ctrl+J" = "column-move-to-workspace-next";
        "Mod+Ctrl+K" = "column-move-to-workspace-previous";
        "Mod+Ctrl+Page_Down" = "column-move-to-workspace-next";
        "Mod+Ctrl+Page_Up" = "column-move-to-workspace-previous";
        "Mod+Ctrl+U" = "column-move-to-workspace-next";
        "Mod+Ctrl+I" = "column-move-to-workspace-previous";
        "Mod+Ctrl+WheelDown" = withCooldown 150 "column-move-to-workspace-next";
        "Mod+Ctrl+WheelUp" = withCooldown 150 "column-move-to-workspace-previous";
      };
    }
    {
      title = "Move column to workspace 1–9";
      keys = "Super+Shift+1..9";
      category = "Workspaces";
      binds = lib.listToAttrs (
        map (
          n: lib.nameValuePair "Mod+Shift+${toString n}" "column-move-to-workspace --index ${toString n}"
        ) (lib.range 1 9)
      );
    }
    {
      title = "Reorder workspace down / up";
      keys = "Super+Shift+U / I (PgDn/PgUp)";
      category = "Workspaces";
      binds = {
        "Mod+Shift+Page_Down" = "workspace-move-down";
        "Mod+Shift+Page_Up" = "workspace-move-up";
        "Mod+Shift+U" = "workspace-move-down";
        "Mod+Shift+I" = "workspace-move-up";
      };
    }
    {
      title = "Focus monitor";
      keys = "Super+Shift+H / J / K / L or Arrows";
      category = "Monitors";
      binds = {
        "Mod+Shift+Left" = "output-focus-left";
        "Mod+Shift+Right" = "output-focus-right";
        "Mod+Shift+Down" = "output-focus-down";
        "Mod+Shift+Up" = "output-focus-up";
        "Mod+Shift+H" = "output-focus-left";
        "Mod+Shift+L" = "output-focus-right";
        "Mod+Shift+J" = "output-focus-down";
        "Mod+Shift+K" = "output-focus-up";
      };
    }
    {
      title = "Move column to monitor";
      keys = "Super+Shift+Ctrl+H / J / K / L or Arrows";
      category = "Monitors";
      binds = {
        "Mod+Shift+Ctrl+Left" = "column-move-to-output-left";
        "Mod+Shift+Ctrl+Right" = "column-move-to-output-right";
        "Mod+Shift+Ctrl+Down" = "column-move-to-output-down";
        "Mod+Shift+Ctrl+Up" = "column-move-to-output-up";
        "Mod+Shift+Ctrl+H" = "column-move-to-output-left";
        "Mod+Shift+Ctrl+L" = "column-move-to-output-right";
        "Mod+Shift+Ctrl+J" = "column-move-to-output-down";
        "Mod+Shift+Ctrl+K" = "column-move-to-output-up";
      };
    }

    # ── Capture & Tools ─────────────────────────────────────────────────────
    {
      title = "Screenshot region (annotated)";
      keys = "Print / Super+Alt+S";
      category = "Capture";
      binds = {
        "Print" = noRepeat "spawn noctalia msg screenshot-region";
        "Mod+Alt+S" = noRepeat "spawn noctalia msg screenshot-region";
      };
    }
    {
      title = "Screen OCR (copy text)";
      category = "Capture";
      binds."Mod+Alt+Shift+S" = noRepeat "spawn ${lib.getExe config.my.scripts.screenOcr}";
    }
    {
      title = "Screenshot fullscreen";
      category = "Capture";
      binds."Ctrl+Print" = noRepeat "spawn noctalia msg screenshot-fullscreen";
    }
    {
      title = "Screenshot window";
      category = "Capture";
      binds."Alt+Print" = noRepeat "spawn noctalia msg screenshot-window";
    }
    {
      title = "Record focused screen";
      category = "Capture";
      binds."Mod+Alt+R" =
        noRepeat "spawn noctalia msg plugin noctalia/screen_recorder:service all toggle focused";
    }
    {
      title = "Record selected region";
      category = "Capture";
      binds."Mod+Alt+Shift+R" =
        noRepeat "spawn noctalia msg plugin noctalia/screen_recorder:service all toggle region";
    }
    {
      title = "Color picker";
      category = "Capture";
      binds."Mod+Alt+C" = noRepeat "spawn noctalia msg color-pick";
    }
    {
      title = "Dictate agent prompt (toggle)";
      category = "Capture";
      binds."Mod+Alt+V" =
        noRepeat "spawn ${config.services.voxtype.package}/bin/voxtype record toggle --profile prompt";
    }
    {
      title = "Quick Ask (local LLM → Claude)";
      category = "Apps";
      binds."Mod+Alt+A" = noRepeat "spawn ${config.my.scripts.quickAsk}/bin/quick-ask --window";
    }

    # ── Session ─────────────────────────────────────────────────────────────
    {
      title = "Lock screen";
      category = "Session";
      binds."Super+Alt+L" = noRepeat "spawn noctalia msg session lock";
    }
    {
      title = "Toggle keep-awake";
      category = "Session";
      binds."Mod+Alt+I" = noRepeat "spawn ${config.my.scripts.keepawake}/bin/keepawake --toggle";
    }
    {
      title = "Turn displays off (DPMS)";
      category = "Session";
      binds."Mod+Shift+P" = noRepeat "dpms-off";
    }
    {
      title = "Toggle shortcuts inhibit (VMs / games)";
      category = "Session";
      binds."Mod+Shift+Escape" = {
        action = "shortcuts-inhibit-toggle";
        allow_when_inhibited = true;
        repeat = false;
      };
    }
    {
      title = "Log out (quit Umbriel)";
      category = "Session";
      binds."Mod+Shift+E" = noRepeat "session-quit";
    }

    # ── Media + brightness keys (omitted from cheatsheet; keycaps are labelled)
    {
      binds = {
        "XF86AudioRaiseVolume" = locked "spawn wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+";
        "XF86AudioLowerVolume" = locked "spawn wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-";
        "XF86AudioMute" = lockedNoRepeat "spawn wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
        "XF86AudioMicMute" = lockedNoRepeat "spawn wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle";
        "XF86AudioPlay" = lockedNoRepeat "spawn playerctl play-pause";
        "XF86AudioNext" = locked "spawn playerctl next";
        "XF86AudioPrev" = locked "spawn playerctl previous";
        "XF86MonBrightnessUp" = locked "spawn brightnessctl s 5%+";
        "XF86MonBrightnessDown" = locked "spawn brightnessctl s 5%-";
      };
    }
  ];

  # Group metadata consumed by Noctalia's `soul/umbriel-keybinds` panel
  # (lib/config.luau `GROUP_MARKER`), derived directly from `bindEntries` so
  # every shortcut lands in its declared category card with zero duplication.
  groupNames = lib.unique (map (e: e.category) (builtins.filter (e: e ? category) bindEntries));
  groupAssignments = lib.foldl' (
    acc: entry: if entry ? category then acc // lib.mapAttrs (_: _: entry.category) entry.binds else acc
  ) { } bindEntries;
in
{
  # The project page's keybind reference (`nix build .#site`) is built from
  # this. It reads only title, category, and the bind key names, so
  # evaluating it never forces the bind commands or their store paths.
  my.umbriel.keybindDocs = map (e: {
    inherit (e) title category;
    keys = e.keys or (lib.concatStringsSep " / " (builtins.attrNames e.binds));
  }) (builtins.filter (e: e ? category) bindEntries);

  my.umbriel.extraHeader = "# Umbriel Config GUI keybind groups: ${
    builtins.toJSON {
      groups = groupNames;
      assignments = groupAssignments;
    }
  }";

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
      # writable `~/.config/umbriel/outputs.toml` (owned by the
      # `prponkshe/umbriel-displays` plugin and seeded on first switch by
      # `home.activation.umbrielOutputsSeed`) and `~/.config/umbriel/noctalia.toml`
      # written by Noctalia's builtin `umbriel` template. Keeping
      # `"noctalia.toml"` LAST in `include.optional.files` matches Noctalia's
      # apply.sh `build_optional()` output byte-for-byte so `cmp -s`
      # short-circuits without touching the read-only HM store symlink.
      include = {
        files = [
          "${osConfig.programs.umbriel.package}/share/umbriel/effects/animation/workspace_wipe/effect.toml"
          "${osConfig.programs.umbriel.package}/share/umbriel/effects/animation/reveal/effect.toml"
          "${osConfig.programs.umbriel.package}/share/umbriel/effects/animation/squash/effect.toml"
          "${osConfig.programs.umbriel.package}/share/umbriel/effects/screen/vignette/effect.toml"
          "${osConfig.programs.umbriel.package}/share/umbriel/effects/window/scanlines/effect.toml"
        ];
        optional.files = [
          "outputs.toml"
          "noctalia.toml"
        ];
      };

      # Noctalia runs as a systemd user unit bound to graphical-session.target
      # (which umbriel.service brings up once ready), so `general.autostart` is
      # deliberately omitted — no duplicate bars on rebuild.
      # `show_cheatsheet = false` matches niri's `hotkey-overlay.skip-at-startup`;
      # the cheatsheet is still one key away on Mod+Shift+Slash and the system menu.
      # `xwayland_native_resolution = true` keeps remaining XWayland clients sharp
      # on the 2.8K Framework panel (`scale = 2.0`) instead of 1x upscaling.
      general = {
        show_cheatsheet = false;
        xwayland_native_resolution = true;
      };

      # Lock on lid close on AC (same rationale as niri's switch-events.lid-close:
      # HandleLidSwitchExternalPower = "ignore" so swayidle's before-sleep never
      # fires when plugged in). Absolute store path so the hook does not depend
      # on PATH. Note: unlike niri (edge-triggered), Umbriel also runs the
      # matching lid event once at startup if the lid is already closed.
      events.lid_close = "${config.programs.noctalia.package}/bin/noctalia msg session lock";

      input = {
        # Move the cursor to the center of the focused window on keyboard focus
        # changes, keyboard window moves, and Noctalia v5.7+ window-switcher
        # activation (Noctalia stopped warping the pointer itself in v5.7.0 and
        # defers to Umbriel's `[input.cursor] follows_focus`).
        cursor.follows_focus = true;

        touchpad = {
          tap = true;
          natural_scroll = true;
          disable_while_typing = true;
          # Undocked laptop ergonomics: 3-finger vertical swipes move between
          # workspaces (horizontal disabled to prevent accidental triggers),
          # 4-finger up opens workspace overview, 4-finger down opens live spread.
          gestures = {
            three_finger = {
              up = "workspaces";
              down = "workspaces";
              left = "none";
              right = "none";
            };
            four_finger = {
              up = "overview";
              down = "overview_spread";
              left = "none";
              right = "none";
            };
          };
        };
      };

      # Pressing the current workspace's numeric shortcut (e.g. Super+1 while
      # already on workspace 1) toggles back to the previously active workspace.
      workspaces.back_and_forth = true;

      # Monitor layout lives in `~/.config/umbriel/outputs.toml` (included
      # above via `include.optional.files` and seeded by
      # `home.activation.umbrielOutputsSeed`) so `prponkshe/umbriel-displays`
      # can persist live display changes without `[output.*]` here overriding
      # them silently.

      # Default every output to scrolling ribbons (any workspace can still flip
      # on the fly with Mod+Alt+T, the `manage` submap, or the Noctalia
      # companion widget).
      layout = {
        mode = "scrolling";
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

      # SceneFX visual polish: crisp double borders, 2-pass blur (Umbriel's
      # default; measured in #215 to save ~390 mW at idle vs 3-pass/radius 6),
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
          radius = 5;
          passes = 2;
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
      #   - screen_cast = "vignette": local-only vignette framing the shared
      #     output during portal screen shares (in_capture defaults to false).
      # Border effects (e.g. `border = "pulse"`) are deliberately off: a
      # continuously animating border shader prevents Umbriel from idling and
      # holds the iGPU around ~70% even on a static desktop.
      effects.screen_cast = "vignette";

      animation = {
        dialogs.dim = 0.3;
        dim_unfocused.dim = 0.08;
        scratchpad = {
          blur = true;
          dim = 0.25;
        };
        windows_in.effect = "reveal";
        windows_out.effect = "reveal";
        windows_move.effect = "squash";
        workspaces = {
          style = "reveal";
          effect = "workspace_wipe";
          duration_ms = 260;
          curve = "easeout";
        };
      };

      # Vimium-style home-row jump labels in overview + live spread, with
      # titles, close buttons, and backdrop blur enabled explicitly.
      overview = {
        shortcuts = true;
        shortcut_keys = "asdfghjklqwertyuiop";
        titles = true;
        close_buttons = true;
        background_blur = true;
      };

      # Top-left hot corner opens the workspace overview after a brief dwell.
      hot_corners.top_left = {
        enabled = true;
        delay_ms = 350;
        action = "overview-open";
      };

      # Scratchpads:
      #   - `stash`   (Mod+Grave)        : tuck arbitrary windows away
      #   - `term`    (Mod+Shift+Return) : sticky drop-down Ghostty shell
      #   - `monitor` (Mod+Alt+B)        : sticky btop system monitor
      #   - `spotify` (Mod+Alt+M)        : sticky Spotify overlay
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
          sticky = true;
          # Keep GUI apps and links launched from the drop-down terminal out of
          # the scratchpad so they open on the active workspace underneath.
          capture_launches = false;
        }
        {
          name = "monitor";
          spawn_when_empty = "${lib.getExe config.programs.ghostty.package} --class=dev.sjr.scratchpad-monitor -e ${lib.getExe pkgs.btop}";
          hide_when_empty = true;
          proportional_size = true;
          modal = false;
          sticky = true;
          capture_launches = false;
        }
        {
          name = "spotify";
          spawn_when_empty = "spotify";
          hide_when_empty = true;
          proportional_size = true;
          modal = false;
          sticky = true;
          capture_launches = false;
        }
      ];

      # Window rules combine in order. Includes Umbriel's stock Noctalia/portal
      # floating rules, per-app scrolling ribbon widths, Umbriel-only Ghostty
      # translucency+blur (leaving niri's Ghostty untouched), sticky scratchpad
      # rules, 1Password capture-blocking, and the CRT-scanline screensaver rule.
      # Deliberately no catch-all `{ blur = true; }` rule (#215): only explicitly
      # translucent windows (Ghostty, scratchpads, quick-ask) opt into blur so
      # opaque windows don't pay unnecessary blur passes during animations.
      window_rule = [
        # Wide workspace apps open at 2/3 of the viewport so browsers, editors,
        # and notes are immediately readable without hitting Mod+R first.
        {
          match.app_id = "^([Cc]hromium(-browser)?|firefox|dev\\.zed\\.Zed|(md\\.obsidian\\.)?[Oo]bsidian|[Tt]ypora|herdr-app)$";
          default_scrolling_extent = 0.667;
        }
        # Chat / comms apps default to a compact 1/3 ribbon column.
        {
          match.app_id = "^([Ss]lack|[Ss]ignal(-desktop)?|[Dd]iscord)$";
          default_scrolling_extent = 0.333;
        }
        {
          match.app_id = "^(com\\.mitchellh\\.ghostty|dev\\.sjr\\.scratchpad-(term|monitor))$";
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
          match.app_id = "^dev\\.sjr\\.scratchpad-monitor$";
          default_scratchpad = "monitor";
          default_floating_size = {
            width = 0.82;
            height = 0.78;
          };
        }
        {
          match.app_id = "^[Ss]potify$";
          default_scratchpad = "spotify";
          default_floating_size = {
            width = 0.78;
            height = 0.78;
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
          window_effect = "scanlines";
        }
        {
          match.app_id = "^dev\\.sjr\\.quick-ask$";
          default_floating = true;
          default_focused = true;
          opacity = 0.94;
          blur = true;
          default_floating_size_px = {
            width = 900;
            height = 620;
          };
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
          default_pinned = true;
          default_maximize = false;
          default_position = {
            x = 20;
            y = 20;
            anchor = "bottom_right";
          };
        }
      ];

      # Noctalia shell layer blur (cached wallpaper blur via Umbriel's default
      # `blur_optimized = true`; dropping `blur_optimized = false` avoids the
      # +2–4% GPU / +90 MHz live re-blur cost measured in #215 while keeping the
      # frosted aesthetic), plus hiding notifications from screenshots/shares.
      layer_rule = [
        {
          match.namespace = "^noctalia-(bar-[^\"]+|notification|dock|panel|attached-panel|osd|desktop-widget-[^\"]*)$";
          blur = true;
          blur_ignore_alpha = 0.4;
          blur_popups = true;
        }
        {
          match.namespace = "^noctalia-notification$";
          block_capture = true;
        }
      ];

      # Generated from `bindEntries` above (single source of truth shared with
      # the `soul/umbriel-keybinds` group header). Defining [keybinds] replaces
      # Umbriel's built-in set.
      keybinds = lib.foldl' (acc: entry: acc // entry.binds) { } bindEntries;
    };
  };
  xdg.configFile."umbriel/config.toml".force = true;

}
