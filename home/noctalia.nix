# Noctalia Shell v5, Luciole file manager, swayidle lid-lock hook, GTK theming,
# and Typora theme.
{
  config,
  pkgs,
  ...
}:
{
  # home-manager gained its own modules/programs/noctalia/ upstream, which
  # declares the same `programs.noctalia` options as the module imported from
  # the noctalia flake above. Two declarations of one option is a hard eval
  # error ("option ... is already declared"), so drop home-manager's copy and
  # keep upstream Noctalia's — it tracks the v5 schema this file is written
  # against and runs `noctalia config validate` at build time.
  #
  # Revisit when home-manager's module matures: if it gains equivalent
  # coverage, switching to it would let us drop the import above. Compare with:
  #   nix eval .#nixosConfigurations.sjr-fw13.options.home-manager.users.sroberts.programs.noctalia
  disabledModules = [ "programs/noctalia" ];

  programs.noctalia = {
    enable = true;
    # Run Noctalia as a systemd user unit (PartOf/WantedBy=wayland.systemd.target,
    # Restart=on-failure) instead of letting the compositor spawn it. Two reasons:
    #   1. `nixos-rebuild switch` doesn't kill the running noctalia; without
    #      systemd owning the process, activation leaves the old store-path bar
    #      alive and next startup adds a second one (dup bars — see PR #51).
    #   2. In v5, `noctalia msg …` transparently spawns a full bar when it
    #      can't reach a server (a client/server version mismatch during a
    #      partial rebuild used to give us a stray extra bar). systemd ensures
    #      the running server always matches the current generation.
    # The module wires X-Restart-Triggers to the config.toml source path, so a
    # settings change alone triggers a clean unit restart — no manual bounce.
    systemd.enable = true;

    # Declarative base config → ~/.config/noctalia/config.toml (v5's TOML
    # format; the module runs `noctalia config validate` at build time).
    #
    # v5 splits config into two files and this is why we can own config.toml
    # declaratively where v4 forced a home.activation seed: config.toml is the
    # read-only BASE the shell never writes, and every runtime change from the
    # settings UI (including the chosen wallpaper, which drives the Material You
    # palette) is written to a SEPARATE ~/.local/state/noctalia/settings.toml
    # overrides file that Noctalia merges on top. So a store-path symlink here
    # can't clobber the user's live tweaks — they live in settings.toml, which
    # home-manager doesn't touch.
    settings = {
      # Bar spans the full width of the top edge, as a menu bar rather than
      # Noctalia's default floating dock. Three defaults produce that dock
      # look and all three have to go:
      #   margin_ends = 180  -> 180px of dead space at EACH end, which is
      #                         what makes it a centred capsule
      #   margin_edge = 10   -> floats it 10px below the screen edge
      #   radius      = 12   -> rounded corners, which read as odd once the
      #                         bar is flush and full-width
      # Everything else (thickness, padding, widget contents) stays at the
      # Noctalia default — see `[bar.main]` in the upstream example.toml for
      # the full option list.
      bar.main = {
        margin_ends = 0;
        margin_edge = 0;
        radius = 0;

        # Widget list for the right-hand cluster. This is Noctalia's default
        # `end` minus "volume" and "brightness", which went unused — the
        # media/brightness KEYS in the niri binds below are unaffected, they
        # drive wpctl/brightnessctl directly and never touched these widgets.
        #
        # Declaring `end` means we now own the whole list: a widget Noctalia
        # adds to its default in a later release will NOT appear here until
        # it's added below. Compare against `[bar.main]` in upstream's
        # example.toml after a noctalia bump.
        end = [
          # Screen-recording indicator from the noctalia/screen_recorder
          # plugin (see `plugins` below). hide_inactive keeps it invisible
          # until a recording starts, so it only takes bar space while it has
          # something to say. Clicking it stops the recording.
          "screen_recorder"
          # Dictation state from the community gabedunn/voxtype plugin (see
          # `plugins` below): mic-off glyph when idle, red mic while
          # recording, spinner while transcribing. Left-click toggles a
          # recording, right-click stops one; Right Ctrl still works as before.
          "voxtype"
          # Umbriel layout/submap indicator from the official
          # noctalia/umbriel-companion plugin: displays the focused workspace
          # layout (scroll to cycle scrolling/dwindle/master/stacking, click
          # for the companion panel). Automatically hides itself on niri so
          # it takes zero bar space outside Umbriel.
          "umbriel_companion"
          "media"
          "tray"
          "notifications"
          "clipboard"
          "network"
          "bluetooth"
          "battery"
          "control-center"
          "session"
        ];
      };

      # Bar-widget instance for the recorder indicator listed in `end` above.
      # Plugin widgets are referenced by "<author>/<plugin>:<entry>".
      widget.screen_recorder.type = "noctalia/screen_recorder:recorder";
      widget.voxtype.type = "gabedunn/voxtype:status";
      widget.umbriel_companion = {
        type = "noctalia/umbriel-companion:bar";
        display_mode = "layout";
        show_layout_name = false;
        scroll_cycles_layout = true;
      };

      # Battery: glyph only, no percentage label. display_mode stays at the
      # default "glyph" (vs "graphic", the filled battery shape); show_label
      # is what controls the text beside it, so this is the one knob.
      widget.battery.show_label = false;

      # Network: glyph only, no SSID / interface name beside it.
      # show_vpn_label is already false by default, so the VPN name stays
      # hidden too; vpn_status keeps its "replace" default, meaning the glyph
      # swaps to a shield on VPN rather than the indicator disappearing.
      widget.network.show_label = false;

      # Media widget: show nothing at all when nothing is playing, rather
      # than Noctalia's default "Nothing Playing" placeholder.
      #
      # Both flags are needed — they cover different states:
      #   hide_when_no_media  no MPRIS player running at all
      #   hide_when_idle      a player IS running but is paused/stopped
      # Setting only the first still leaves a widget sitting there whenever
      # Spotify et al are open but paused, which is the common case.
      widget.media = {
        hide_when_no_media = true;
        hide_when_idle = true;
      };

      # Weather + where-am-I. v5 moved the unit under [weather]; [location]
      # geocodes `address`.
      location.address = "Greenville, SC";
      weather = {
        enabled = true;
        # "imperial", NOT "fahrenheit". Upstream's example.toml documents this
        # key as `celsius | fahrenheit`, but that comment is stale — the code
        # (checked through v5.5.0) only ever compares against "imperial":
        #
        #   bool WeatherService::useImperial() const
        #     { return m_activeConfig.unit == "imperial"; }
        #
        # with a "metric" default, and the settings UI offers exactly
        # metric/imperial. So "fahrenheit" is not rejected, it just never
        # matches, and the display silently falls back to metric. That is why
        # this read °C for months despite looking correct in config.toml.
        #
        # It is a whole unit system, not just temperature: imperial also
        # switches wind to mph and elevation to feet.
        unit = "imperial";
      };

      # Theme derives from the wallpaper (Material You), same as v4's matugen
      # behavior — this is what feeds the gtk3/gtk4 templates below and, in
      # turn, our @import'd gtk.css and downstream per-app templates.
      #
      # `wallpaper_scheme` is intentionally unset — the palette follows the
      # wallpaper's hues via the Noctalia default (m3-tonal-spot). Override
      # here to pin a neutral look if desired; valid values are m3-tonal-spot,
      # m3-content, m3-fruit-salad, m3-rainbow, m3-monochrome, vibrant,
      # faithful, dysfunctional, muted (only applies while source = "wallpaper").
      theme = {
        mode = "dark";
        source = "wallpaper";
        # v5 replaces v4's single `gtk` template with two builtin templates
        # writing ~/.config/gtk-{3,4}.0/noctalia.css (the paths our managed
        # gtk.css @imports). Opt into them explicitly. Discover ids with
        # `noctalia theme --list-templates` (builtin) or api.noctalia.dev
        # /templates (community).
        templates = {
          enable_builtin_templates = true;
          builtin_ids = [
            "gtk3"
            "gtk4"
            # NOTE: each of these writes a `noctalia` theme file AND appends an
            # include/palette line to the app's MAIN config.
            #   btop     — plain/writable config, applies cleanly.
            #   ghostty  — migrated: `theme = noctalia` set declaratively above
            #              so apply.sh no-ops on the config; only the theme file
            #              is written. (issue #62)
            #   starship — NOT here any more: v5 moved it to the community
            #              catalog (see community_ids below). Listed here it is
            #              silently skipped and the palette is never injected.
            #   niri     — migrated: the `include "noctalia.kdl"` line is added
            #              declaratively via wayland.windowManager.niri
            #              .extraConfig (see the niri block below), so
            #              apply.sh's has-include grep short-circuits and only
            #              noctalia.kdl gets written (as a regular file, not
            #              through HM). (issue #62)
            #   umbriel  — same read-only HM symlink pattern: `include.optional
            #              .files = [ "noctalia.toml" ]` is declared in
            #              programs.umbriel.settings below, so apply.sh's
            #              rewritten buffer matches config.toml byte-for-byte
            #              and `cmp -s` short-circuits without touching the
            #              symlink; only ~/.config/umbriel/noctalia.toml is
            #              written.
            #   luciole  — writes ~/.config/luciole/colors.toml directly with no
            #              post_hook, so it never touches config.toml.
            "btop"
            "ghostty"
            "luciole"
            "niri"
            "umbriel"
          ];
          # Community templates are fetched from api.noctalia.dev/templates at
          # runtime and cached under
          # ~/.local/state/noctalia/community-templates (a network fetch, not a
          # Nix-pinned input — offline first-boot won't have them until the
          # shell can reach the API).
          #
          # IMPORTANT: these two id lists are only the BASE. The moment you
          # touch the template checkboxes in Noctalia's settings UI, it writes
          # its own `[theme.templates]` block into
          # ~/.local/state/noctalia/settings.toml, and that block wins over
          # everything here — permanently, for both builtin_ids and
          # community_ids. Adding an id below then does nothing at runtime: the
          # template is never fetched and never applied, with no error anywhere.
          # (That is exactly how `bat` sat unthemed while being listed here.)
          # To actually enable one, tick it in the UI, or stop the shell and
          # remove the stale block from settings.toml. Check what is really in
          # effect with:
          #   grep -A3 'theme.templates' ~/.local/state/noctalia/settings.toml
          enable_community_templates = true;
          community_ids = [
            "bat"
            "neovim"
            "obsidian"
            "zed"
            "zellij"
            "discord"
            "steam"
            # Community (not builtin) since v5. Its apply.sh injects
            # [palettes.noctalia] into the writable ~/.config/starship.toml
            # seeded by starshipConfigSeed (see programs.starship). (issue #62)
            "starship"
          ];
        };
      };

      wallpaper = {
        enabled = true;
        directory = "~/Pictures/Wallpapers";
        # Initial wallpaper on a fresh $HOME (the asset seeded by
        # home.activation.wallpapers). The Material You palette is derived
        # from this image (theme.source = "wallpaper" above), so changing it
        # re-colours the whole desktop, not just the background.
        #
        # Once the user picks another in the UI, that choice lands in
        # ~/.local/state/noctalia/settings.toml and wins over this — so
        # editing this line does NOT change a machine that's already been
        # set up. Use `noctalia msg wallpaper-set <path>` for that.
        default.path = "~/Pictures/Wallpapers/wp12390197-dark-blue-aesthetic-laptop-wallpapers.jpg";
      };

      # Screenshot annotation (Super+Alt+S). This is Noctalia's own region
      # capture and annotation editor, not satty. v5 ships the editor natively
      # (arrows, boxes, text, numbering, blur, crop), themed with the shell
      # palette. That leaves no grim | slurp | satty pipeline to keep working.
      #
      # annotate = true sends every capture Noctalia takes through the editor.
      # Only the Super+Alt+S bind goes through Noctalia, because the plain
      # Print / Ctrl+Print / Alt+Print binds are niri's native screenshot
      # actions and never reach this setting. In the editor, Enter / Done
      # applies the output policy: save_to_file and copy_to_clipboard, which
      # both default to true, so the annotated PNG lands on disk AND on the
      # clipboard. The directory is pinned to niri's own screenshot folder
      # so both kinds of capture end up in one place. Noctalia's default
      # would be ~/Pictures.
      shell.screenshot = {
        annotate = true;
        directory = "~/Pictures/Screenshots";
      };

      # Screen recording (Super+Alt+R / Super+Alt+Shift+R) through Noctalia's
      # OFFICIAL screen_recorder plugin rather than a hand-rolled
      # gpu-screen-recorder / wf-recorder toggle script. The plugin runs a
      # headless service for the whole session that owns the recorder
      # process. It provides start/stop toggling, a "Recording saved"
      # notification carrying the file path, the bar indicator above, and a
      # control-center tile. The binds below drive it through
      # `noctalia msg plugin noctalia/screen_recorder:service all toggle <source>`.
      # The recorder itself, plus the setcap KMS helper it needs, comes from
      # programs.gpu-screen-recorder in profiles/desktop.nix. slurp (region
      # picker) is in home.packages.
      #
      # NOT Nix-pinned: plugin code comes from the built-in `official` git
      # source (github.com/noctalia-dev/official-plugins). Noctalia clones it
      # into ~/.local/state/noctalia/plugins on first enable and keeps it
      # updated (plugins.auto_update, default "all"). That is the same model
      # as the community theme templates above. Plugins whose newer version
      # needs a plugin API this Noctalia lacks are held back automatically,
      # so a noctalia bump and a plugin update can't drift into
      # incompatibility.
      #
      # Same base-vs-override rule as theme.templates. Toggling the plugin
      # off in Settings -> Plugins writes `[plugins].enabled` to
      # ~/.local/state/noctalia/settings.toml, and that wins over this list.
      #
      # gabedunn/voxtype comes from the built-in `community` source
      # (github.com/noctalia-dev/community-plugins), same unpinned model. It
      # reads voxtype's state file (`state_file = "auto"` in services.voxtype)
      # and runs `voxtype` / `voxtype-audio-bridge`, which are on the shell
      # unit's PATH via /etc/profiles/per-user.
      plugins.enabled = [
        "noctalia/screen_recorder"
        "noctalia/umbriel-companion"
        "gabedunn/voxtype"
      ];

      # Plugin-level settings for the recorder. Key names come from the
      # plugin's plugin.toml manifest, not the docs. Unset keys keep the
      # plugin defaults: h264, GPU encoder, 60 fps VFR, QP 25, cursor shown.
      plugin_settings."noctalia/screen_recorder" = {
        # Default source when recording is started from the bar widget or
        # control-center tile. The binds pass their source explicitly.
        # `focused` = the output under focus, captured over KMS. The plugin's
        # own default is `portal`, which pops the xdg-desktop-portal picker on
        # every start.
        video_source = "focused";
        # Spelled out although it is the plugin default.
        directory = "~/Videos/Recordings";
        # Desktop audio (the default PipeWire sink's monitor), no mic.
        audio_source = "default_output";
        # Indicator only while recording. See the bar `end` list.
        hide_inactive = true;
      };

      # Live dictation overlay: a Noctalia-themed panel with audio levels
      # while recording and an animation while transcribing, closed when done.
      # It replaces voxtype's own OSD, which is switched off in
      # services.voxtype (that one kept failing to start its frontend).
      plugin_settings."gabedunn/voxtype".osd_enabled = true;

      # v5 folds the polkit agent into native config; this replaces v4's
      # plugins.json `polkit-agent`. niri-nix ships no agent of its own, so
      # this is the only one on the PolicyKit1 bus.
      shell.polkit_agent = true;

      # Idle escalation, native to Noctalia's idle manager. Named behaviors
      # under [idle.behavior.*]: a 10-min lock, then suspend-then-hibernate at
      # 15 min. The lock uses the NATIVE `action = "lock"`. Do not write
      # `command = "noctalia:session lock"`: that is v4 syntax, and v5 has no
      # `noctalia:` prefix. resolveIdleBehaviorActions
      # (src/config/config_types.cpp) runs any `command` through the shell,
      # where `noctalia:session` is not found. The idle manager still logs
      # "triggered" and the pre-action fade still dims the screen, but nothing
      # locks. The sleep step's script runs as a user command. See services.swayidle
      # below for the one job (lock-on-lid-close) this can't cover.
      #
      # The sleep step goes through suspendUnlessOnAc (see the let block) so
      # it is a no-op while plugged in. The LOCK and SCREEN-OFF steps are
      # intentionally NOT gated — plugged in or not, an idle session still
      # locks and its panels still go dark. That is the AC policy: stay awake
      # for long-running jobs, but never sit unlocked or lit.
      #
      # screen_off is Noctalia's NATIVE action (not a hand-rolled command):
      # on niri it sends PowerOffMonitors over IPC
      # (src/compositors/niri/niri_output_backend.cpp) and its resume action
      # is PowerOnMonitors, which the idle manager runs on input AND when it
      # re-arms an idled behavior at unlock (idle_manager.cpp, "otherwise
      # screen_off's display-off is never undone"). A `command` calling
      # `niri msg action power-off-monitors` would have no such undo path.
      #
      # 660 s is upstream's own default for this behavior, a minute after the
      # lock (defaultIdleBehaviors in src/config/config_types.cpp).
      #
      # locked_timeout = 60: while the session is ALREADY locked, the panels
      # go dark after 60 s of idle instead of 11 min. On lock the idle manager
      # re-arms waiting behaviors with their locked timeout, so this covers
      # both a manual Super+Alt+L and the lid-close lock below. Key names are
      # from the schema (src/config/schema/config_schema.cpp), not
      # example.toml, which has gone stale before.
      # Re-time the idle behaviors for the current power source: at login
      # and on every plug/unplug (idleTimeouts in the let block).
      hooks = {
        started = "${config.my.scripts.idleTimeouts}/bin/idle-timeouts";
        battery_charging = "${config.my.scripts.idleTimeouts}/bin/idle-timeouts";
        battery_discharging = "${config.my.scripts.idleTimeouts}/bin/idle-timeouts";
        battery_plugged = "${config.my.scripts.idleTimeouts}/bin/idle-timeouts";
      };

      # Timeouts below are the BATTERY values. On AC, idleTimeouts overrides
      # screensaver / lock / screen-off to 15 / 20 / 21 min.
      idle.behavior = {
        lock = {
          timeout = 600;
          action = "lock";
          enabled = true;
        };
        screen-off = {
          timeout = 660;
          locked_timeout = 60;
          action = "screen_off";
          enabled = true;
        };
        # Screensaver (see the let block). No locked_timeout: the launcher
        # itself refuses to start under the lock. resume_command closes it on
        # the first input after idle — mouse included — which tte's
        # key-only exit can't see.
        screensaver = {
          timeout = 300;
          command = "${config.my.scripts.screensaver}/bin/screensaver";
          resume_command = "${config.my.scripts.screensaver}/bin/screensaver --stop";
          enabled = true;
        };
        hibernate = {
          timeout = 900;
          command = "${config.my.scripts.suspendUnlessOnAc}/bin/suspend-unless-on-ac";
          enabled = true;
        };
      };
    };
  };

  # Luciole — Noctalia's native Wayland file manager (replaces Nautilus).
  # Uses built-in defaults (GUI tweaks save to ~/.config/luciole/settings.toml
  # and never collide with declarative config.toml; terminal falls back to
  # $TERMINAL = "ghostty"; palette comes from Noctalia's `luciole` template at
  # ~/.config/luciole/colors.toml).
  programs.luciole.enable = true;

  # The idle escalation is driven entirely by Noctalia's own idle manager,
  # configured declaratively via programs.noctalia.settings.idle.behavior above:
  #
  #   (Times below are on battery. On AC, idleTimeouts in the let block moves
  #   screensaver / lock / screen-off to 15 / 20 / 21 min and sleep never runs.)
  #
  #   - SCREENSAVER (5 min): [idle.behavior.screensaver] timeout=300, the
  #     `screensaver` script (let block); resume_command closes it on input.
  #   - LOCK (10 min): [idle.behavior.lock] timeout=600, native action="lock".
  #     Locks via WlSessionLock — the ONLY path that works, since Noctalia
  #     ignores logind's Lock signal, so `loginctl lock-session` is a no-op.
  #   - SCREEN OFF (11 min, or 60 s once locked): [idle.behavior.screen-off],
  #     Noctalia's native screen_off action. Not power-gated, so a plugged-in
  #     machine still goes dark; panels come back on input.
  #   - SUSPEND-THEN-HIBERNATE (15 min): [idle.behavior.hibernate] timeout=900
  #     running `suspend-unless-on-ac` as a user command. On battery that is
  #     `systemctl suspend-then-hibernate`: suspends to RAM, then hibernates
  #     after HibernateDelaySec (3h, profiles/desktop.nix) — hibernate at 3h 15m
  #     total. On AC it exits 0 without sleeping, so a plugged-in machine
  #     stays up indefinitely. The lock step above still runs either way.
  #     A `keepawake` sleep inhibitor (let block; Mod+Alt+I) makes logind
  #     refuse this step on battery too, without touching lock/screen-off.
  #
  # swayidle is kept for the ONE thing a Noctalia idle command can't do: lock
  # before a sleep Noctalia didn't initiate — namely a lid close on battery
  # (logind's HandleLidSwitch). A lid close on AC causes no sleep at all, so
  # that case is covered by niri's switch-events.lid-close bind instead. Its before-sleep hook holds a logind sleep inhibitor and
  # raises Noctalia's lock via IPC ahead of ANY suspend/hibernate, so the
  # screen is never left unlocked on resume. No timeouts here — they live in
  # Noctalia.
  #
  # The before-sleep command resolves noctalia by absolute store path:
  # swayidle.service runs under user@.service's app.slice with a minimal PATH
  # that does NOT inherit the niri/login-shell PATH where `programs.noctalia`
  # puts the binary. Bare `noctalia` would fail with `command not
  # found`, which is exactly what lid close did before this fix.
  services.swayidle = {
    enable = true;
    events = {
      before-sleep = "${config.programs.noctalia.package}/bin/noctalia msg session lock";
    };
  };

  # GTK theming. adw-gtk3-dark is a libadwaita-style GTK3 port — it's
  # exactly what Noctalia's gtk/apply.sh expects to switch to (the script
  # hardcodes "adw-gtk3" / "adw-gtk3-dark" as the target via gsettings).
  # Noctalia's gtk3/gtk4 templates write ~/.config/gtk-{3,4}.0/noctalia.css on
  # each wallpaper change; the @import in our managed gtk.css pulls those
  # @define-color overrides into every GTK app without us touching gtk.css
  # ourselves. enableUserTheming stays off — we use only the built-in gtk3/gtk4
  # templates, enabled via programs.noctalia.settings.theme.templates.
  gtk = {
    enable = true;
    theme = {
      name = "adw-gtk3-dark";
      package = pkgs.adw-gtk3;
    };
    iconTheme = {
      name = "Adwaita";
      package = pkgs.adwaita-icon-theme;
    };
    cursorTheme = {
      name = "Adwaita";
      package = pkgs.adwaita-icon-theme;
      size = 24;
    };
    gtk3 = {
      extraConfig.gtk-application-prefer-dark-theme = 1;
      extraCss = ''
        @import url("noctalia.css");
      '';
    };
    gtk4 = {
      extraConfig.gtk-application-prefer-dark-theme = 1;
      extraCss = ''
        @import url("noctalia.css");
      '';
    };
  };

  # Typora theme. Lives at ~/.config/Typora/themes/noctalia.css; Typora reads
  # themes but never writes them, so a store-path symlink is fine here (unlike
  # the bat/starship configs above). Pick it via Themes → Noctalia after a
  # rebuild — Typora persists the selection in its profile.data.
  #
  # UNLIKE every other themed surface in this file, this one is a STATIC
  # SNAPSHOT and will drift. Noctalia has no `typora` template (the catalog at
  # api.noctalia.dev/templates has no entry for it), so nothing regenerates
  # these values when the wallpaper — and therefore the Material palette —
  # changes. The colours below were taken from the m3-tonal-spot palette
  # derived from the dark-blue wallpaper set as the default above.
  #
  # To re-snapshot after a wallpaper change, read the live values and remap:
  #   grep '^@define-color' ~/.config/gtk-3.0/noctalia.css
  #   cat ~/.cache/noctalia/starship-palette.toml   # named/Catppuccin slots
  # then substitute by ROLE, not by eye — the ladder below is what keeps the
  # chrome readable:
  #   base    #101418  page background        (starship `base`)
  #   surface #1c2024  sidebar, header, footer, code inline
  #   hover   #252a30  item hover
  #   select  #323539  active file, text selection
  #   outline #42474e  borders, rules         (starship `surface2`)
  #   muted   #8c9198  meta text, md syntax chars (starship `subtext0`)
  #   dim     #c2c7cf  heading chars
  #   accent  #9acbfa  primary/links/active border
  #   text    #e0e2e8  body copy              (starship `text`)
  #   sunken  #0a0e12  code block background (one step under base)
  xdg.configFile."Typora/themes/noctalia.css".text = ''
    @charset "UTF-8";

    /* Static snapshot of the Noctalia m3-tonal-spot palette — see the Nix
       comment above this block for the role ladder and how to refresh it. */

    :root {
      --bg-color:                 #101418;
      --side-bar-bg-color:        #1c2024;
      --control-text-color:       #9acbfa;
      --text-color:               #e0e2e8;
      --meta-content-color:       #8c9198;
      --primary-color:            #9acbfa;
      --active-file-bg-color:     #323539;
      --active-file-text-color:   #e0e2e8;
      --active-file-border-color: #9acbfa;
      --item-hover-bg-color:      #252a30;
      --item-hover-text-color:    #e0e2e8;
      --rawblock-edit-panel-bd:   #42474e;
      --window-border:            #42474e;
      --select-text-bg-color:     #42474e;
      --select-text-font-color:   #ffffff;
      --md-char-color:            #8c9198;
      --heading-char-color:       #c2c7cf;
      --code-block-bg-color:      #0a0e12;
    }

    html, body, content, #write {
      background: #101418;
      color:      #e0e2e8;
    }

    /* Chrome: title bar, tabs, status bar, footer */
    header, footer, .typora-quick-open, .megamenu-menu, #top-titlebar,
    .ty-window-control, .typora-sourceview-buttons, #footer-word-count,
    #footer-word-count-info, .footer-item, .footer-item-right {
      background: #1c2024;
      color:      #9acbfa;
      border-color: #42474e;
    }

    /* Tab bar */
    .tab-bar, #file-tabs, .file-tab, .file-tab-name {
      background: #1c2024;
      color:      #9acbfa;
      border-color: #42474e;
    }
    .file-tab.active {
      background: #101418;
      color:      #e0e2e8;
    }

    /* Sidebar */
    #typora-sidebar, .sidebar-content, .sidebar-tabs, .outline-content,
    .file-tree, .file-list-item, .file-node-content, .info-panel-tab,
    .sidebar-footer {
      background: #1c2024;
      color:      #9acbfa;
      border-color: #42474e;
    }
    .file-node-content:hover, .file-list-item:hover, .outline-item:hover {
      background: #252a30;
      color:      #e0e2e8;
    }
    .file-node-content.active, .file-list-item.active, .outline-active {
      background: #323539;
      color:      #e0e2e8;
    }

    /* Menus (hamburger megamenu + right-click context) */
    .megamenu-content, .megamenu-menu-panel, .megamenu-menu-list,
    .megamenu-menu-header, #context-menu, .context-menu, .dropdown-menu,
    .modal-content {
      background: #1c2024;
      color:      #e0e2e8;
      border-color: #42474e;
    }
    .megamenu-menu-list li:hover, .context-menu li:hover,
    .dropdown-menu li:hover, .dropdown-menu a:hover {
      background: #323539;
      color:      #ffffff;
    }
    .megamenu-menu-header-title { color: #e0e2e8; }

    /* Search / find-replace bar */
    .searchpanel, #typora-search-panel, .search-input, .ty-search-result,
    .ty-find-target, .typora-search-input {
      background: #1c2024;
      color:      #e0e2e8;
      border-color: #42474e;
    }

    /* Source mode */
    #typora-source, .CodeMirror, .CodeMirror-gutters {
      background: #0a0e12;
      color:      #e0e2e8;
      border-color: #42474e;
    }
    .CodeMirror-cursor { border-left-color: #e0e2e8; }

    /* Headings + inline code */
    h1, h2, h3, h4, h5, h6 { color: #ffffff; }
    code, tt {
      background: #0a0e12;
      color:      #e0e2e8;
    }
    pre.md-fences, .md-fences {
      background:   #0a0e12;
      color:        #e0e2e8;
      border-color: #42474e;
    }

    /* Links + blockquotes */
    a { color: #e0e2e8; }
    a:hover { color: #ffffff; }
    blockquote {
      border-left-color: #42474e;
      color: #9acbfa;
    }

    /* Tables + hr */
    table, thead, tbody, tr, th, td {
      background: #101418;
      color:      #e0e2e8;
      border-color: #42474e;
    }
    hr { border-color: #42474e; }
  '';

  # Neovim / LazyVim — theming owned by Noctalia's community `neovim`
  # template (enabled in community_ids above). Its apply.sh writes:
  #   ~/.config/nvim/lua/matugen.lua           — matugen-templated palette
  #                                              (base16 slots derived from
  #                                              Noctalia's Material scheme).
  #   ~/.config/nvim/lua/plugins/base16.lua    — LazyVim spec that installs
  #                                              RRethy/base16-nvim and calls
  #                                              `require('matugen').setup()`.
  # Wallpaper changes send SIGUSR1 to running nvim so the palette live-reloads
  # without restarting. Both files land inside the LazyVim starter clone
  # (home.activation.lazyvimStarter), which is user-writable — home-manager
  # can't (and shouldn't) manage them. If they're missing after a fresh
  # install, ensure Noctalia has reached api.noctalia.dev at least once and
  # nudge the wallpaper to trigger a template re-apply.
  #
  # We used to ship a hardcoded `noctalia-mono` colorscheme + LazyVim
  # colorscheme spec here. That fought the community template (both installed
  # colorschemes; base16 won at runtime, producing a salmon look while our
  # hardcoded file was invisible), so both blocks were removed.

}
