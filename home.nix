# User-level configuration: packages, shell, dotfiles, Noctalia.
{
  inputs,
  pkgs,
  lib,
  config,
  osConfig,
  ...
}:

let
  # JFryy/qq — jq-like CLI with interchangeable format transcodings. Not in
  # nixpkgs; packaged inline so it survives reinstalls instead of needing a
  # post-boot `go install`.
  qq = pkgs.buildGoModule rec {
    pname = "qq";
    version = "0.3.4";
    src = pkgs.fetchFromGitHub {
      owner = "JFryy";
      repo = "qq";
      rev = "v${version}";
      hash = "sha256-GLZKDKJEtZIsOMj9V7q2Po7DDelhl1tg1DOyihOw2bk=";
    };
    vendorHash = "sha256-x4tEGE/ewE4SjUm9m+NTbKZVLNJsvbNg03Wdw7s4qhI=";
  };

  # sroberts/tally — host daemon that mirrors the Herdr app's agent states
  # (herdr-core, across its connected machines) to the browser pad, the
  # vibepad iPhone app and the vibe-macropad, and drives the app's window
  # from them. Pinned to a commit; bump `rev`, `hash` and `vendorHash` by
  # hand. go.mod asks for Go 1.27, newer than the default `buildGoModule`
  # toolchain. The CLI lives at the repo root, so the main package is ".".
  # tally's go.mod sets a security floor (Go 1.27.4) newer than nixpkgs'
  # go_1_27, so it builds with that release from go.dev's source tarball
  # (hash from go.dev/dl). Drop the override once nixpkgs catches up.
  tally =
    (pkgs.buildGo127Module.override {
      go = pkgs.go_1_27.overrideAttrs (_: rec {
        version = "1.27.4";
        src = pkgs.fetchurl {
          url = "https://go.dev/dl/go${version}.src.tar.gz";
          hash = "sha256-c8+4VxrsDAEXdofbhxY9Rqog6XeWcncokaoXZU2aYJk=";
        };
      });
    })
      {
        pname = "tally";
        version = "0-unstable-2026-11-19";
        src = pkgs.fetchFromGitHub {
          owner = "sroberts";
          repo = "tally";
          rev = "958700c11c3e0d1a265e0dc1e0a4236bc3a2d180";
          hash = "sha256-6JR5T3TRZfUBqnHllTmC9aY2m0jIx25N2RY1/h1XWlU=";
        };
        vendorHash = "sha256-RPt6QwkBpr1bntOUQ7/9m/q1JI60DDhBTIc/VBK//N4=";
        subPackages = [ "." ];
      };

  # ── herdr.dev desktop app ───────────────────────────────────────
  # The GUI sibling of the `herdr` TUI already installed below (inputs.herdr,
  # herdrdev/herdr — the site calls it "the original terminal version"; the
  # old ogulcancelik/herdr URL now redirects to the herdrdev org). Two
  # separate programs, deliberately both installed:
  #
  #   herdr        the TUI runtime           herdrdev/herdr      v0.9.5
  #   herdr-app    the desktop frontend      herdrdev/herdr-app  v0.1.12
  #   herdr-core   the agent/terminal server herdrdev/herdr-core v0.1.17
  #
  # herdr-app is a thin frame: herdr-core is a background server holding the
  # terminals and agents, so they keep running when the window closes. The
  # app finds the core by running `command -v herdr-core` (it already searches
  # Nix paths — see client.rs), which is why both are simply on PATH here
  # rather than wired together with a systemd unit.
  #
  # PREBUILT, NOT BUILT FROM SOURCE. Building would need Rust 1.95.0 and Zig
  # 0.16.0 pinned, ten vendored submodules (GPUI, ghostty-sys, taffy,
  # quickjs-jit-runtime, …) and a working Vulkan driver at test time; there is
  # no flake.nix upstream and nothing in nixpkgs. The release tarballs are
  # pinned by sha256 from https://releases.herdr.dev/{app,core}/latest.json,
  # which is the same manifest the official installer verifies against.
  #
  # Upstream's installer is imperative and SELF-UPDATING (~/.local/share, then
  # hourly checks). Both halves of that are switched off here, each by a
  # mechanism upstream built on purpose, not by patching:
  #
  #   - App updates: `checks_app()` (src/update.rs) only runs when `root()` is
  #     Some, and on Linux `find_root()` returns Some only if herdr-app.svg
  #     sits NEXT TO the binary — that is how upstream tells a release folder
  #     from cargo's target/. Installing the icon under share/icons instead of
  #     beside bin/herdr-app therefore makes the updater inert. Do not move
  #     the icon into $out/bin, and do not set HERDR_RELEASES_URL: either one
  #     switches hourly self-update back on, and it would then try to unpack
  #     a tarball into the read-only store.
  #
  #   - Core updates: `manager_of()` (herdr-core src/client.rs) reports the
  #     owning package manager from the canonicalized exe path, and
  #     `/nix/store/` is a case it handles by name — there is an upstream unit
  #     test asserting /nix/store/... yields "nix". So the core reports
  #     installed_by = "nix", the app's `check_core()` returns early, and
  #     `hc update` refuses with "update it in your Nix configuration".
  #
  # So both are pinned here and bumping is a deliberate edit: change the
  # version AND the matching hash below. Upstream ships often (multiple
  # releases a week), so expect this to lag; `latest.json` is the check.
  # Keep app and core compatible — the app manifest carries a `core_min`
  # (0.1.11 for app 0.1.12), and core is forward-compatible within a
  # "generation" (currently 1).
  herdrTarget =
    {
      x86_64-linux = "linux-x86_64";
      aarch64-linux = "linux-aarch64";
    }
    .${pkgs.stdenv.hostPlatform.system}
      or (throw "herdr: no upstream build for ${pkgs.stdenv.hostPlatform.system}");

  # Static-pie, so nothing to patch and no library closure at all.
  herdr-core = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "herdr-core";
    version = "0.1.17";

    src = pkgs.fetchurl {
      url = "https://releases.herdr.dev/core/${finalAttrs.version}/herdr-core-${herdrTarget}.tar.gz";
      hash =
        {
          x86_64-linux = "sha256-guxEBD9olL/bcWuXm4fNpD/X+kawEE57e9k+ZNGpuHc=";
          aarch64-linux = "sha256-OjekVOxjSUz0MG2yZIH+nblmc9iIcjcB0k+KmSroq4w=";
        }
        .${pkgs.stdenv.hostPlatform.system};
    };

    # The tarball is flat (binary + licences at the top level), so the usual
    # single-directory sourceRoot guess does not apply.
    sourceRoot = ".";

    installPhase = ''
      runHook preInstall
      install -Dm755 herdr-core "$out/bin/herdr-core"
      # `hc` is the short name upstream's installer also creates, and the one
      # its docs and error messages use.
      ln -s herdr-core "$out/bin/hc"
      install -Dm644 LICENSE "$out/share/doc/${finalAttrs.pname}/LICENSE"
      install -Dm644 THIRD-PARTY-NOTICES "$out/share/doc/${finalAttrs.pname}/THIRD-PARTY-NOTICES"
      runHook postInstall
    '';

    meta = {
      description = "Background server that runs terminals and coding agents for herdr";
      homepage = "https://herdr.dev/";
      license = lib.licenses.asl20;
      platforms = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      mainProgram = "herdr-core";
    };
  });

  herdr-app = pkgs.stdenv.mkDerivation (finalAttrs: {
    pname = "herdr-app";
    version = "0.1.12";

    src = pkgs.fetchurl {
      url = "https://releases.herdr.dev/app/${finalAttrs.version}/herdr-app-${herdrTarget}.tar.gz";
      hash =
        {
          x86_64-linux = "sha256-omXmySXEh0WEBnQf+gnS+g09S9QBo07YwBwzYQjlfB8=";
          aarch64-linux = "sha256-dJ8x0w4/TX4k4nSPdNnLSpvdpMloAnq6/7b7I5/+tpQ=";
        }
        .${pkgs.stdenv.hostPlatform.system};
    };

    nativeBuildInputs = with pkgs; [
      autoPatchelfHook
      makeWrapper
      copyDesktopItems
    ];

    # DT_NEEDED only. Verified with `patchelf --print-needed`: libxcb.so.1,
    # libxkbcommon.so.0, libxkbcommon-x11.so.0, libgcc_s.so.1, libm, libc.
    buildInputs = with pkgs; [
      libxcb
      libxkbcommon
      stdenv.cc.cc.lib
    ];

    installPhase = ''
      runHook preInstall
      install -Dm755 herdr-app "$out/bin/herdr-app"
      # share/icons, NOT next to the binary — see the self-update note above.
      install -Dm644 herdr-app.svg \
        "$out/share/icons/hicolor/scalable/apps/herdr-app.svg"
      install -Dm644 LICENSE "$out/share/doc/${finalAttrs.pname}/LICENSE"
      install -Dm644 THIRD-PARTY-NOTICES "$out/share/doc/${finalAttrs.pname}/THIRD-PARTY-NOTICES"
      runHook postInstall
    '';

    # GPUI dlopens its graphics and input stack rather than linking it, so
    # autoPatchelfHook cannot see any of this and the RPATH alone is not
    # enough. The full set, from the .so names in the binary: libEGL,
    # libvulkan, libwayland-client, libwayland-egl, libxcb, libxkbcommon,
    # libxkbcommon-x11. fontconfig/freetype are statically linked, so they
    # are deliberately absent. The Vulkan ICD itself comes from the system
    # driver via vulkan-loader's /run/opengl-driver lookup.
    #
    # PATH carries herdr-core because a desktop-launched app gets a minimal
    # PATH, and without it the app shows "Herdr needs herdr-core".
    postFixup = ''
      wrapProgram "$out/bin/herdr-app" \
        --prefix LD_LIBRARY_PATH : "${
          lib.makeLibraryPath (
            with pkgs;
            [
              vulkan-loader
              libGL
              wayland
              libxkbcommon
              libxcb
            ]
          )
        }" \
        --suffix PATH : "${lib.makeBinPath [ herdr-core ]}"
    '';

    desktopItems = [
      (pkgs.makeDesktopItem {
        name = "herdr-app";
        exec = "herdr-app";
        icon = "herdr-app";
        desktopName = "Herdr";
        comment = "Run and watch coding agents";
        categories = [
          "Development"
          "Utility"
        ];
        startupWMClass = "herdr-app";
      })
    ];

    meta = {
      description = "Native desktop app for running coding agents";
      homepage = "https://herdr.dev/";
      license = lib.licenses.asl20;
      platforms = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      mainProgram = "herdr-app";
    };
  });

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
  # Detect the active Wayland compositor: prints "umbriel", "niri", or "unknown".
  # Both compositors run side-by-side (picked in noctalia-greeter), so every
  # helper script below dispatches through this instead of hardcoding niri.
  # XDG_CURRENT_DESKTOP wins because both overwrite it on startup (umbriel sets
  # lowercase "umbriel" in src/server/server.cpp; match case-insensitively to
  # cover capitalized DesktopNames too). Socket existence (-S) is the fallback
  # when XDG_CURRENT_DESKTOP is absent, and checking -S avoids tripping on a
  # stale socket env var left over from a previous session without rebooting.
  compositorDetectFn = ''
    active_compositor() {
      case ":''${XDG_CURRENT_DESKTOP:-}:" in
        *:umbriel:* | *:Umbriel:*) echo umbriel; return ;;
        *:niri:* | *:Niri:*) echo niri; return ;;
      esac
      if [ -S "''${UMBRIEL_SOCKET:-}" ]; then
        echo umbriel
      elif [ -S "''${NIRI_SOCKET:-}" ]; then
        echo niri
      else
        echo unknown
      fi
    }
  '';

  # POSIX-safe single-quoting of an argv vector into one shell command line.
  # Unlike `niri msg action spawn -- argv...`, `umbriel msg spawn` joins its
  # remaining words with spaces and hands the string to `/bin/sh -c`, so
  # arguments carrying spaces or metacharacters must be shell-quoted.
  shQuoteCmdFn = ''
    sh_quote_cmd() {
      local out="" arg q
      for arg in "$@"; do
        q="''${arg//\'/\'\\\'\'}"
        out="''${out:+$out }'$q'"
      done
      printf '%s' "$out"
    }
  '';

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
      screensaver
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

  # Screensaver, Omarchy-style: a random spy- or hacker-movie quote, animated by
  # terminaltexteffects (`tte`) with a random effect per pass, in a
  # fullscreen black ghostty on every output, mirrored: every screen plays the
  # same quote with the same effect at the same moment. Any key, or focus
  # leaving the screensaver, dismisses it, and dismissing it always locks the
  # session: getting back to the desktop takes the password, however the
  # screensaver ends.
  #
  #   screensaver          start it on every output (no-op if locked or running)
  #   screensaver --stop   lock, then close every screensaver window
  #
  # Triggered by Noctalia's idle manager ([idle.behavior.screensaver], 5 min,
  # half the lock timeout like Omarchy's 2.5/5). Its resume_command runs
  # `--stop` on the first input after idle, so mouse movement dismisses it
  # (and locks) too. When the 10 min idle lock comes up over a running
  # screensaver, it takes focus, so the windows see focus leave and close
  # behind the lock screen; unlocking never reveals a stale screensaver.
  # From the system menu there is no idle period, so only a key or a focus
  # change ends it.
  #
  # Windows are found by app-id (ghostty `--class`, which must be a valid GTK
  # application id, hence the dots). The window rule that makes them
  # fullscreen is in wayland.windowManager.niri.settings.window-rule.
  screensaverAppId = "dev.sjr.screensaver";

  # The one way a screensaver ends: lock first, wait for the lock screen to be
  # up, then close the windows. Noctalia's lock is a session lock, which
  # draws above every window, so the desktop is never visible in between.
  # The windows close only after the lock is confirmed. If it never comes up
  # (5 s), they stay open, so a lock failure leaves the screensaver on screen
  # rather than revealing the desktop unlocked; a keypress then retries.
  # A no-op when no screensaver is open, so the idle manager's
  # resume_command cannot lock a session whose screensaver never started
  # (e.g. input during the pre-action fade).
  screensaverDismiss = pkgs.writeShellApplication {
    name = "screensaver-dismiss";
    runtimeInputs = [
      config.programs.noctalia.package
      osConfig.programs.niri.package
      osConfig.programs.umbriel.package
      pkgs.jq
      pkgs.coreutils
    ];
    text = ''
      ${compositorDetectFn}

      app_id=${lib.escapeShellArg screensaverAppId}
      comp=$(active_compositor)

      case "$comp" in
        niri)
          mapfile -t windows < <(niri msg -j windows \
            | jq -r --arg a "$app_id" '.[] | select(.app_id == $a) | .id')
          ;;
        umbriel)
          mapfile -t windows < <(umbriel windows --json \
            | jq -r --arg a "$app_id" '.[] | select(.app_id == $a) | .id')
          ;;
        *)
          exit 0
          ;;
      esac
      [ "''${#windows[@]}" -gt 0 ] || exit 0

      locked() {
        noctalia msg status 2>/dev/null | jq -e '.locked' >/dev/null
      }
      locked || noctalia msg session lock >/dev/null 2>&1 || true
      for _ in $(seq 50); do
        locked && break
        sleep 0.1
      done
      if ! locked; then
        echo "screensaver-dismiss: session did not lock; leaving the screensaver up" >&2
        exit 1
      fi

      case "$comp" in
        niri)
          for id in "''${windows[@]}"; do niri msg action close-window --id "$id" || true; done
          ;;
        umbriel)
          for id in "''${windows[@]}"; do umbriel msg window-close "$id" || true; done
          ;;
      esac
    '';
  };

  # Spy- and hacker-movie quotes, one per tte pass, each with who said it.
  # Wording and speakers come from the films' Wikiquote pages, except The
  # Gray Man, which has none: its two lines are from fan quote sites
  # (moviemistakes.com, moviequotesandmore.com, thyquotes.com), whose wording
  # disagrees slightly. Lives of Others lines are Wikiquote's English
  # translation. Each entry becomes its own text file at build time: the
  # quote wrapped to 52 columns at word boundaries, a blank line, then
  # "— Speaker" and the film right-aligned under the block (tte centres the
  # block as a whole, not line by line).
  #
  # A one-speaker quote sets `who`. A dialogue exchange leaves `who` null and
  # names each speaker inline, "Name: line", one line per "\n"; its
  # attribution is just "— Film".
  screensaverQuotes =
    let
      quotes = [
        {
          who = "James Bond";
          film = "Dr. No (1962)";
          text = "Bond. James Bond.";
        }
        {
          who = "James Bond";
          film = "Dr. No (1962)";
          text = "That's a Smith & Wesson, and you've had your six.";
        }
        {
          who = null;
          film = "Goldfinger (1964)";
          text = "Bond: Do you expect me to talk?\nGoldfinger: No, Mr. Bond, I expect you to die!";
        }
        {
          who = "Auric Goldfinger";
          film = "Goldfinger (1964)";
          text = "Mr Bond, they have a saying in Chicago: 'Once is happenstance. Twice is coincidence. The third time it's enemy action.'";
        }
        {
          who = "James Bond";
          film = "On Her Majesty's Secret Service (1969)";
          text = "We have all the time in the world.";
        }
        {
          who = null;
          film = "GoldenEye (1995)";
          text = "Trevelyan: For England, James?\nBond: No. For me.";
        }
        {
          who = "Elliot Carver";
          film = "Tomorrow Never Dies (1997)";
          text = "Words are the new weapons, satellites the new artillery.";
        }
        {
          who = null;
          film = "The World Is Not Enough (1999)";
          text = "Elektra: I could have given you the world.\nBond: The world is not enough.\nElektra: Foolish sentiment.";
        }
        {
          who = null;
          film = "Casino Royale (2006)";
          text = "Vesper: I'm the money.\nBond: Every penny of it.";
        }
        {
          who = "James Bond";
          film = "Casino Royale (2006)";
          text = "I'm sorry. That last hand... nearly killed me.";
        }
        {
          who = "M";
          film = "Skyfall (2012)";
          text = "Orphans always make the best recruits.";
        }
        {
          who = "M";
          film = "Skyfall (2012)";
          text = "Regret is unprofessional.";
        }
        {
          who = "Q";
          film = "Skyfall (2012)";
          text = "I'll hazard I can do more damage on my laptop sitting in my pyjamas before my first cup of Earl Grey than you can do in a year in the field.";
        }
        {
          who = "Voice on tape";
          film = "Mission: Impossible (1996)";
          text = "Your mission, Jim, should you choose to accept it...";
        }
        {
          who = "Voice on tape";
          film = "Mission: Impossible (1996)";
          text = "This tape will self-destruct in five seconds. Good luck, Jim.";
        }
        {
          who = "Ethan Hunt";
          film = "Mission: Impossible (1996)";
          text = "Kittridge, you've never seen me very upset.";
        }
        {
          who = "Alan Hunley";
          film = "Mission: Impossible - Rogue Nation (2015)";
          text = "Sir, Hunt is the living manifestation of destiny, and he has made you... his mission.";
        }
        {
          who = "The Professor";
          film = "The Bourne Identity (2002)";
          text = "Look at this. Look at what they make you give.";
        }
        {
          who = "Jason Bourne";
          film = "The Bourne Identity (2002)";
          text = "Who has a safety deposit box full of... money and six passports and a gun?";
        }
        {
          who = "Jason Bourne";
          film = "The Bourne Identity (2002)";
          text = "How can I know that and not know who I am?";
        }
        {
          who = "Alexander Conklin";
          film = "The Bourne Identity (2002)";
          text = "I don't send you to kill! I send you to be invisible.";
        }
        {
          who = "Jason Bourne";
          film = "The Bourne Ultimatum (2007)";
          text = "Get some rest, Pam. You look tired.";
        }
        {
          who = "Jason Bourne";
          film = "The Bourne Ultimatum (2007)";
          text = "I remember. I remember everything.";
        }
        {
          who = "Sam";
          film = "Ronin (1998)";
          text = "Whenever there is any doubt, there is no doubt. That's the first thing they teach you.";
        }
        {
          who = "Sam";
          film = "Ronin (1998)";
          text = "Lady, I never walk into a place I don't know how to walk out of.";
        }
        {
          who = "Vincent";
          film = "Ronin (1998)";
          text = "Everyone's your brother until the rent comes due.";
        }
        {
          who = "Harry Hart";
          film = "Kingsman: The Secret Service (2014)";
          text = "Manners maketh man.";
        }
        {
          who = "Harry Hart";
          film = "Kingsman: The Secret Service (2014)";
          text = "A suit is the modern gentleman's armour. And the Kingsman agents are the new knights.";
        }
        {
          who = null;
          film = "Bridge of Spies (2015)";
          text = "Donovan: Aren't you worried?\nAbel: Would it help?";
        }
        {
          who = "Turner";
          film = "Three Days of the Condor (1975)";
          text = "Listen. I work for the CIA. I'm not a spy. I just read books.";
        }
        {
          who = null;
          film = "Three Days of the Condor (1975)";
          text = "Atwood: Otherwise...\nJoubert: Otherwise does not exist.";
        }
        {
          who = "Nathan Muir";
          film = "Spy Game (2001)";
          text = "When did Noah build the ark, Gladys? Before the rain.";
        }
        {
          who = "Nathan Muir";
          film = "Spy Game (2001)";
          text = "She had worked both ends against the middle for so long, the middle decided to give up and go home.";
        }
        {
          who = "Harry Lime";
          film = "The Third Man (1949)";
          text = "Oh, Holly, you and I aren't heroes. The world doesn't make any heroes outside of your stories.";
        }
        {
          who = "Major Calloway";
          film = "The Third Man (1949)";
          text = "Death's at the bottom of everything, Martins. Leave death to the professionals.";
        }
        {
          who = "Alicia Huberman";
          film = "Notorious (1946)";
          text = "I'm allergic to American agents. Their fine points don't particularly appeal to me.";
        }
        {
          who = "Thomas Reynolds";
          film = "Enemy of the State (1998)";
          text = "The only privacy that's left is the inside of your head.";
        }
        {
          who = "Carl";
          film = "Munich (2005)";
          text = "The only thing that really scares you guys is stillness.";
        }
        {
          who = "Admiral Greer";
          film = "The Hunt for Red October (1990)";
          text = "Now, understand, Commander: The torpedo did not self-destruct. You heard it hit the hull. And I... was never here.";
        }
        {
          who = "Captain Marko Ramius";
          film = "The Hunt for Red October (1990)";
          text = "A great day, comrades. We sail into history.";
        }
        {
          who = null;
          film = "Patriot Games (1992)";
          text = "Greer: Tell me one thing in life that is absolutely for certain.\nRyan: My daughter's love.";
        }
        {
          who = "The coroner";
          film = "Atomic Blonde (2017)";
          text = "Miss Lloyd, in Germany, we don't make simple mistakes.";
        }
        {
          who = "Maya";
          film = "Zero Dark Thirty (2012)";
          text = "You can't run a global network of interconnected cells from a cave.";
        }
        {
          who = "Edward Wilson";
          film = "The Good Shepherd (2006)";
          text = "It isn't about dedication and loyalty, it's about belief in what we do.";
        }
        {
          who = "Susan Cooper";
          film = "Spy (2015)";
          text = "Well-behaved women often make history.";
        }
        {
          who = "Dr. Evil";
          film = "Austin Powers: International Man of Mystery (1997)";
          text = "There's nothing more pathetic than an aging hipster.";
        }
        {
          who = null;
          film = "Thunderball (1965)";
          text = "Bond: Everything you give me...\nQ: ...is treated with equal contempt. Yes, I know.";
        }
        {
          who = "James Bond";
          film = "You Only Live Twice (1967)";
          text = "Oh the things I do for England.";
        }
        {
          who = "Blofeld";
          film = "You Only Live Twice (1967)";
          text = "You only live twice, Mr. Bond.";
        }
        {
          who = "Mr. Big";
          film = "Live and Let Die (1973)";
          text = "Names is for tombstones, baby!";
        }
        {
          who = "Sheriff J.W. Pepper";
          film = "Live and Let Die (1973)";
          text = "Secret AGENT? On WHOSE side?";
        }
        {
          who = "Lazar";
          film = "The Man with the Golden Gun (1974)";
          text = "Mr. Bond, bullets do not kill. It is the finger that pulls the trigger.";
        }
        {
          who = null;
          film = "The Man with the Golden Gun (1974)";
          text = "Bond: Six bullets to your one?\nScaramanga: I only need one.";
        }
        {
          who = null;
          film = "The Spy Who Loved Me (1977)";
          text = "Bond: Q, have I ever let you down?\nQ: Frequently.";
        }
        {
          who = "Hugo Drax";
          film = "Moonraker (1979)";
          text = "You appear with the tedious inevitability of an unloved season.";
        }
        {
          who = "James Bond";
          film = "For Your Eyes Only (1981)";
          text = "That's détente, comrade. You don't have it, I don't have it!";
        }
        {
          who = null;
          film = "A View to a Kill (1985)";
          text = "May Day: Wow! What a view...\nZorin: ...to a kill!";
        }
        {
          who = "Mr. White";
          film = "Spectre (2015)";
          text = "I always knew death would wear a familiar face, but not yours.";
        }
        {
          who = null;
          film = "Spectre (2015)";
          text = "Madeleine: Why, given every other possible option, does a man choose the life of a paid assassin?\nBond: Well, it was that or the priesthood.";
        }
        {
          who = null;
          film = "Mission: Impossible - Ghost Protocol (2011)";
          text = "Benji: Now remember: 'Blue is glue!'\nEthan: And when it's red?\nBenji: Dead.";
        }
        {
          who = "Ethan Hunt";
          film = "Mission: Impossible - Ghost Protocol (2011)";
          text = "Failure to a terrorist is just a rehearsal for success.";
        }
        {
          who = "Erika Sloane";
          film = "Mission: Impossible - Fallout (2018)";
          text = "You use a scalpel. I prefer a hammer.";
        }
        {
          who = "Erika Sloane";
          film = "Mission: Impossible - Fallout (2018)";
          text = "The IMF is Halloween, Alan. A bunch of grown men in rubber masks playing trick-or-treat.";
        }
        {
          who = "Jason Bourne";
          film = "The Bourne Ultimatum (2007)";
          text = "This is where it started for me. This is where it ends.";
        }
        {
          who = "Marie";
          film = "The Bourne Supremacy (2004)";
          text = "But that's why we write it down. Because sooner or later, you remember something good.";
        }
        {
          who = "President Muffley";
          film = "Dr. Strangelove (1964)";
          text = "Gentlemen, you can't fight in here! This is the War Room!";
        }
        {
          who = "The Jackal";
          film = "The Day of the Jackal (1973)";
          text = "This is a once in a lifetime job. Whoever does it can never work again.";
        }
        {
          who = null;
          film = "The Day of the Jackal (1973)";
          text = "Rodin: What codename will you use?\nThe Jackal: Why not 'the Jackal'?";
        }
        {
          who = "Ben Marco";
          film = "The Manchurian Candidate (1962)";
          text = "Intelligence officer. Stupidity officer is more like it.";
        }
        {
          who = "Dr. Yen Lo";
          film = "The Manchurian Candidate (1962)";
          text = "His brain has not only been washed, as they say, it's been dry-cleaned.";
        }
        {
          who = "Maxwell Smart";
          film = "Get Smart (2008)";
          text = "Freeze, times infinity.";
        }
        {
          who = null;
          film = "Get Smart (2008)";
          text = "Smart: Well, not everything's a competition.\nAgent 99: If it were, I'd win.";
        }
        {
          who = null;
          film = "Atomic Blonde (2017)";
          text = "Percival: Truth and lies. People like us don't know the difference.\nLorraine: No, we know the difference, David. We choose to ignore it.";
        }
        {
          who = "Lorraine Broughton";
          film = "Atomic Blonde (2017)";
          text = "You know those movies where the picture just starts to slow down... and melt? Then catch fire? Well, that's Berlin.";
        }
        {
          who = "David Percival";
          film = "Atomic Blonde (2017)";
          text = "Ironic. The news will tell them there will be no more secrets. But you and I, we both know that's not true. This world is run on secrets.";
        }
        {
          who = null;
          film = "Atomic Blonde (2017)";
          text = "Percival: It's a double pleasure to deceive the deceiver.\nLorraine: Niccolo Machiavelli. It was on your shelf.";
        }
        {
          who = null;
          film = "Atomic Blonde (2017)";
          text = "Delphine: When you tell the truth, you look different. Your eyes change.\nLorraine: Thanks for the warning.";
        }
        {
          who = "Austin Powers";
          film = "Austin Powers: International Man of Mystery (1997)";
          text = "It's freedom, baby, yeah!";
        }
        {
          who = "Golda Meir";
          film = "Munich (2005)";
          text = "Every civilization finds it necessary to negotiate compromises with its own values.";
        }
        {
          who = null;
          film = "Munich (2005)";
          text = "Carl: It's strange, isn't it, to think of oneself as an assassin?\nAvner: Think of yourself as something else then.";
        }
        {
          who = "Aisha";
          film = "Body of Lies (2008)";
          text = "A man is not his job.";
        }
        {
          who = "Osbourne Cox";
          film = "Burn After Reading (2008)";
          text = "Next to you, we all have a drinking problem!";
        }
        {
          who = "Dreyman";
          film = "The Lives of Others (2006)";
          text = "Can someone who has heard this music, I mean truly heard it, really be a bad person?";
        }
        {
          who = "Clover Wilson";
          film = "The Good Shepherd (2006)";
          text = "Agency first, God second.";
        }
        {
          who = "James Bond";
          film = "The Living Daylights (1987)";
          text = "I only kill professionals.";
        }
        {
          who = null;
          film = "The Living Daylights (1987)";
          text = "Pushkin: Butchers.\nWhitaker: Surgeons. They cut away society's dead flesh.";
        }
        {
          who = "General Georgi Koskov";
          film = "The Living Daylights (1987)";
          text = "For you I have great affection, but we have an old saying: duty has no sweethearts.";
        }
        {
          who = "Colonel Moon";
          film = "Die Another Day (2002)";
          text = "I studied at Oxford and Harvard. Majored in Western hypocrisy.";
        }
        {
          who = "James Bond";
          film = "Quantum of Solace (2008)";
          text = "I don't think the dead care about vengeance.";
        }
        {
          who = "James Bond";
          film = "Quantum of Solace (2008)";
          text = "If they wanted his soul, they should have made a deal with a priest.";
        }
        {
          who = null;
          film = "Quantum of Solace (2008)";
          text = "Camille: Friend of yours?\nBond: I don't have any friends.";
        }
        {
          who = "Swanbeck";
          film = "Mission: Impossible II (2000)";
          text = "This is not mission difficult, Mr. Hunt, it's mission impossible.";
        }
        {
          who = "Ethan Hunt";
          film = "Mission: Impossible II (2000)";
          text = "If I let you know where I'm going, I won't be on holiday.";
        }
        {
          who = "Owen Davian";
          film = "Mission: Impossible III (2006)";
          text = "Oh no, it's fine. I always spill red wine on my white custom-made shirt.";
        }
        {
          who = "Benji Dunn";
          film = "Mission: Impossible III (2006)";
          text = "Okay, you're on Interpol's most wanted list. And that, by the way, is a spectacular list to be on.";
        }
        {
          who = "Aaron Cross";
          film = "The Bourne Legacy (2012)";
          text = "I'm still trying to figure out if you're supposed to kill me or give me a pep-talk.";
        }
        {
          who = "Eric Byer";
          film = "The Bourne Legacy (2012)";
          text = "We are morally indefensible, and absolutely necessary.";
        }
        {
          who = "Mark Turso";
          film = "The Bourne Legacy (2012)";
          text = "You were given a Ferrari and your people treated it like a lawnmower.";
        }
        {
          who = "Robert Dewey";
          film = "Jason Bourne (2016)";
          text = "Better get some sleep, kid. You got a long 24 hours ahead of you.";
        }
        {
          who = "Poppy Adams";
          film = "Kingsman: The Golden Circle (2017)";
          text = "I don't like easy. I like proof.";
        }
        {
          who = "Agent Tequila";
          film = "Kingsman: The Golden Circle (2017)";
          text = "That's 1963 Statesman Reserve. You just made it personal.";
        }
        {
          who = "Harry Hart";
          film = "Kingsman: The Golden Circle (2017)";
          text = "This is not the end. It is not the beginning of the end. But it is, perhaps, the end of the beginning.";
        }
        {
          who = "Smith";
          film = "The 39 Steps (1935)";
          text = "These men will stick at nothing.";
        }
        {
          who = "Rick Blaine";
          film = "Casablanca (1942)";
          text = "Of all the gin joints in all the towns in all the world, she walks into mine.";
        }
        {
          who = "Captain Renault";
          film = "Casablanca (1942)";
          text = "Major Strasser has been shot. Round up the usual suspects.";
        }
        {
          who = "Rick Blaine";
          film = "Casablanca (1942)";
          text = "Louis, I think this is the beginning of a beautiful friendship.";
        }
        {
          who = null;
          film = "Clear and Present Danger (1994)";
          text = "Ryan: No, no, no! Not black and white Ritter, right and wrong!\nRitter: Gray! The world is gray, Jack!";
        }
        {
          who = "Jack Ryan";
          film = "Clear and Present Danger (1994)";
          text = "I'm sorry, Mr. President, I don't dance.";
        }
        {
          who = "Lester Siegel";
          film = "Argo (2012)";
          text = "We did suicide missions in the army that had better odds than this.";
        }
        {
          who = "Jack O'Donnell";
          film = "Argo (2012)";
          text = "If we wanted applause, we would have joined the circus.";
        }
        {
          who = "Tony Mendez";
          film = "Argo (2012)";
          text = "Or you could just send in training wheels and meet them at the border with Gatorade.";
        }
        {
          who = "Alejandro Gillick";
          film = "Sicario (2015)";
          text = "Nothing will make sense to your American ears, and you will doubt everything that we do, but in the end you will understand.";
        }
        {
          who = null;
          film = "Sicario (2015)";
          text = "Kate: What's our objective?\nGraver: To dramatically overreact.";
        }
        {
          who = "Alejandro Gillick";
          film = "Sicario (2015)";
          text = "You are not a wolf. And this is the land of wolves now.";
        }
        {
          who = "Albert Gibson";
          film = "True Lies (1994)";
          text = "You know what? I'm sick of being in the van. You guys can be in the van next time.";
        }
        {
          who = "Elliot Carver";
          film = "Tomorrow Never Dies (1997)";
          text = "The distance between insanity and genius is measured only by success.";
        }
        {
          who = "Renard";
          film = "The World Is Not Enough (1999)";
          text = "A man tires of being executed.";
        }
        {
          who = "M";
          film = "Dr. No (1962)";
          text = "If you carry a double-O number, it means you're licensed to kill, not get killed.";
        }
        {
          who = "Szell";
          film = "Marathon Man (1976)";
          text = "Is it safe?";
        }
        {
          who = "Dr. Christian Szell";
          film = "Marathon Man (1976)";
          text = "You're weak. Your father was weak in his way. Your brother in his, now you in yours. You are all so predictable.";
        }
        {
          who = "Harry Caul";
          film = "The Conversation (1974)";
          text = "I'm not afraid of death but I am afraid of murder.";
        }
        {
          who = "Harry Caul";
          film = "The Conversation (1974)";
          text = "I build all my own equipment.";
        }
        {
          who = "Professor Michael Armstrong";
          film = "Torn Curtain (1966)";
          text = "It takes a scientist to pick a scientist's brain.";
        }
        {
          who = "Victoria";
          film = "Red (2010)";
          text = "I kill people, dear.";
        }
        {
          who = "Ivan Simonov";
          film = "Red (2010)";
          text = "I miss the old days. I haven't killed anyone in years.";
        }
        {
          who = "James B. Donovan";
          film = "Bridge of Spies (2015)";
          text = "Everyone will hate me, but at least I'll lose.";
        }
        {
          who = "George Smiley";
          film = "Tinker Tailor Soldier Spy (2011)";
          text = "He's a fanatic. And the fanatic is always concealing a secret doubt.";
        }
        {
          who = "Control";
          film = "Tinker Tailor Soldier Spy (2011)";
          text = "Nothing is genuine anymore!";
        }
        {
          who = "Bill Haydon";
          film = "Tinker Tailor Soldier Spy (2011)";
          text = "I had to pick a side, George. And the West has become so very ugly...";
        }
        {
          who = "Johnny English";
          film = "Johnny English (2003)";
          text = "A good agent doesn't need gadgets. The only gadgets I've ever needed are a sharp eye, a finely tuned ear and a slightly bigger brain than is strictly necessary.";
        }
        {
          who = "Johnny English";
          film = "Johnny English (2003)";
          text = "The word 'mistake' sir is not one that appears in my dictionary.";
        }
        {
          who = "Neil";
          film = "Tenet (2020)";
          text = "What's happened's happened. Which is an expression of faith in the mechanics of the world. It's not an excuse to do nothing.";
        }
        {
          who = "Brill";
          film = "Enemy of the State (1998)";
          text = "In guerrilla warfare they taught us to use our weaknesses as strengths.";
        }
        {
          who = "Robert Clayton Dean";
          film = "Enemy of the State (1998)";
          text = "Oh, conspiracy theorists of the world, unite.";
        }
        {
          who = "Maya";
          film = "Zero Dark Thirty (2012)";
          text = "I believe I was spared so I could finish the job.";
        }
        {
          who = null;
          film = "The Good Shepherd (2006)";
          text = "Palmi: You're the guys that scare me. You're the people that make big wars.\nWilson: No, we make sure the wars are small ones.";
        }
        {
          who = "Rick Ford";
          film = "Spy (2015)";
          text = "Well, I make a habit out of doing things that people say I can't do.";
        }
        {
          who = null;
          film = "Three Days of the Condor (1975)";
          text = "Atwood: Where did he learn evasive moves?\nHiggins: He reads.";
        }
        {
          who = "Nathan Muir";
          film = "Spy Game (2001)";
          text = "Put away some money so you can die someplace warm and don't ever touch it.";
        }
        {
          who = "Nathan Muir";
          film = "Spy Game (2001)";
          text = "Technology gets better everyday. That's fine. But most of the time all you need is a stick of gum, a pocket knife and a smile.";
        }
        {
          who = "Nathan Muir";
          film = "Spy Game (2001)";
          text = "You go off the reservation, I will not come after you.";
        }
        {
          who = "Nathan Muir";
          film = "Spy Game (2001)";
          text = "Don't ever risk your life or career for an asset. If it comes down to you or them... send flowers.";
        }
        {
          who = "Nathan Muir";
          film = "Spy Game (2001)";
          text = "What if she were an asset? You told her four lies that now have to be true.";
        }
        {
          who = null;
          film = "Spy Game (2001)";
          text = "Bishop: I thought spies drank martinis.\nMuir: Scotch, never less than twelve years old.\nBishop: Is that right? Agency rules?\nMuir: My rules.";
        }
        {
          who = null;
          film = "Spy Game (2001)";
          text = "Bishop: Happy Birthday, Nathan. Did you know Langley has seven different birth dates for you?\nMuir: And they're all wrong.";
        }
        {
          who = null;
          film = "Spy Game (2001)";
          text = "Muir: The man reading the menu. Threat?\nBishop: Only to the hostess.";
        }
        {
          who = "Troy Fogler";
          film = "Spy Game (2001)";
          text = "No one knows Nathan, not really.";
        }
        {
          who = "Solomon Lane";
          film = "Mission: Impossible - Fallout (2018)";
          text = "I don't care in the least what people think or feel.";
        }
        {
          who = "Lloyd Hansen";
          film = "The Gray Man (2022)";
          text = "If you wanna make an omelet, you gotta kill some people.";
        }
        {
          who = "Lloyd Hansen";
          film = "The Gray Man (2022)";
          text = "Extra ten million to the first guy to put a bullet in this Ken doll's brain.";
        }
        {
          who = "Razor";
          film = "Hackers (1995)";
          text = "Remember, hacking is more than just a crime. It's a survival trait.";
        }
        {
          who = "The Plague";
          film = "Hackers (1995)";
          text = "There is no right or wrong, just fun and boring.";
        }
        {
          who = "Acid Burn";
          film = "Hackers (1995)";
          text = "Never send a boy to do a woman's job.";
        }
        {
          who = "Joshua";
          film = "WarGames (1983)";
          text = "A STRANGE GAME. THE ONLY WINNING MOVE IS NOT TO PLAY.";
        }
        {
          who = "Joshua";
          film = "WarGames (1983)";
          text = "SHALL WE PLAY A GAME?";
        }
        {
          who = "Stephen Falken";
          film = "WarGames (1983)";
          text = "General, you are listening to a machine! Do the world a favor and don't act like one.";
        }
        {
          who = null;
          film = "Sneakers (1992)";
          text = "Carl: So, it's a code-breaker.\nBishop: No, it's The code-breaker. No more secrets.";
        }
        {
          who = "Cosmo";
          film = "Sneakers (1992)";
          text = "The world isn't run by weapons anymore, or energy, or money, it's run by little ones and zeroes, little bits of data. It's all just electrons.";
        }
        {
          who = null;
          film = "Sneakers (1992)";
          text = "Bishop: Organized crime?\nCosmo: Ha, don't kid yourself. It's not that organized.";
        }
        {
          who = null;
          film = "The Net (1995)";
          text = "Devlin: Computers are your life, aren't they?\nAngela: Yes. The perfect hiding place.";
        }
        {
          who = "Spoon Boy";
          film = "The Matrix (1999)";
          text = "There is no spoon.";
        }
        {
          who = "Morpheus";
          film = "The Matrix (1999)";
          text = "Unfortunately, no one can be... told what the Matrix is. You have to see it for yourself.";
        }
        {
          who = "Morpheus";
          film = "The Matrix (1999)";
          text = "Remember: all I'm offering is the truth. Nothing more.";
        }
        {
          who = "Master Control Program";
          film = "Tron (1982)";
          text = "End of Line.";
        }
        {
          who = "Flynn";
          film = "Tron (1982)";
          text = "Greetings, Programs!";
        }
        {
          who = "Rinzler";
          film = "Tron: Legacy (2010)";
          text = "I fight—for the users!";
        }
        {
          who = "Richard Mackey";
          film = "Tron: Legacy (2010)";
          text = "This year we put a “12” on the box.";
        }
        {
          who = "Sean Parker";
          film = "The Social Network (2010)";
          text = "A million dollars isn't cool. You know what's cool? A billion dollars.";
        }
        {
          who = "Erica Albright";
          film = "The Social Network (2010)";
          text = "The internet isn't written in pencil, Mark. It's written in ink.";
        }
        {
          who = "Mark Zuckerberg";
          film = "The Social Network (2010)";
          text = "A guy who makes a nice chair doesn't owe money to everyone who has ever built a chair.";
        }
        {
          who = "Milo Hoffman";
          film = "Antitrust (2001)";
          text = "Human knowledge belongs to the world.";
        }
        {
          who = "Gary Winston";
          film = "Antitrust (2001)";
          text = "This business is binary, you're a one or a zero. Alive or dead.";
        }
        {
          who = "Lex Murphy";
          film = "Jurassic Park (1993)";
          text = "It's a UNIX system, I know this!";
        }
        {
          who = "Milton Waddams";
          film = "Office Space (1999)";
          text = "I believe you have my stapler...";
        }
        {
          who = "Bill Lumbergh";
          film = "Office Space (1999)";
          text = "I'm going to need those TPS reports... ASAP...";
        }
        {
          who = "Edward Snowden";
          film = "Snowden (2016)";
          text = "No matter who you are, every day of your life, you're sitting in a database just ready to be looked at.";
        }
        {
          who = "Corbin O'Brian";
          film = "Snowden (2016)";
          text = "Secrecy is security and security is victory.";
        }
      ];
    in
    pkgs.runCommand "screensaver-quotes" { } (
      ''
        mkdir -p "$out"
        # render TEXT WHO FILM N — WHO may be empty (a dialogue exchange).
        # The file is the quote's lines unwrapped, a lone "@@", then the
        # attribution lines; screensaver-run lays it out for the screen.
        render() {
          {
            printf '%b\n' "$1"
            echo "@@"
            if [ -n "$2" ]; then
              echo "— $2"
              echo "$3"
            else
              echo "— $3"
            fi
          } > "$out/$4.txt"
        }
      ''
      + lib.concatImapStrings (
        i: q:
        "render ${lib.escapeShellArg q.text} ${
          lib.escapeShellArg (if q.who == null then "" else q.who)
        } ${lib.escapeShellArg q.film} ${toString i}\n"
      ) quotes
    );

  # The loop inside each window: `screensaver-run <state-dir> <index>`.
  #
  # Every output shows the same thing at the same moment. Window 0 leads:
  # before each pass it waits until every window has reported in for that
  # pass, holds the previous quote long enough to read, then publishes the
  # pass in $dir/pass ("N SEED COLS LINES QUOTE", written atomically). Every
  # window, the leader included, then plays it. Mirroring rests on
  # `tte --seed`, which seeds Python's global `random`, so it fixes both the
  # effect choice and the effect's own randomness: with the same seed and the
  # same canvas, every window renders the same frames. The canvas is the
  # smallest terminal grid across the windows (each reports its size as it
  # checks in), centred on the larger screens.
  #
  # Each window polls for a key (0.1 s read timeout) the whole time, and for
  # focus leaving the screensaver once $dir/ready exists, i.e. once the
  # launcher has finished moving windows between outputs. A window that
  # never reports in only delays a pass by the 30 s check-in timeout.
  screensaverRun = pkgs.writeShellApplication {
    name = "screensaver-run";
    runtimeInputs = [
      pkgs.terminaltexteffects
      pkgs.ncurses # tput
      pkgs.coreutils # shuf, sort
      pkgs.findutils
      pkgs.gnugrep
      pkgs.gawk
      pkgs.gnused
      pkgs.jq
      osConfig.programs.niri.package
      osConfig.programs.umbriel.package
    ];
    text = ''
      ${compositorDetectFn}

      app_id=${lib.escapeShellArg screensaverAppId}
      dir=$1
      index=$2
      comp=$(active_compositor)

      stop_tte() {
        if [ -n "''${tte_pid:-}" ]; then kill "$tte_pid" 2>/dev/null || true; fi
        tte_pid=
      }
      # The window is being closed (dismissed from another window, or by
      # --stop): nothing to do but stop.
      trap 'stop_tte; exit 0' INT TERM HUP

      # A key or a focus change here: lock, then close every window. If the
      # lock fails, the screensaver keeps running and the next key retries.
      quit_all() {
        if ${lib.getExe screensaverDismiss}; then
          stop_tte
          exit 0
        fi
      }

      is_screensaver_focused() {
        case "$comp" in
          niri)
            niri msg -j focused-window | jq -e --arg a "$app_id" '.app_id == $a' >/dev/null
            ;;
          umbriel)
            umbriel focused-window --json 2>/dev/null | jq -e --arg a "$app_id" '.app_id == $a' >/dev/null
            ;;
          *)
            return 0
            ;;
        esac
      }

      # One poll step: exit everything on a key, or on focus leaving the
      # screensaver windows once placement is done.
      tick() {
        if read -rsn1 -t 0.1; then quit_all; fi
        if [ -e "$dir/ready" ] && ! is_screensaver_focused; then
          quit_all
        fi
      }

      # layout QUOTE COLS > text — wrap the quote to fill the shared grid and
      # centre it. The wrap width is the grid minus a margin, then narrowed
      # as far as it goes without adding a line, so the lines come out even
      # (no single word stranded on the last one). A one-speaker quote has
      # each line centred in the block; an exchange stays left-aligned so the
      # speaker names line up. The attribution sits right-aligned under it.
      # tte then centres the whole block on the canvas.
      layout() {
        local body attr width lines narrower
        body=$(sed '/^@@$/,$d' "$1")
        attr=$(sed '1,/^@@$/d' "$1")
        width=$(($2 - 8))
        [ "$width" -ge 20 ] || width=20
        lines=$(printf '%s\n' "$body" | fold -s -w "$width" | wc -l)
        while [ "$width" -gt 12 ]; do
          narrower=$(printf '%s\n' "$body" | fold -s -w $((width - 1)) | wc -l)
          [ "$narrower" -eq "$lines" ] || break
          width=$((width - 1))
        done
        {
          printf '%s\n' "$body" | fold -s -w "$width" | sed 's/[[:space:]]*$//'
          echo "@@"
          printf '%s\n' "$attr"
        } | LC_ALL=C.UTF-8 gawk '
          /^@@$/ { sep = 1; next }
          { if (sep) a[++na] = $0; else b[++nb] = $0
            if (length($0) > w) w = length($0) }
          END {
            # A dialogue exchange (its only attribution line is the film)
            # stays left-aligned so the speaker names line up.
            for (i = 1; i <= nb; i++)
              printf "%*s%s\n", (na == 1 ? 0 : int((w - length(b[i])) / 2)), "", b[i]
            print ""
            for (i = 1; i <= na; i++) printf "%*s\n", w, a[i]
          }'
      }

      # The pass number currently published in $dir/pass (0 if none yet).
      published() {
        if [ -e "$dir/pass" ]; then awk '{ print $1; exit }' "$dir/pass"; else echo 0; fi
      }

      printf '\033[?25l' # hide the terminal cursor
      while [ ! -e "$dir/ready" ]; do tick; done
      total=$(cat "$dir/count")

      n=0
      last=
      while true; do
        n=$((n + 1))
        # Check in for pass n with this window's current grid.
        printf '%s %s %s\n' "$n" "$(tput cols)" "$(tput lines)" > "$dir/at-$index.tmp"
        mv "$dir/at-$index.tmp" "$dir/at-$index"

        if [ "$index" -eq 0 ]; then
          waited=0
          while [ "$(cat "$dir"/at-* 2>/dev/null | awk -v n="$n" '$1 == n' | wc -l)" -lt "$total" ] \
            && [ "$waited" -lt 300 ]; do
            tick
            waited=$((waited + 1))
          done
          # Hold the finished quote long enough to read (6 s).
          if [ "$n" -gt 1 ]; then for _ in $(seq 60); do tick; done; fi
          read -r cols lines < <(cat "$dir"/at-* | awk -v n="$n" '
            $1 == n { if (!c || $2 < c) c = $2; if (!l || $3 < l) l = $3 }
            END { print c, l }')
          # A random quote, never the same one twice in a row, laid out once
          # for the shared grid so every window plays identical text.
          quote=$(find ${screensaverQuotes} -name '*.txt' | grep -vxF -- "$last" | shuf -n1)
          last=$quote
          layout "$quote" "$cols" > "$dir/text-$n"
          rm -f "$dir/text-$((n - 2))"
          # Canvas height: two rows under the smallest grid, so even that
          # window has a spare row to shift the canvas into for centring.
          printf '%s %s %s %s %s\n' "$n" "$(shuf -i 1-2147483647 -n1)" "$cols" "$((lines - 2))" "$dir/text-$n" \
            > "$dir/pass.tmp"
          mv "$dir/pass.tmp" "$dir/pass"
        fi

        while [ "$(published)" -lt "$n" ]; do tick; done
        read -r _ seed cols lines quote < "$dir/pass"

        # tte draws its canvas downward from the cursor, and its vertical
        # canvas anchor counts from the terminal's bottom, so on a window
        # taller than the shared canvas `--anchor-canvas c` leaves the
        # padding all below the text. Centre vertically here instead, and let
        # tte centre only horizontally (`s`: column offset, no row offset).
        #
        # Inside the canvas, tte centres the text with integer maths that can
        # leave it a row high (rows count up from the bottom: the text's
        # bottom row is 1 + delta, delta = canvas centre row - h/2). Redo that
        # sum, then move the cursor so the TEXT, not the canvas, lands
        # centred in this window. Clamped so the canvas stays on screen and
        # tte's row-per-line prep never scrolls it.
        rows=$(tput lines)
        h=$(wc -l < "$quote")
        delta=$((1 + (lines - 1) / 2 - h / 2))
        above=$((lines - h - delta)) # canvas rows above the text
        top=$(((rows - h) / 2 - above))
        [ "$top" -le $((rows - lines - 1)) ] || top=$((rows - lines - 1))
        [ "$top" -ge 0 ] || top=0
        clear
        tput cup "$top" 0
        # print is excluded: it is a plain typewriter, not a screensaver.
        # --no-restore-cursor/--no-eol: by default tte re-shows the cursor
        # and prints a newline when an effect ends, leaving a cursor on
        # screen through the hold between quotes.
        tte --input-file "$quote" \
          --seed "$seed" \
          --frame-rate 120 \
          --canvas-width "$cols" --canvas-height "$lines" \
          --anchor-canvas s --anchor-text c \
          --no-restore-cursor --no-eol \
          --random-effect --exclude-effects print &
        tte_pid=$!
        while kill -0 "$tte_pid" 2>/dev/null; do tick; done
        tte_pid=
      done
    '';
  };

  screensaver = pkgs.writeShellApplication {
    name = "screensaver";
    runtimeInputs = [
      config.programs.noctalia.package
      osConfig.programs.niri.package
      osConfig.programs.umbriel.package
      pkgs.jq
      pkgs.coreutils
    ];
    text = ''
      ${compositorDetectFn}
      ${shQuoteCmdFn}

      app_id=${lib.escapeShellArg screensaverAppId}
      dir="''${XDG_RUNTIME_DIR:-/tmp}/screensaver"
      comp=$(active_compositor)

      ids() {
        case "$comp" in
          niri)
            niri msg -j windows | jq -r --arg a "$app_id" '[.[] | select(.app_id == $a) | .id] | sort[]'
            ;;
          umbriel)
            umbriel windows --json | jq -r --arg a "$app_id" '[.[] | select(.app_id == $a) | .id] | sort[]'
            ;;
        esac
      }

      if [ "''${1:-}" = "--stop" ]; then
        exec ${lib.getExe screensaverDismiss}
      fi

      case "$comp" in
        niri | umbriel) ;;
        *) exit 0 ;;
      esac

      # Under the lock screen nobody would see it, and it would still be
      # there after unlock.
      if noctalia msg status 2>/dev/null | jq -e '.locked' >/dev/null; then exit 0; fi
      [ -z "$(ids)" ] || exit 0

      rm -rf "$dir"
      mkdir -p "$dir"
      # Whatever happens below, release the windows: they wait for this file
      # before they start (and before they watch focus).
      trap 'touch "$dir/ready"' EXIT

      # Each output's font size is set from its logical size so every screen
      # gets about the same character grid, ~64 columns by 18+ rows: the
      # quote then fills a laptop panel and a 27" monitor alike. JetBrains
      # Mono's cell is 0.6 em wide and ~1.32 em tall, and ghostty renders a
      # point as 4/3 logical px, so a cell is ~0.8 pt wide and ~1.76 pt tall.
      # The windows still share the smallest grid, so a miss here only costs
      # a little margin, never alignment.
      # Names and sizes come from ONE query, sorted by name so indices stay
      # paired across the spawn and placement loops.
      outputs=()
      sizes=()
      case "$comp" in
        niri)
          while read -r name size; do
            outputs+=("$name")
            sizes+=("$size")
          done < <(niri msg -j outputs \
            | jq -r 'to_entries | sort_by(.key)[]
                | select(.value.current_mode != null and .value.logical != null)
                | "\(.key) \([(.value.logical.width / (0.8 * 64)), (.value.logical.height / (1.76 * 18))]
                    | [min, 12] | max | floor)"')
          home=$(niri msg -j focused-output | jq -r '.name')
          ;;
        umbriel)
          while read -r name size; do
            outputs+=("$name")
            sizes+=("$size")
          done < <(umbriel outputs --json \
            | jq -r 'sort_by(.name)[]
                | select(.enabled and .logical_size.width > 0 and .logical_size.height > 0)
                | "\(.name) \([(.logical_size.width / (0.8 * 64)), (.logical_size.height / (1.76 * 18))]
                    | [min, 12] | max | floor)"')
          home=$(umbriel outputs --json | jq -r 'first(.[] | select(.focused) | .name) // empty')
          ;;
      esac

      # Spawn every window up front, through the compositor so they are its
      # children, not ours. They all open on the focused output, however slowly
      # ghostty starts; placement happens once they exist, so it never depends
      # on start-up timing. Window i is sized for output i and titled
      # "screensaver i" (a fixed --title, which the program can't change),
      # which is how placement finds it.
      for i in "''${!outputs[@]}"; do
        cmd=(
          ${lib.getExe config.programs.ghostty.package}
          --class="$app_id"
          --title="screensaver $i"
          --gtk-single-instance=false
          --background=#000000
          --font-size="''${sizes[$i]}"
          --window-padding-x=0 --window-padding-y=0
          --window-decoration=none
          --confirm-close-surface=false
          --mouse-hide-while-typing=true
          -e ${lib.getExe screensaverRun} "$dir" "$i"
        )
        case "$comp" in
          niri) niri msg action spawn -- "''${cmd[@]}" ;;
          umbriel) umbriel msg spawn "$(sh_quote_cmd "''${cmd[@]}")" ;;
        esac
      done

      # Up to 30 s for all of them to map.
      mapfile -t windows < <(ids)
      for _ in $(seq 300); do
        [ "''${#windows[@]}" -ge "''${#outputs[@]}" ] && break
        sleep 0.1
        mapfile -t windows < <(ids)
      done

      # Move window i to output i, found by its title: each was sized for
      # its own output. A window that is already there gets a no-op move.
      placed=()
      home_id=
      case "$comp" in
        niri)
          for i in "''${!outputs[@]}"; do
            id=$(niri msg -j windows | jq -r --arg a "$app_id" --arg t "screensaver $i" \
              'first(.[] | select(.app_id == $a and .title == $t) | .id) // empty')
            [ -n "$id" ] || continue
            niri msg action move-window-to-monitor --id "$id" "''${outputs[$i]}"
            placed+=("$id")
            [ "''${outputs[$i]}" != "$home" ] || home_id=$id
          done
          # A window moved by --id lands as a new column beside that output's
          # active one, and niri does not scroll the view to it: it sits off to
          # the side, partly off-screen, with the desktop still showing. Focusing
          # each one makes it its workspace's active column and scrolls it into
          # view. Then leave focus on the home output's window, so dismissing
          # lands you back where you were.
          for id in "''${placed[@]}"; do niri msg action focus-window --id "$id"; done
          if [ -n "$home_id" ]; then
            niri msg action focus-window --id "$home_id"
          else
            niri msg action focus-monitor "$home"
          fi
          ;;
        umbriel)
          for i in "''${!outputs[@]}"; do
            id=$(umbriel windows --json | jq -r --arg a "$app_id" --arg t "screensaver $i" \
              'first(.[] | select(.app_id == $a and .title == $t) | .id) // empty')
            [ -n "$id" ] || continue
            ws_idx=$(umbriel workspaces --json | jq -r --arg o "''${outputs[$i]}" \
              'first(.[] | select(.output == $o and .active) | .index) // 1')
            umbriel msg window-focus "$id"
            umbriel msg window-move-to-workspace --index "$ws_idx" --output "''${outputs[$i]}"
            placed+=("$id")
            [ "''${outputs[$i]}" != "$home" ] || home_id=$id
          done
          if [ -n "$home_id" ]; then
            umbriel msg window-focus "$home_id"
          fi
          ;;
      esac

      echo "''${#windows[@]}" > "$dir/count"
    '';
  };
  # herdr-app look, migrated from the herdr TUI's ~/.config/herdr/config.toml.
  #
  # The TUI and the app do not share configuration: the TUI reads
  # ~/.config/herdr/config.toml, the app reads ~/.config/herdr-app/. The TUI
  # config held `onboarding`, a theme NAME and 20 custom colours; only the
  # colours have a counterpart here, and the names differ, so this is a
  # translation rather than a copy. Nothing was dropped silently — the
  # mapping is written out below.
  #
  # Where each app key comes from (app colour names are the ones in
  # ~/.config/herdr-app/herdr.d.ts; writing a TUI name here would be accepted
  # and then do nothing, which is the trap this table exists to avoid):
  #
  #   TUI                 -> app
  #   accent              -> accent
  #   text                -> foreground
  #   subtext0            -> muted
  #   overlay0            -> dim
  #   surface_dim         -> canvas        (behind cards)
  #   surface0            -> surface       (card surface)
  #   surface1            -> raised
  #   active_row_bg       -> selected
  #   selection_bg        -> selection
  #   green/yellow/red    -> done/working/blocked   (agent states)
  #
  # Deliberately NOT carried over:
  #   panel_bg, sidebar_bg   both "reset" in the TUI, meaning "inherit the
  #                          terminal background". The app has no such
  #                          sentinel; leaving `chrome`/`background` unset
  #                          lets the base theme decide, which is closest.
  #   overlay1               #ffffff, same as `text`; the app has no slot
  #                          between foreground and muted, so it would just
  #                          duplicate foreground.
  #   mauve, blue, teal,     TUI accent palette with no app counterpart. The
  #   peach                  app's equivalent is ansi0..ansi15 in a
  #                          themes/<name>.json, which needs all 16 — the TUI
  #                          config only ever had these few, so there is
  #                          nothing faithful to build from.
  #   theme.name = "terminal"  not an app theme (it has graphite/ink/moss/
  #                          paper). The palette is dark, so `graphite` is the
  #                          base and the custom colours sit on top.
  #   onboarding = false     TUI-only flag; the app's welcome screen lives in
  #                          its `frame/`, which Herdr rewrites every start.
  #
  # auto_switch = false becomes appearance = "dark": the app otherwise follows
  # the system's light/dark mode, which is what the TUI was switching off.
  #
  # NOTE: this MERGES into settings.json and owns only the keys below, because
  # the app writes that same file itself — the zoom keybinds and Settings
  # screen both save there, and a read-only home.file symlink would break
  # them. The flip side is that changing the theme in the app's own picker is
  # reverted on the next rebuild, because this file is the source of truth.
  # Change the look HERE, not in the picker.
  herdrAppSettings = {
    appearance = "dark";
    theme = "graphite";
    colors = {
      accent = "#3584e4";
      foreground = "#ffffff";
      muted = "#ffffff";
      dim = "#706b7a";
      canvas = "#1a1a1a";
      surface = "#282828";
      raised = "#323232";
      selected = "#282828";
      selection = "#323232";
      done = "#2ec27e";
      working = "#f5c211";
      blocked = "#c01c28";
    };
  };

  herdrAppSettingsJson = pkgs.writeText "herdr-app-settings.json" (builtins.toJSON herdrAppSettings);

  ############################################################
  # Web apps (Omarchy-style): Chromium `--app=URL` windows
  ############################################################
  # Each entry becomes its own launcher entry (xdg.desktopEntries, in the
  # body below) that opens a chrome-less Chromium window on one site. This
  # replaces Chromium's "Install page as app" PWA shortcuts, which Chromium
  # writes imperatively into ~/.local/share/applications/chrome-<extid>-*.desktop
  # — keyed by a random-looking extension id, with the icon fetched at click
  # time — so they never survived a reinstall. Adding a web app is one line
  # here; the icon is pinned by hash, so nothing is downloaded at runtime.
  #
  # Fields:
  #   name   — launcher label.
  #   url    — public site, opened as-is.
  #   tailnetHost + path — self-hosted site on the tailnet instead of `url`.
  #            The full URL is https://<tailnetHost>.<MagicDNS suffix><path>,
  #            with the suffix read from tailscaled at LAUNCH time. It is not
  #            written down because THIS REPO IS PUBLIC and a tailnet name is
  #            a private identifier for a live network (same reasoning as
  #            wishlist-ts above). The host labels themselves are just
  #            service names.
  #   icon   — a store path. Public icons are pinned-commit raw URLs so the
  #            hash stays valid: homarr-labs/dashboard-icons, or the app's own
  #            repo for the Outpost apps that are public. Private repos can't
  #            be fetched without a token, so their icons are vendored under
  #            assets/webapps/; apps with no icon of their own use a generic
  #            Adwaita one (the desktop icon theme below).
  #   actions — optional right-click shortcuts (name → path on the same host).
  #            They always open a new window (`webapp-launch --new`), since
  #            focusing the open one would drop the action's view.
  #
  # Every entry is also listed in the Mod+Alt+W picker (`webappMenu`), and
  # every launch focuses the app's open window instead of opening a second
  # one (see webappLaunch).
  #
  # Window identity (for niri window rules / launch-or-focus): Chromium names
  # an `--app=URL` window's Wayland app-id
  #     chrome-<host>_<path>-<profile>
  # with '/' (and any other path-illegal char) replaced by '_'. Source:
  # web_app::GenerateApplicationNameFromURL() builds "<host>_<path>", and
  # shell_integration_linux::GetXdgAppIdForWebApp() feeds that through
  # GetShortcutFileName() ("chrome-" + app + "-" + profile dir, illegal chars
  # → '_'). So https://claude.ai/ opens as `chrome-claude.ai__-Default`. The
  # QUERY string is not part of the app-id, but the PATH is — which is why
  # every action below stays on its app's start path (a different path would
  # be a different app-id, i.e. a window that launch-or-focus and window
  # rules would not recognise). The app-id is fixed when the window opens,
  # so navigating inside it (or out to the Outpost login and back) keeps it.
  # Tailnet apps' app-ids contain the tailnet suffix
  # (`chrome-yarr.<tailnet>.ts.net__-Default`), so they can't carry an exact
  # StartupWMClass here; webapp-launch works theirs out at launch time.
  #
  # Do NOT also install any of these with Chromium's "Install page as app":
  # that adds a second, imperative launcher entry with the same name (it
  # happened with Claude) whose windows nothing here recognises.
  webApps = {
    claude = {
      name = "Claude";
      url = "https://claude.ai/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/homarr-labs/dashboard-icons/59f1e9a4108f4f510f41e9588f078631de1e1405/svg/claude-ai.svg";
        hash = "sha256-nmYj6cA0YsUfDPcfJOOL7I5uG5MJI2PmPfWApvCk2+A=";
      };
    };
    gmail = {
      name = "Gmail";
      url = "https://mail.google.com/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/homarr-labs/dashboard-icons/59f1e9a4108f4f510f41e9588f078631de1e1405/svg/gmail.svg";
        hash = "sha256-3rk6+CjZExIr4mLNwHxcq2tWCajoLIhbfYQbc1+uFn4=";
      };
    };
    google-calendar = {
      name = "Google Calendar";
      url = "https://calendar.google.com/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/homarr-labs/dashboard-icons/59f1e9a4108f4f510f41e9588f078631de1e1405/svg/google-calendar.svg";
        hash = "sha256-V+WWbplBZ/GMcplK94aTwcm3o9My1zzLeEBZOVGjlJo=";
      };
    };
    # The white ("-light") octocat: the plain one is black and disappears on
    # Noctalia's dark launcher.
    github = {
      name = "GitHub";
      url = "https://github.com/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/homarr-labs/dashboard-icons/59f1e9a4108f4f510f41e9588f078631de1e1405/svg/github-light.svg";
        hash = "sha256-/z0Yv50GoifM/VVpdLL880T4Mz/lKGOlJcvV5D/eoAQ=";
      };
    };

    # Outpost apps (github.com/sroberts/outpost). Each service is its own
    # tailnet node named after its `tailscale_name`, and every node goes
    # through Outpost's login gateway: the first launch in a window bounces
    # to https://outpost.<tailnet>/login?app=<name> and back, which keeps the
    # window's app-id (fixed at open). Logins live in the Default profile, so
    # signing in once in any window covers the browser and the other apps.
    # Adding one: `tailnetHost` = its tailscale_name, `path = "/"`.
    outpost = {
      name = "Outpost";
      tailnetHost = "outpost";
      path = "/";
      icon = "${pkgs.adwaita-icon-theme}/share/icons/Adwaita/scalable/places/network-server.svg";
    };
    yarr = {
      name = "yarr!";
      tailnetHost = "yarr";
      path = "/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/homarr-labs/dashboard-icons/59f1e9a4108f4f510f41e9588f078631de1e1405/svg/yarr.svg";
        hash = "sha256-TCLbkkxG5XdG1VMxfQqwcpne9Ds0ZMXdrhZ//qSQQqw=";
      };
      actions = {
        Starred = "/?view=starred";
        Triage = "/?view=triage";
        Unread = "/?view=unread";
      };
    };
    tasking = {
      name = "Tasking";
      tailnetHost = "tasking";
      path = "/";
      icon = ./assets/webapps/tasking.png; # private repo, so vendored
    };
    sous = {
      name = "Sous";
      tailnetHost = "sous";
      path = "/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/sroberts/sous/632f60f752b1cf7b67df906de76600893b235a70/web/public/icons/icon.svg";
        hash = "sha256-SfYj5Q/WiIZpNOcCJy2UkHyR1INO8E5pSpmAlHLO76A=";
      };
    };
    domestique = {
      name = "Domestique";
      tailnetHost = "domestique";
      path = "/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/sroberts/domestique/1cd637e61c71ba51af508130ee508792cf54df23/web/public/icons/icon-512.png";
        hash = "sha256-oy4MgUcja++wPDU8PLmL2L9hEVzqO6wcFgOpg9+lFXc=";
      };
    };
    dossier = {
      name = "Dossier";
      tailnetHost = "dossier";
      path = "/";
      icon = "${pkgs.adwaita-icon-theme}/share/icons/Adwaita/scalable/mimetypes/x-office-document.svg";
    };
    soft-serve = {
      name = "Soft Serve";
      tailnetHost = "soft-serve";
      path = "/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/sroberts/soft-serve/fbe263edeb448c1e698e0e7e06e1407bca012742/pkg/web/ui_static/icon-512.png";
        hash = "sha256-VVsEB4eK4BKH6LdZBAN7McgnW6APpC39IuaROSGIdWQ=";
      };
    };
  };

  # Launch arguments for one web app at one path, shared by the desktop
  # entries (xdg.desktopEntries below) and the picker (webappMenu).
  webappArgs =
    app: p:
    if app ? tailnetHost then
      [
        "--tailnet"
        app.tailnetHost
        p
      ]
    else
      [ "https://${lib.head (lib.match "https://([^/]+)/.*" app.url)}${p}" ];
  webappStartPath = app: app.path or (lib.head (lib.match "https://[^/]+(/.*)" app.url));

  # The one launcher every web-app entry, the picker and the Claude bind exec:
  #   webapp-launch [--new] <https-url>
  #   webapp-launch [--new] --tailnet <host> <path>
  # If a window of that app is already open it is focused (launch-or-focus,
  # so repeat presses cycle through several) instead of opening a second one;
  # `--new` always opens a window, which the right-click actions use. The
  # app-id is worked out here from the final URL by the rule in the webApps
  # comment, which is what makes this work for tailnet apps too.
  # It pins `--profile-directory=Default` so the app-id suffix is always
  # "-Default" (and the windows share the main profile's logins and the
  # policy-installed extensions). pkgs.chromium is the same derivation
  # profiles/desktop.nix installs system-wide — one nixpkgs in the closure — so
  # this is not a second Chromium. Errors go to notify-send because it runs
  # from a launcher with no terminal to print to.
  webappLaunch = pkgs.writeShellApplication {
    name = "webapp-launch";
    runtimeInputs = with pkgs; [
      chromium
      tailscale
      jq
      libnotify
      launchOrFocus
      osConfig.programs.niri.package # `--new` spawns through the active compositor
      osConfig.programs.umbriel.package
    ];
    text = ''
      ${compositorDetectFn}
      ${shQuoteCmdFn}

      fail() {
        echo "webapp-launch: $*" >&2
        notify-send --app-name=webapp-launch "Web app failed to open" "$*" || true
        exit 1
      }

      new=0
      if [ "''${1:-}" = "--new" ]; then
        new=1
        shift
      fi

      if [ "''${1:-}" = "--tailnet" ]; then
        [ "$#" -eq 3 ] || fail "usage: webapp-launch [--new] --tailnet <host> <path>"
        host=$2
        path=$3
        # Override for testing or a non-MagicDNS setup.
        suffix="''${WEBAPP_TAILNET:-}"
        if [ -z "$suffix" ]; then
          suffix=$(tailscale status --json 2>/dev/null | jq -r '.MagicDNSSuffix // empty')
        fi
        [ -n "$suffix" ] || fail "could not read the tailnet name from tailscaled — is Tailscale up? (\`tailscale status\`)"
        url="https://$host.$suffix$path"
      else
        [ "$#" -eq 1 ] || fail "usage: webapp-launch [--new] <url> | [--new] --tailnet <host> <path>"
        url=$1
      fi

      cmd=(chromium --profile-directory=Default --app="$url")
      if [ "$new" -eq 1 ]; then
        case "$(active_compositor)" in
          niri) exec niri msg action spawn -- "''${cmd[@]}" ;;
          umbriel) exec umbriel msg spawn "$(sh_quote_cmd "''${cmd[@]}")" ;;
          *) exec "''${cmd[@]}" ;;
        esac
      fi

      # chrome-<host>_<path>-Default: drop the scheme, query and fragment,
      # '/' → '_', then regex-escape it for launch-or-focus's exact match.
      rest=''${url#https://}
      rest=''${rest%%[?#]*}
      app_id="chrome-''${rest%%/*}_$(printf '%s' "/''${rest#*/}" | tr '/' '_')-Default"
      re=$(printf '%s' "$app_id" | sed 's/[][\\.^$*+?(){}|]/\\&/g')
      exec launch-or-focus "^$re$" "''${cmd[@]}"
    '';
  };

  # Mod+Alt+W: every web app in one themed picker (Noctalia's launcher in
  # dmenu mode, as in systemMenu), so the Outpost apps don't each need a
  # keybind. Picking one goes through webapp-launch, so an open app is
  # focused rather than opened twice. The list is fixed at build time from
  # `webApps`, sorted by name.
  webappMenu =
    let
      entries = lib.sort (a: b: lib.toLower a.name < lib.toLower b.name) (lib.attrValues webApps);
      cases = lib.concatMapStrings (app: ''
        ${lib.escapeShellArg app.name}) exec webapp-launch ${lib.escapeShellArgs (webappArgs app (webappStartPath app))} ;;
      '') entries;
    in
    pkgs.writeShellApplication {
      name = "webapp-menu";
      runtimeInputs = [
        config.programs.noctalia.package
        webappLaunch
      ];
      text = ''
        choice=$(printf '%s\n' ${lib.escapeShellArgs (map (a: a.name) entries)} \
          | noctalia dmenu --prompt "Web apps") || exit 0
        case "$choice" in
          ${cases}
          *) exit 0 ;;
        esac
      '';
    };

  # Parakeet model for voxtype dictation (services.voxtype below), fetched
  # reproducibly into the store instead of via `voxtype setup --download` /
  # the HM module's `loadModels`, which download imperatively into ~/.local
  # at service start. Parakeet's model is a directory of files, so each file
  # is a fetchurl pinned to one Hugging Face commit (not `main`, which upstream
  # re-uploads to) and linkFarm assembles the directory voxtype expects.
  # Repo, file names and the int8 choice match voxtype's own
  # `parakeet-tdt-0.6b-v3-int8` catalog entry; the two big files' hashes are
  # the LFS sha256s Hugging Face publishes for that commit.
  #
  # Why Parakeet TDT 0.6b v3 over Whisper: Whisper (small.en) kept returning
  # empty or "♪♪" transcripts for longer and quieter clips, its known
  # hallucination mode; Parakeet is a transducer, so it doesn't invent text
  # over silence, and it adds punctuation and capitalisation itself.
  # Why int8: voxtype-onnx runs it on the CPU (nixpkgs' onnxruntime has no
  # ROCm/MIGraphX provider for the 780M), where the 652 MB int8 encoder is
  # several times faster than the 2.6 GB fp32 one at near-identical accuracy.
  voxtypeParakeetModel =
    let
      rev = "8f23f0c03c8761650bdb5b40aaf3e40d2c15f1ce";
      hf = name: hash: {
        inherit name;
        path = pkgs.fetchurl {
          url = "https://huggingface.co/istupakov/parakeet-tdt-0.6b-v3-onnx/resolve/${rev}/${name}";
          inherit hash;
        };
      };
    in
    pkgs.linkFarm "parakeet-tdt-0.6b-v3-int8" [
      (hf "encoder-model.int8.onnx" "sha256-YTnS+n4bCGCXsnfHFJcl7bq4nMfHrmSyPHQb5AVa/wk=")
      (hf "decoder_joint-model.int8.onnx" "sha256-7qdIPuPRowN12u3I7YPjlgyRsJiBISeg2Z0ciXdmenA=")
      (hf "vocab.txt" "sha256-1YVEZ56kvGrFY9H1Ret9R0vWz6Rn8KbiwdwcfTfjw10=")
      (hf "config.json" "sha256-ZmkDx2uXmMrywhCv1PbNYLCKjb+YAOyNejvA0hSKxGY=")
    ];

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
    text = builtins.readFile ./assets/agent-statusline/statusline.sh;
  };

in
{
  home.username = "sroberts";
  home.homeDirectory = "/home/sroberts";
  home.stateVersion = "26.05";

  ############################################################
  # Noctalia shell
  ############################################################
  imports = [
    inputs.noctalia.homeModules.default
    # niri-nix's home-manager module. niri-flake's NixOS module used to pull
    # its home-manager side in implicitly; niri-nix keeps them separate, so it
    # is imported explicitly here.
    inputs.niri.homeModules.default
    # Umbriel's home-manager module (`programs.umbriel.*`), installed
    # side-by-side with niri.
    inputs.umbriel.homeModules.default
    # Luciole's home-manager module (`programs.luciole.*`), Noctalia's native
    # Wayland file manager (replaces Nautilus).
    inputs.luciole.homeModules.default
    # Prebuilt nix-index database + comma; configured under "Shell +
    # integrations" below (programs.nix-index / programs.nix-index-database).
    inputs.nix-index-database.homeModules.default
    # Hermes Agent's own module; programs.hermes-agent below.
    inputs.hermes-agent.homeManagerModules.default
  ];

  # Hermes Agent (Nous Research): the `hermes` CLI on PATH, plus Hermes
  # Desktop (`desktop.enable`), the Electron app, with a launcher entry. The
  # desktop app is a passthru of `package`, so it runs the same Nix-built
  # Hermes runtime (including the override below) and downloads nothing on
  # first start. services.hermes-agent (a gateway daemon that keeps running
  # after logout) is left off. It needs model credentials and linger, so it
  # stays off until there is a reason to run it. Setup (`hermes setup`, API keys) is runtime
  # state in ~/.hermes and is listed in ~/TODO.md.
  #
  # The package override works around a nixpkgs skew. Hermes autopatchelfs
  # the prebuilt tools it bundles (node, pnpm, ripgrep, ffmpeg) with a
  # patchelf that carries an extra upstream patch (NixOS/patchelf commit
  # 59acc3d). That patch was written against patchelf 0.19.2, which is what
  # Hermes' own lock has. Our nixpkgs has `patchelf` at 0.15.2, so the patch
  # fails to apply and the whole package fails to build.
  # `patchelfUnstable` (0.19.2-unstable-2026-10-20) already contains that
  # commit. So this re-imports Hermes' pm-packages.nix with patchelfUnstable,
  # and makes its `overrideAttrs` a no-op so the patch is not applied twice.
  # Drop the override once Hermes builds with plain `inputs.hermes-agent`
  # (check: `nix build .#nixosConfigurations.<host>.config.system.build.toplevel`
  # without it).
  programs.hermes-agent = {
    enable = true;
    desktop.enable = true;
    package = inputs.hermes-agent.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
      pmPackages = lib.filterAttrs (_: lib.isDerivation) (
        pkgs.callPackage "${inputs.hermes-agent}/nix/pm-packages.nix" {
          patchelf = pkgs.patchelfUnstable // {
            overrideAttrs = _: pkgs.patchelfUnstable;
          };
        }
      );
    };
  };

  # Hermes' model: qwen3.6:35b-a3b on the local Ollama (profiles/desktop.nix
  # pulls it, and gemma4:26b-a4b as the alternative; swap `default` to try
  # it). Hermes has no separate local-Ollama provider; `custom` with
  # Ollama's OpenAI-compatible /v1 endpoint and no key is upstream's way.
  #
  # services.hermes-agent.enable is here only so these settings reach
  # ~/.hermes/config.yaml. With gateway.enable and backend.mode at their
  # defaults (off, "none") it runs no daemon, just an activation step that
  # deep-merges `settings` into config.yaml. The cost is managed mode: Hermes
  # then refuses every runtime config write (`hermes config set`, saving a
  # `hermes model` pick, the desktop settings panes) and names the rebuild
  # instead. Config changes go here.
  #
  # context_length caps the num_ctx Hermes sends to Ollama on each request.
  # Uncapped, Hermes would ask for the model's full 256K window, and the KV
  # cache for that on top of a ~20 GB model is more memory than an agent
  # session needs to hold. 131072 is twice Hermes' 64K minimum for tool use.
  services.hermes-agent = {
    enable = true;
    settings.model = {
      provider = "custom";
      base_url = "http://localhost:11434/v1";
      default = "qwen3.6:35b-a3b";
      context_length = 131072;
    };
  };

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
        started = "${idleTimeouts}/bin/idle-timeouts";
        battery_charging = "${idleTimeouts}/bin/idle-timeouts";
        battery_discharging = "${idleTimeouts}/bin/idle-timeouts";
        battery_plugged = "${idleTimeouts}/bin/idle-timeouts";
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
          command = "${screensaver}/bin/screensaver";
          resume_command = "${screensaver}/bin/screensaver --stop";
          enabled = true;
        };
        hibernate = {
          timeout = 900;
          command = "${suspendUnlessOnAc}/bin/suspend-unless-on-ac";
          enabled = true;
        };
      };
    };
  };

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
    # Screensaver windows (screensaverAppId in the let block) open
    # fullscreen and focused; the launcher then moves one to each output.
    window-rule = [
      {
        match._props.app-id._raw = ''r#"^dev\.sjr\.screensaver$"#'';
        open-fullscreen = true;
        open-focused = true;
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
      # actions in one fuzzy list. See systemMenu in the let block.
      "Mod+Alt+Space" = {
        _props.hotkey-overlay-title = "System Menu";
        spawn = "${systemMenu}/bin/system-menu";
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
      # presses — otherwise start it. See `launchOrFocus` in the let block.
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
          "${launchOrFocus}/bin/launch-or-focus"
          "^chromium(-browser)?$"
          "chromium"
        ];
      };
      "Mod+Shift+O" = {
        _props.hotkey-overlay-title = "Obsidian";
        spawn = [
          "${launchOrFocus}/bin/launch-or-focus"
          "^(md\\.obsidian\\.)?obsidian$"
          "obsidian"
        ];
      };
      "Mod+Shift+S" = {
        _props.hotkey-overlay-title = "Slack";
        spawn = [
          "${launchOrFocus}/bin/launch-or-focus"
          "^slack$"
          "slack"
        ];
      };
      "Mod+Shift+G" = {
        _props.hotkey-overlay-title = "Signal";
        spawn = [
          "${launchOrFocus}/bin/launch-or-focus"
          "^signal(-desktop)?$"
          "signal-desktop"
        ];
      };
      "Mod+Shift+M" = {
        _props.hotkey-overlay-title = "Spotify";
        spawn = [
          "${launchOrFocus}/bin/launch-or-focus"
          "^spotify$"
          "spotify"
        ];
      };
      "Mod+Shift+N" = {
        _props.hotkey-overlay-title = "Files (Luciole)";
        spawn = [
          "${launchOrFocus}/bin/launch-or-focus"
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
          "${launchOrFocus}/bin/launch-or-focus"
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
          "${lib.getExe webappLaunch}"
          "https://claude.ai/"
        ];
      };
      "Mod+Alt+W" = {
        _props.hotkey-overlay-title = "Web Apps";
        spawn = "${lib.getExe webappMenu}";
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

      # Previous workspace toggle
      "Mod+Tab".focus-workspace-previous = [ ];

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

      # Colour picker: click any pixel, its #rrggbb lands on the clipboard
      # and a notification shows hex + rgb(). Escape cancels silently. See
      # pickColor in the let block. Absolute store path so the bind doesn't
      # depend on niri's spawn PATH.
      "Mod+Alt+C" = {
        _props.hotkey-overlay-title = "Colour Picker";
        spawn = "${pickColor}/bin/pick-color";
      };

      # Dictation has no niri bind: it is hold-Right-Ctrl, read by voxtype's
      # own evdev listener (services.voxtype below). niri binds fire on key
      # PRESS only and can't bind a bare modifier, so they can't do
      # push-to-talk.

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
      # the keepawake script in the let block for why this is not Noctalia's
      # caffeine. Absolute store path so the bind never depends on niri's PATH.
      "Mod+Alt+I" = {
        _props.hotkey-overlay-title = "Toggle Keep-Awake";
        spawn = [
          "${keepawake}/bin/keepawake"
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
          action = "spawn ${keybindsMenu}/bin/keybinds-menu";
          repeat = false;
        };
        "Mod+Alt+Space" = {
          action = "spawn ${systemMenu}/bin/system-menu";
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
          action = "spawn ${launchOrFocus}/bin/launch-or-focus '^chromium(-browser)?$' chromium";
          repeat = false;
        };
        "Mod+Shift+O" = {
          action = "spawn ${launchOrFocus}/bin/launch-or-focus '^(md\\.obsidian\\.)?obsidian$' obsidian";
          repeat = false;
        };
        "Mod+Shift+S" = {
          action = "spawn ${launchOrFocus}/bin/launch-or-focus '^slack$' slack";
          repeat = false;
        };
        "Mod+Shift+G" = {
          action = "spawn ${launchOrFocus}/bin/launch-or-focus '^signal(-desktop)?$' signal-desktop";
          repeat = false;
        };
        "Mod+Shift+M" = {
          action = "spawn ${launchOrFocus}/bin/launch-or-focus '^spotify$' spotify";
          repeat = false;
        };
        "Mod+Shift+N" = {
          action = "spawn ${launchOrFocus}/bin/launch-or-focus '^dev\\.noctalia\\.luciole$' luciole";
          repeat = false;
        };
        "Mod+Shift+A" = {
          action = "spawn ${launchOrFocus}/bin/launch-or-focus '^(hermes|com\\.nousresearch\\.hermes)$' hermes-desktop";
          repeat = false;
        };

        # Web apps
        "Mod+Shift+C" = {
          action = "spawn ${lib.getExe webappLaunch} 'https://claude.ai/'";
          repeat = false;
        };
        "Mod+Alt+W" = {
          action = "spawn ${lib.getExe webappMenu}";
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
          action = "spawn ${pickColor}/bin/pick-color";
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
          action = "spawn ${keepawake}/bin/keepawake --toggle";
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

  # Local voice dictation — voxtype (the tool behind Omarchy's Super+Ctrl+X
  # dictation), via home-manager's own services.voxtype module. Fully
  # offline: NVIDIA Parakeet runs in-process on ONNX Runtime against the
  # store-pinned model in the `let` above; no audio or text leaves the machine.
  #
  # Pieces:
  #   - package: nixpkgs' voxtype-onnx (cached on cache.nixos.org), the build
  #     with the Parakeet engine. voxtype-vulkan is Whisper-only ("rebuild
  #     with --features parakeet"); Parakeet runs on the CPU here, which is
  #     fast enough for the int8 model.
  #   - The daemon runs as a systemd user unit on graphical-session.target and
  #     keeps the model loaded, so a toggle only pays transcription time.
  #   - Push-to-talk on RIGHT CTRL: hold to record, release to transcribe
  #     and type. Same key OpenWhispr used before it was removed. Audio is
  #     captured in memory (no temp wav), and max_duration_secs caps a stuck
  #     key: at the cap it stops and transcribes what it has.
  #   - Output goes through wtype, which uses zwp_virtual_keyboard_v1 —
  #     niri implements it (verified in the niri binary). If typing fails
  #     the text lands on the clipboard instead, with a notification.
  #     dotool/ydotool are deliberately left out of driver_order: they need
  #     /dev/uinput access (input group or a root daemon) for no gain here.
  #   - The key is read by voxtype's built-in evdev listener, not a niri
  #     bind. niri binds fire on key PRESS only (no release event, so no
  #     hold-to-talk), and niri can't bind a bare modifier key. evdev needs the
  #     `input` group (users.users.sroberts in profiles/desktop.nix). That
  #     means any process of ours could read raw keyboard events — the same
  #     trade-off OpenWhispr's listener already made.
  #   - Right Ctrl is still an ordinary modifier, so Right-Ctrl+<key> shortcuts
  #     also start a recording. Released quickly with no speech, it produces
  #     no text; on_no_speech is off so those taps don't post a notification.
  services.voxtype = {
    enable = true;
    package = pkgs.voxtype-onnx;
    settings = {
      # The daemon publishes idle/recording/transcribing here under
      # $XDG_RUNTIME_DIR/voxtype (`voxtype status`, `voxtype record …`).
      state_file = "auto";
      hotkey = {
        enabled = true;
        # evdev key name (linux/input-event-codes.h KEY_RIGHTCTRL).
        key = "RIGHTCTRL";
        mode = "push_to_talk";
      };
      audio = {
        # "default" is the ALSA default, which PipeWire's ALSA plugin
        # (services.pipewire.alsa.enable) routes to the default source.
        device = "default";
        sample_rate = 16000;
        # 5 min, up from voxtype's 60 s so long dictation isn't clipped, but
        # still bounded if the toggle is forgotten.
        max_duration_secs = 300;
      };
      engine = "parakeet";
      parakeet = {
        model = "${voxtypeParakeetModel}";
        # TDT (not CTC) matches the files above; explicit rather than
        # relying on voxtype's directory sniffing.
        model_type = "tdt";
        # Keep the model resident so a press only pays transcription time.
        on_demand_loading = false;
      };
      # voxtype's own overlay is off: the gabedunn/voxtype Noctalia plugin
      # draws it instead (plugin_settings in programs.noctalia). The plugin
      # README asks for exactly this, and voxtype's built-in one gave up at
      # every start ("OSD child exited 3 times within 5s").
      osd.enabled = false;
      output = {
        mode = "type";
        driver_order = [
          "wtype"
          "clipboard"
        ];
        fallback_to_clipboard = true;
        notification = {
          # "Recording Started" when listening begins, the transcript when
          # it's done; the Noctalia plugin's overlay shows a live level meter.
          on_recording_start = true;
          on_recording_stop = false;
          on_transcription = true;
          on_no_speech = false;
        };
      };
    };
  };

  # tally's background agent, declared here instead of via `tally
  # install-agent` (which writes the same unit imperatively into
  # ~/.config/systemd/user/). Mirrors that unit: `tally serve`, restart 2 s
  # after any exit. `--remote` also serves paired vibepad phones on :47824
  # (pair with `tally pair`); `--web` serves the browser pad over HTTPS on
  # :47825 at this machine's MagicDNS name, with a certificate from
  # `tailscale cert` (sign in with `tally web`). The firewall openings and
  # the Tailscale operator setting the certificate needs are in
  # profiles/desktop.nix and profiles/base.nix.
  systemd.user.services.tally = {
    Unit.Description = "tally: herdr agent status for the vibepads";
    Service = {
      ExecStart = "${tally}/bin/tally serve --remote --web";
      Restart = "always";
      RestartSec = 2;
    };
    Install.WantedBy = [ "default.target" ];
  };

  # Default terminal for tools that consult $TERMINAL (lazygit edit, fzf,
  # xdg-terminal-exec helpers, etc.).
  home.sessionVariables.TERMINAL = "ghostty";

  ############################################################
  # CLI / TUI tools
  ############################################################
  home.packages = with pkgs; [
    # From the bootstrap script
    neovim
    typst
    yara-x # binary is `yr`
    gum
    crush # charmbracelet/crush

    # keepawake (let block) — `keepawake <cmd…>` holds off sleep and
    # lid-close suspend while a long job runs, without blocking the lock.
    keepawake

    # wishlist — SSH directory TUI. Two entry points on purpose:
    #   wishlist     plain; lists ~/.ssh/config only.
    #   wishlist-ts  adds Tailscale discovery (the wrapper in the let block).
    #
    # NOTE: no wishlist config file is shipped, and that is load-bearing.
    # wishlist uses the FIRST config that parses. The real order, from
    # userConfigPaths in cmd/wishlist/main.go (v0.15.2) — NOT the README,
    # which is wrong about this:
    #   .wishlist/config.yaml, .wishlist/config.yml, .wishlist/config,
    #   $XDG_CONFIG_HOME/wishlist.yaml, .../wishlist.yml, .../wishlist,
    #   ~/.ssh/config, /etc/ssh/ssh_config
    # Writing any of the first six would therefore SHADOW ~/.ssh/config
    # entirely and silently drop the hosts defined there. Leaving them absent
    # is what makes ssh config + discovered tailnet nodes appear together.
    #
    # Two traps in that list, both hit for real:
    #   - the last three are under ~/.config and the sixth is EXTENSIONLESS,
    #     so ~/.config/wishlist is a config candidate, not a free namespace.
    #   - getConfig falls through only on os.ErrNotExist. Any other error
    #     (EISDIR, EACCES) aborts instead of trying the next candidate, so a
    #     bad entry here does not degrade gracefully — it breaks wishlist.
    wishlist
    wishlistTailscale
    wishlistTailscaleSetup
    # On PATH too (the desktop entries call it by store path) so binds,
    # launch-or-focus and the shell can open a web app the same way.
    webappLaunch
    glow
    gh
    railway
    lazydocker
    btop
    fastfetch
    figlet # ASCII-art banners: `figlet NixOS`
    jq
    fd
    ripgrep # crush prefers `rg` for greps; unfound falls back to slower search
    mosh

    # C/C++ toolchain basics. `pkgs.gcc` resolves to the current nixpkgs
    # default (gcc-wrapper around gcc 14.x at time of writing); pin to
    # e.g. `gcc13`/`gcc14` if a project needs a specific ABI. `gnumake`
    # is the canonical `make` — most upstream Makefiles assume it.
    gcc
    gnumake

    # q-text-as-data is packaged in nixpkgs, so we pull it in here instead of
    # via pipx. JFryy/qq is built from source in the `let` above.
    q-text-as-data
    qq
    # pipx itself is still NOT installed via Nix: build-time deps in current
    # nixos-unstable (black, black[extras], nox) cycle through transient
    # failures. Install pipx + jsongrep (not in nixpkgs) manually post-boot
    # (mise provides python):
    #   pip install --user pipx
    #   pipx ensurepath
    #   pipx install jsongrep

    # Wayland / niri ergonomics
    wl-clipboard
    # macOS-style aliases for wl-copy / wl-paste so muscle memory works:
    # `echo foo | pbcopy`, `pbpaste`. pbcopy is a bare wl-copy symlink;
    # pbpaste is a wrapper that adds `--no-newline` to match macOS pbpaste
    # — wl-paste's default appends a \n, which doubles up when the copied
    # content already ends with one (e.g. anything piped from `echo`).
    (writeShellScriptBin "pbcopy" ''exec ${wl-clipboard}/bin/wl-copy "$@"'')
    (writeShellScriptBin "pbpaste" ''exec ${wl-clipboard}/bin/wl-paste --no-newline "$@"'')
    brightnessctl
    playerctl
    # Also on Mod+Shift+C; on PATH too so `pick-color` works from a shell
    # (it prints the hex on stdout as well as copying it).
    pickColor
    # Umbriel searchable keybind cheatsheet (Mod+Shift+/ and system-menu);
    # on PATH too so `keybinds-menu` can be invoked from a shell.
    keybindsMenu
    # Region picker for the screen recorder's `region` source
    # (Super+Alt+Shift+R). The noctalia/screen_recorder plugin shells out to
    # `slurp` on PATH.
    slurp
    cava
    xwayland-satellite

    # Provides `gsettings` for Noctalia v5's builtin gtk/apply.sh hook to push
    # gtk-theme (adw-gtk3 / adw-gtk3-dark) into org.gnome.desktop.interface.
    glib

    # AI CLIs — Option B (hourly-updated flake). For Option A, delete the next
    # binding and add `claude-code` to this list instead.
    #
    # Wrapped so a bare `claude` (no args) starts with Remote Control enabled —
    # this is a PATH-level wrapper, not a shell alias, so it also covers
    # non-interactive starts (niri/launcher spawns, scripts), which an alias
    # misses. The flag is added ONLY when there are no args: `--remote-control`
    # takes an optional [name], so prepending it unconditionally would make
    # `claude update` / `claude -p …` / `claude --resume` misparse their first
    # arg as the session name. Any invocation with args passes straight through.
    (
      let
        claudePkg = inputs.claude-code-nix.packages.${pkgs.stdenv.hostPlatform.system}.claude-code;
        claudeWrapper = writeShellScript "claude-remote-control" ''
          if [ "$#" -eq 0 ]; then
            exec ${claudePkg}/bin/claude --remote-control
          fi
          exec ${claudePkg}/bin/claude "$@"
        '';
      in
      symlinkJoin {
        name = "claude-code-remote-control";
        paths = [ claudePkg ];
        postBuild = ''
          rm "$out/bin/claude"
          ln -s ${claudeWrapper} "$out/bin/claude"
        '';
      }
    )

    # Google Antigravity CLI (`agy`), the TUI agent client. From nixpkgs
    # rather than the upstream `curl … | bash` installer, which drops an
    # unpinned binary in ~/.local/bin.
    antigravity-cli

    # Shared status line for Claude Code + Antigravity CLI (`agent-statusline`,
    # wired into both CLIs' settings.json by home.activation.agentStatusline).
    agentStatusline

    # ogulcancelik/herdr — terminal workspace manager for AI coding agents
    # (panes, sessions that survive detach). Tag-pinned in flake.nix to
    # match the herdr server version; bump by editing the tag there.
    inputs.herdr.packages.${pkgs.stdenv.hostPlatform.system}.default

    # herdr.dev desktop app + its agent server. Separate programs from the
    # TUI above; see the long note in the let block for why these are
    # prebuilt and how self-update is kept switched off.
    herdr-app
    herdr-core

    # sroberts/tally — vibepad daemon for herdr; built from source in the
    # `let` above. Runs via systemd.user.services.tally below.
    tally

    # Update tooling (see os-update / os-diff in the let block; nh itself is
    # programs.nh in profiles/base.nix). On PATH as well as in the scripts'
    # runtimeInputs so they work by hand too:
    #   nom build .#…          readable build progress (nix-output-monitor)
    #   nvd diff OLD NEW       package-level diff of two system closures
    nix-output-monitor
    nvd
    osUpdate
    osDiff
  ];

  ############################################################
  # Shell + integrations (replaces the script's ~/.zshrc edits)
  ############################################################
  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    shellAliases = {
      ls = "eza";
      ll = "eza -l";
      la = "eza -la";
      tree = "eza --tree";
      cat = "bat";
    };
    # Append ~/.local/bin to PATH for imperatively-installed user binaries:
    # pipx drops console scripts here (see pipx note in home.packages above),
    # and `claude update` maintains its own native install at
    # ~/.local/bin/claude. Appended (not prepended via home.sessionPath) so
    # the Nix-managed claude-code from the flake input still wins on PATH;
    # ~/.local/bin/claude exists but is shadowed, which silences `claude
    # update`'s PATH warning without changing which binary actually runs.
    # In initExtra (interactive-shell .zshrc) because Ghostty (and most
    # terminal emulators) launch zsh as a non-login interactive shell, so
    # .zprofile never sources; .zshrc does. `typeset -U path` dedupes if a
    # parent shell already appended it.
    initContent = lib.mkMerge [
      ''
        typeset -U path
        path+=("$HOME/.local/bin")
      ''

      # direnv's hook, pinned AFTER mise's `activate` (default order 1000) —
      # see programs.direnv below for why the order is load-bearing. Owned
      # here instead of via programs.direnv.enableZshIntegration, whose line
      # sits at the same default priority as mise's, so which came first was
      # an accident of module order rather than something the config said.
      (lib.mkAfter ''
        eval "$(${lib.getExe config.programs.direnv.package} hook zsh)"
      '')
    ];
  };

  # nix-index + comma, backed by nix-index-database's prebuilt index (the
  # module imported above sets programs.nix-index.package to a nix-locate
  # wrapped around the pinned database, and symlinks that database into
  # ~/.cache/nix-index/files for anything that reads the default location).
  #
  #   - zsh integration installs a command_not_found_handler, so typing a
  #     command that isn't installed prints which nixpkgs attribute(s)
  #     provide it instead of a bare "command not found". This is the only
  #     handler: NixOS's own programs.command-not-found is disabled in
  #     profiles/base.nix (it reads a channel-built programs.sqlite that a
  #     flake system doesn't have).
  #   - comma: `, cowsay hi` looks the binary up in the index and runs it via
  #     `nix shell` without installing anything. The module's wrapper bakes
  #     the database in; don't also add `comma` or `nix-index` to
  #     home.packages, or they collide with these wrappers.
  #
  # The index is as fresh as the flake.lock pin — `nix flake update
  # nix-index-database` pulls upstream's latest weekly build.
  programs.nix-index = {
    enable = true;
    enableZshIntegration = true;
  };
  programs.nix-index-database.comma.enable = true;

  programs.zoxide = {
    enable = true;
    enableZshIntegration = true;
    options = [ "--cmd cd" ]; # cd -> zoxide, matching the script
  };

  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
  };

  programs.eza = {
    enable = true;
    enableZshIntegration = true;
  };

  # bat — syntax-highlighted `cat` (see shellAliases above).
  #
  # Noctalia owns the palette via its community `bat` template (enabled in
  # community_ids above): the template writes
  # ~/.config/bat/themes/noctalia.tmTheme from the current Material palette,
  # then apply.sh appends `--theme=noctalia` to ~/.config/bat/config and runs
  # `bat cache --build` so the theme registers.
  #
  # That in-place edit requires a writable config. Not setting
  # `programs.bat.config` here is NOT sufficient to get one: enabling
  # programs.ghostty flips its `installBatSyntax` (which defaults to
  # `package != null`), and that sets `programs.bat.config.map-syntax`
  # behind our back — home-manager's bat module materializes bat/config
  # whenever `config != {}`, so the file became a read-only store symlink
  # anyway. apply.sh opens with `touch "$config_file"` under
  # `set -euo pipefail`, which fails on it and aborts the whole script.
  #
  # So force the option set empty to free the path, and re-add ghostty's
  # map-syntax line in the writable seed below. mkForce only clears
  # `config`; `programs.bat.syntaxes.ghostty` still installs
  # bat/syntaxes/ghostty.sublime-syntax (a separate file, no collision) and
  # the module's batCache hook still runs, so ghostty-config highlighting is
  # preserved.
  programs.bat.enable = true;
  programs.bat.config = lib.mkForce { };

  # starship — prompt. Noctalia owns the palette now (issue #62). The
  # `starship` builtin template writes ~/.cache/noctalia/starship-palette.toml
  # and its apply.sh injects a `[palettes.noctalia]` block into
  # ~/.config/starship.toml between markers. That in-place edit REQUIRES a
  # writable config, so — unlike ghostty — we can't let home-manager own
  # starship.toml as a read-only store symlink (settings must be empty or HM
  # writes the file and Noctalia clobbers it). Instead we keep programs.starship
  # enabled only for the shell init and seed a writable base config in
  # home.activation.starshipConfigSeed below.
  #
  # Module styles reference Noctalia's palette color NAMES, which are
  # Catppuccin-compatible (text/subtext/overlay/…) — NOT the old
  # accent/dim/faint/bright/fg. Remap under m3-monochrome (all grayscale):
  #   accent/git_status → subtext1   bright/root → text
  #   fg/directory      → text       dim  → overlay1   faint → overlay0
  # The [palettes.noctalia] table itself is deliberately NOT defined here —
  # Noctalia injects it; defining it too would make a duplicate TOML table.
  programs.starship.enable = true;

  # ghostty — primary terminal (see niri binds + home.sessionVariables.TERMINAL).
  # Noctalia owns the theme now (issue #62): the `ghostty` builtin template
  # renders the colors to ~/.config/ghostty/themes/noctalia, and its apply.sh
  # no-ops on THIS config the moment it sees `theme = noctalia` already set —
  # so our read-only home-manager symlink is never materialized/clobbered
  # (that clobber is exactly what broke the first v5 rebuild). Under
  # theme.wallpaper_scheme = "m3-monochrome" the generated palette stays
  # grayscale, matching the zellij/nvim mono aesthetic. font stays declarative.
  programs.ghostty = {
    enable = true;
    settings = {
      theme = "noctalia";
      font-family = "JetBrainsMono Nerd Font";
      font-size = 11;
    };
  };

  # lazygit — git TUI. Colors take YAML list form: [hex, "bold"] etc.
  # nerdFontsVersion = "3" to match the JetBrainsMono Nerd Font shipped
  # in profiles/desktop.nix.
  programs.lazygit = {
    enable = true;
    settings = {
      gui = {
        nerdFontsVersion = "3";
        theme = {
          activeBorderColor = [
            "#cccccc"
            "bold"
          ];
          inactiveBorderColor = [ "#3c3c3c" ];
          searchingActiveBorderColor = [
            "#dddddd"
            "bold"
          ];
          selectedLineBgColor = [ "#191919" ];
          optionsTextColor = [ "#aaaaaa" ];
          cherryPickedCommitBgColor = [ "#3c3c3c" ];
          cherryPickedCommitFgColor = [ "#cccccc" ];
          markedBaseCommitBgColor = [ "#3c3c3c" ];
          markedBaseCommitFgColor = [ "#cccccc" ];
          unstagedChangesColor = [ "#dddddd" ];
          defaultFgColor = [ "#aaaaaa" ];
        };
      };
    };
  };

  # zellij — terminal multiplexer. Noctalia owns the palette via its community
  # `zellij` template (enabled in community_ids above), which renders
  # ~/.config/zellij/themes/noctalia.kdl from the live palette. The theme it
  # declares inside that file is named `noctalia`, which is what `theme` below
  # selects.
  #
  # This template needs no writable-config workaround (unlike bat/starship):
  # it only writes a NEW file under themes/, has no apply.sh, and its one
  # post_hook — `touch config.kdl`, to nudge zellij's auto-reload — is
  # commented out upstream. So home-manager can keep owning config.kdl as a
  # read-only store symlink without colliding.
  #
  # This replaces a hardcoded `noctalia-mono` theme that was pinned to the
  # m3-monochrome greys and no longer matched anything once the palette went
  # back to wallpaper-derived.
  #
  # enableZshIntegration is intentionally OFF — upstream's hook auto-attaches
  # on every new shell, which is too invasive. Invoke `zellij` manually.
  programs.zellij = {
    enable = true;
    settings = {
      theme = "noctalia";
      default_layout = "compact";
    };
  };

  # mise for per-project runtime pins (python/node/go)
  #
  # nix-ld (in profiles/desktop.nix) is what makes mise's pre-built binaries
  # runnable on NixOS at all — without it the linker path under /lib64
  # 404s and nothing launches. The settings below tune *which* pre-built
  # binaries mise reaches for.
  #
  # python.compile / node.compile = false force mise to use the precompiled
  # binaries (python-build-standalone for python; nodejs.org tarballs for
  # node) rather than building from source via python-build / node-build.
  # Compiling needs a full build toolchain on PATH (gcc, make, openssl-dev,
  # bzip2-dev, readline-dev, sqlite-dev, …) — exactly the FHS-shaped pile of
  # dev libs NixOS doesn't make convenient. Both also default to "try
  # precompiled, fall back to compile" and the fallback path is silent;
  # pinning to `false` turns it into a loud failure instead of a 5-minute
  # source build that ends in `make: command not found`. go is precompiled
  # only — no equivalent knob — and nix-ld alone covers it at runtime.
  programs.mise = {
    enable = true;
    enableZshIntegration = true;
    globalConfig = {
      tools = {
        python = "latest";
        node = "lts";
        pnpm = "latest";
        go = "latest";
      };
      settings = {
        python.compile = false;
        node.compile = false;
      };
    };
  };

  # direnv + nix-direnv — per-project Nix dev shells, loaded on `cd`.
  #
  # A project with a flake.nix devShell and an `.envrc` containing `use flake`
  # gets that shell's tools + env on entry and drops them on exit. Scaffold one
  # with `nix flake init -t ~/nixos-setup#<python|node|rust|go>` (the
  # `templates` output in flake.nix). nix-direnv replaces direnv's built-in
  # `use flake` with a cached one: the evaluated env is kept in .direnv/ and
  # GC-rooted, so re-entering is instant and `nix-collect-garbage` doesn't
  # pull the shell out from under an open project. (.direnv/ is already in
  # the restic excludes in profiles/desktop.nix.)
  #
  # Coexistence with mise (above) — both hook zsh's prompt and both edit PATH,
  # so the split is by intent: mise owns the *global* default toolchains
  # (python/node/go everywhere), direnv owns *per-project* Nix shells. Inside
  # a direnv-loaded project the devShell's python/node/go must win over
  # mise's, and that rests on two things:
  #   1. mise's `activate_aggressive` stays at its default (false), so mise
  #      leaves PATH entries added after its activation ahead of its own tool
  #      dirs instead of re-prepending itself. Leave it alone or devShells get
  #      silently shadowed.
  #   2. direnv's precmd hook runs AFTER mise's on every prompt (mise's docs:
  #      a prompt hook that runs after mise's decides the final order). That
  #      is why the hook line lives in programs.zsh.initContent under
  #      lib.mkAfter rather than enableZshIntegration — see above.
  # Don't also put a mise.toml in a
  # direnv project — two tools managing one directory's toolchain is
  # ambiguous by construction. (`programs.direnv.mise.enable` — the reverse
  # wiring, `use mise` inside .envrc — is deliberately off for the same
  # reason.)
  #
  # Quieter prompt: direnv normally prints every exported var name on each
  # load ("direnv: export +AR +AS +CC …" — dozens for a Nix shell).
  # hide_env_diff drops that list but keeps the one-line "loading" notice, so
  # it's still obvious when an env changed. warn_timeout raises the "taking a
  # while" nag from 5s to 30s, since the FIRST load of a flake shell
  # legitimately builds/fetches; cached loads are instant regardless. State is
  # surfaced in the prompt by starship's direnv module instead (enabled in
  # the starshipConfigSeed below).
  #
  # enableGitIntegration (off by default in home-manager) adds `.direnv/` to
  # programs.git's global ignores, so a project scaffolded without a template
  # .gitignore never commits the cache either.
  programs.direnv = {
    enable = true;
    # The zsh hook is added by hand in programs.zsh.initContent (ordered
    # after mise); letting the module add it too would hook twice.
    enableZshIntegration = false;
    enableGitIntegration = true;
    nix-direnv.enable = true;
    config.global = {
      hide_env_diff = true;
      warn_timeout = "30s";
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

  # The global gitignore used to be a hand-written file. Its one pattern now
  # lives in programs.git.ignores above. force = true lets the first switch
  # replace that unmanaged file instead of aborting with "would be clobbered".
  # Nothing is lost: the file only ever held that one pattern.
  xdg.configFile."git/ignore".force = true;

  programs.git = {
    enable = true;
    # Global gitignore (~/.config/git/ignore). Once anything sets git ignores
    # (programs.direnv's enableGitIntegration adds `.direnv/`), home-manager
    # owns this file, so every global pattern has to be declared here.
    # Claude Code's per-user, per-repo permission overrides must never be
    # committed. This was a hand-written ~/.config/git/ignore before.
    ignores = [ "**/.claude/settings.local.json" ];
    settings = {
      user = {
        name = "Scott J Roberts";
        # GitHub's "no-reply" form for this account (numeric user ID +
        # username). Lets the repo go public without putting the real
        # email in future commits' diffs / Author lines, while still
        # being correctly attributed on GitHub.
        email = "44774+sroberts@users.noreply.github.com";
      };
      # Delegate GitHub HTTPS auth to gh so git push uses the token gh stores
      # in the system keyring. Declared here because home-manager renders
      # ~/.config/git/config as a read-only store symlink — `gh auth setup-git`
      # can't write into it at runtime.
      credential."https://github.com".helper = "!gh auth git-credential";
      credential."https://gist.github.com".helper = "!gh auth git-credential";
    };
  };

  programs.home-manager.enable = true;

  ############################################################
  # Activation hooks — the imperative bits Nix can't declare
  ############################################################

  # LazyVim starter — clone once, leave existing config alone
  home.activation.lazyvimStarter = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      if [ ! -e "$HOME/.config/nvim" ]; then
        ${pkgs.git}/bin/git clone --depth=1 https://github.com/LazyVim/starter "$HOME/.config/nvim"
        rm -rf "$HOME/.config/nvim/.git"
      fi
    '';
  };

  # Materialize mise-managed tools at rebuild time, not lazily on first
  # shell. `programs.mise.globalConfig.tools` (above) only writes the TOML;
  # the actual download happens on `mise install` or when a shell with the
  # activate hook touches a directory whose config references the tool.
  # That's why `which go` could 404 right after a rebuild even though the
  # eval line is in ~/.zshrc — go hadn't been installed yet. Running
  # `mise install` here makes the rebuild authoritative for what's on disk.
  #
  # The pipe to systemd-cat sends both stdout and stderr into the journal
  # under the `mise-install` identifier — `journalctl -t mise-install`
  # surfaces any failure that `|| true` would otherwise swallow. Kept
  # non-fatal so a transient network hiccup can't block the rebuild;
  # mise will retry on next switch or shell.
  home.activation.miseInstall = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      ${pkgs.mise}/bin/mise install --yes 2>&1 \
        | ${pkgs.systemd}/bin/systemd-cat -t mise-install -p info \
        || true
    '';
  };

  # CyberChef — no nixpkgs package; pull the latest release zip
  home.activation.cyberchef = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      DEST="$HOME/.local/share/cyberchef"
      LAUNCHER="$HOME/.local/bin/cyberchef"
      if [ ! -x "$LAUNCHER" ] || [ ! -d "$DEST" ]; then
        TMP=$(${pkgs.coreutils}/bin/mktemp -d)
        URL=$(${pkgs.curl}/bin/curl -fsSL https://api.github.com/repos/gchq/CyberChef/releases/latest \
              | ${pkgs.gnugrep}/bin/grep -oE '"browser_download_url": *"[^"]+\.zip"' \
              | ${pkgs.coreutils}/bin/head -1 \
              | ${pkgs.gnused}/bin/sed -E 's/.*"(https[^"]+)".*/\1/')
        if [ -n "$URL" ]; then
          ${pkgs.curl}/bin/curl -fsSL -o "$TMP/cc.zip" "$URL" && {
            ${pkgs.coreutils}/bin/mkdir -p "$DEST" "$HOME/.local/bin"
            ${pkgs.unzip}/bin/unzip -q -o "$TMP/cc.zip" -d "$DEST"
            IDX=$(${pkgs.findutils}/bin/find "$DEST" -maxdepth 3 -name 'CyberChef_v*.html' -print -quit)
            [ -z "$IDX" ] && IDX=$(${pkgs.findutils}/bin/find "$DEST" -maxdepth 3 -name 'index.html' -print -quit)
            if [ -n "$IDX" ]; then
              ${pkgs.coreutils}/bin/printf '#!/usr/bin/env bash\nxdg-open "%s"\n' "$IDX" > "$LAUNCHER"
              ${pkgs.coreutils}/bin/chmod +x "$LAUNCHER"
            fi
          }
        fi
        ${pkgs.coreutils}/bin/rm -rf "$TMP"
      fi
    '';
  };

  # Impeccable — AI design skill for Claude Code (https://impeccable.style).
  # Not in nixpkgs; installed via `npx impeccable install`, which auto-detects
  # the coding tool and writes the skill under .claude/skills/. Run from $HOME
  # so its "project" install lands in the *global* skills dir (~/.claude/skills/,
  # available in every project).
  #
  # Two things this hook has to paper over, both because home-manager runs
  # activation with a bare PATH (coreutils/findutils/grep/sed only — no node,
  # no shell) and no TTY:
  #   1. The installer prompts for target + location. Redirecting stdin from
  #      /dev/null makes those reads hit EOF and take the defaults
  #      (detected-harnesses / project), so it never blocks on a missing TTY.
  #   2. npx spawns child processes that need `node` AND a shell on PATH. With
  #      the bare activation PATH those fail with `spawn sh ENOENT` / `node:
  #      not found` and nothing installs. So prepend nodejs to PATH and point
  #      npm's script-shell at bash (nixpkgs bash has bin/bash but no bin/sh,
  #      which is exactly the `sh` npm can't find otherwise).
  # `.claude` is pre-created so auto-detection resolves to Claude Code on a
  # fresh box; guard on the installed skill dir so reruns are a no-op; --yes so
  # npx never stops to confirm the one-off package download; `|| true` so a
  # network hiccup doesn't fail the rebuild (next switch retries, like cyberchef).
  home.activation.impeccable = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      if [ ! -d "$HOME/.claude/skills/impeccable" ]; then
        ${pkgs.coreutils}/bin/mkdir -p "$HOME/.claude"
        ( cd "$HOME" \
          && PATH="${pkgs.nodejs}/bin:$PATH" \
             npm_config_script_shell="${pkgs.bash}/bin/bash" \
             ${pkgs.nodejs}/bin/npx --yes impeccable install </dev/null ) 2>&1 || true
      fi
    '';
  };

  # `framework` skill for Claude Code — framework_tool usage for this laptop's
  # EC: fans, charge limit, thermals, backlight, PD ports, firmware versions.
  # Authored in this repo (assets/skills/framework/) rather than fetched, so it
  # is version-controlled with the config it documents.
  #
  # Installed to the GLOBAL skills dir (~/.claude/skills/, alongside impeccable)
  # so it is available in every project, not just this one — the
  # hardware is the same wherever you're working.
  #
  # Unlike home.activation.wallpapers, this OVERWRITES on every rebuild: the
  # repo is the source of truth for the skill, so a local edit is drift to be
  # corrected, not a user tweak to preserve.
  home.activation.frameworkSkill = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      DEST="$HOME/.claude/skills/framework"
      ${pkgs.coreutils}/bin/mkdir -p "$DEST"
      ${pkgs.coreutils}/bin/install -m 0644 \
        ${./assets/skills/framework/SKILL.md} "$DEST/SKILL.md"
    '';
  };

  # Move a pre-existing wishlist Tailscale credential out of
  # ~/.config/wishlist, which turned out to be one of wishlist's own config
  # candidates (see the wishlist notes above). Anyone who ran
  # wishlist-ts-setup before this fix has the file at the old path and a
  # directory that makes plain `wishlist` abort; both have to go.
  #
  # Mode is preserved by `mv`, and the content is never read or echoed. The
  # rmdir is deliberately non-forcing: if anything else is in there it stays
  # and is reported, rather than being deleted on the user's behalf.
  home.activation.wishlistTsCredMigrate = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      OLD_DIR="''${XDG_CONFIG_HOME:-$HOME/.config}/wishlist"
      OLD="$OLD_DIR/tailscale-oauth"
      NEW_DIR="''${XDG_CONFIG_HOME:-$HOME/.config}/wishlist-ts"
      NEW="$NEW_DIR/oauth"

      if [ -e "$OLD" ] && [ ! -e "$NEW" ]; then
        ${pkgs.coreutils}/bin/install -d -m 0700 "$NEW_DIR"
        ${pkgs.coreutils}/bin/mv "$OLD" "$NEW"
        echo "wishlist: moved Tailscale credential to $NEW"
      fi

      # An empty directory at the old path is still fatal to `wishlist`.
      if [ -d "$OLD_DIR" ]; then
        if ${pkgs.coreutils}/bin/rmdir "$OLD_DIR" 2>/dev/null; then
          echo "wishlist: removed $OLD_DIR (it shadowed wishlist's own config path)"
        else
          echo "wishlist: WARNING $OLD_DIR still exists and is not empty." >&2
          echo "wishlist: plain \`wishlist\` will abort with \"is a directory\"" >&2
          echo "wishlist: until it is moved aside." >&2
        fi
      fi
    '';
  };

  # Wallpaper library — seeds ~/Pictures/Wallpapers with the assets in
  # ./assets/wallpapers/. Copy-once per file: if a wallpaper already exists
  # at the destination (user replaced it, deleted-and-recreated it, or picked
  # up one from a previous rebuild), we leave it alone. The user is free to
  # delete a shipped wallpaper — it'll reappear on the next rebuild UNLESS
  # they also remove it from ./assets/wallpapers/. Noctalia scans this
  # directory at runtime; the file named in
  # `programs.noctalia.settings.wallpaper.default.path` above becomes the seed
  # selection until the user picks another in the UI (which lands in
  # ~/.local/state/noctalia/settings.toml and wins).
  # Merge the declared herdr-app look into its settings.json. See the mapping
  # note in the let block above for where each value came from.
  #
  # A merge rather than a copy because Herdr writes this file too (zoom keys,
  # Settings screen): ours win for the keys we declare, everything else the
  # app put there is preserved. `colors` is merged key-by-key, so a colour the
  # app or the user added that we say nothing about survives.
  #
  # Invalid JSON is moved aside rather than destroyed — the app does the same
  # with shared.json, and silently discarding a file the user may have hand
  # edited would be worse than leaving a copy behind.
  home.activation.herdrAppSettings = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      HOME_DIR="''${XDG_CONFIG_HOME:-$HOME/.config}/herdr-app"
      F="$HOME_DIR/settings.json"
      WANT="${herdrAppSettingsJson}"

      ${pkgs.coreutils}/bin/install -d -m 0755 "$HOME_DIR"

      if [ -e "$F" ] && ! ${pkgs.jq}/bin/jq -e . "$F" >/dev/null 2>&1; then
        BAD="$F.corrupt-$(${pkgs.coreutils}/bin/date +%s)"
        ${pkgs.coreutils}/bin/mv "$F" "$BAD"
        echo "herdr-app: $F was not valid JSON; kept it as $BAD" >&2
      fi

      OLD="{}"
      [ -e "$F" ] && OLD=$(${pkgs.coreutils}/bin/cat "$F")

      # `*` is jq's recursive merge, so nested `colors` merges instead of
      # being replaced wholesale.
      TMP=$(${pkgs.coreutils}/bin/mktemp "$HOME_DIR/.settings.json.XXXXXX")
      if printf '%s' "$OLD" \
        | ${pkgs.jq}/bin/jq --slurpfile want "$WANT" '. * $want[0]' > "$TMP"; then
        ${pkgs.coreutils}/bin/chmod 0644 "$TMP"
        ${pkgs.coreutils}/bin/mv "$TMP" "$F"
      else
        ${pkgs.coreutils}/bin/rm -f "$TMP"
        echo "herdr-app: could not merge settings into $F; left it alone" >&2
      fi
    '';
  };

  # herdr-app "Issues" layout — jankeesvw/herdr-issues (MIT), pinned by rev.
  # Herdr's own `main` layout plus a GitHub issues side panel beside Files and
  # Changes, with an Issues button at the end of the tab bar. Switch to it with
  # `ctrl-shift-l` or `herdr-app do layout.switch --name main-issues`; the
  # shipped `main` stays as it was.
  #
  # What the mod does at runtime (upstream behaviour, read before pinning):
  # runs `gh` (repo view, issue list/view/comment/close/reopen/edit, label
  # list, api user + timeline) on the space's machine; reads the focused LOCAL
  # terminal with `hc read --lines 300` every 3s to find `#123` mentions;
  # `curl`s GitHub avatars and issue images into ~/.config/herdr-app/data/
  # issues/ (github.com images with the `gh auth token`, sent only to
  # github.com); opens links with xdg-open. It changes issues only on a button
  # press in the issue dialog. Needs `gh auth login` (already a TODO.md item).
  #
  # COPIED, not linked into the store: Herdr writes to personal layouts (the
  # theme menu sets the root `theme`), and its recipe notes a symlinked mod
  # folder neither draws images nor docks. Each rebuild resets both to the pin
  # — same "declared wins" stance as herdrAppSettings above — and only rewrites
  # when the content differs, so an unchanged rebuild doesn't hot-reload the
  # mod. Bump: change `rev`, set `hash = lib.fakeHash`, rebuild for the real one.
  home.activation.herdrIssuesLayout =
    let
      src = pkgs.fetchFromGitHub {
        owner = "jankeesvw";
        repo = "herdr-issues";
        rev = "15ffaad00d37efe17ef952109a3198fe299ecb67";
        hash = "sha256-zj3BoGuCSdY0AoV5KI0oS0EEm0AtVtmHlIi0yEMsH/I=";
      };
    in
    {
      after = [ "herdrAppSettings" ];
      before = [ ];
      data = ''
        HOME_DIR="''${XDG_CONFIG_HOME:-$HOME/.config}/herdr-app"
        MOD="$HOME_DIR/mods/issues"
        LAYOUT="$HOME_DIR/layouts/main-issues.json"

        ${pkgs.coreutils}/bin/install -d -m 0755 "$HOME_DIR/mods" "$HOME_DIR/layouts"

        if ! ${pkgs.diffutils}/bin/diff -rq ${src}/mods/issues "$MOD" >/dev/null 2>&1; then
          TMP=$(${pkgs.coreutils}/bin/mktemp -d "$HOME_DIR/mods/.issues.XXXXXX")
          if ${pkgs.coreutils}/bin/cp -r --no-preserve=mode,ownership ${src}/mods/issues/. "$TMP/"; then
            ${pkgs.coreutils}/bin/chmod 0755 "$TMP"
            ${pkgs.coreutils}/bin/rm -rf "$MOD"
            ${pkgs.coreutils}/bin/mv "$TMP" "$MOD"
          else
            ${pkgs.coreutils}/bin/rm -rf "$TMP"
            echo "herdr-app: could not copy the issues mod; left $MOD alone" >&2
          fi
        fi

        if ! ${pkgs.diffutils}/bin/cmp -s ${src}/layouts/main-issues.json "$LAYOUT"; then
          ${pkgs.coreutils}/bin/install -m 0644 ${src}/layouts/main-issues.json "$LAYOUT"
        fi
      '';
    };

  home.activation.wallpapers = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      DIR="$HOME/Pictures/Wallpapers"
      SRC_DIR="${./assets/wallpapers}"
      ${pkgs.coreutils}/bin/mkdir -p "$DIR"
      for src in "$SRC_DIR"/*; do
        [ -f "$src" ] || continue
        dest="$DIR/$(${pkgs.coreutils}/bin/basename "$src")"
        if [ ! -e "$dest" ]; then
          ${pkgs.coreutils}/bin/install -m 0644 "$src" "$dest"
        fi
      done
    '';
  };

  # Writable base config for starship (see programs.starship above). Noctalia's
  # starship template edits ~/.config/starship.toml in place to inject its
  # palette, so this file cannot be a read-only home-manager symlink. We seed
  # the declarative base (module styles, palette name — but NOT the palette
  # table, which Noctalia appends) into a plain writable file. Change-detected
  # against the store path of the base: on a fresh $HOME or whenever the base
  # content below changes we (re)write it, otherwise we leave the file alone so
  # Noctalia's injected [palettes.noctalia] block survives rebuilds. After a
  # (re)seed the block is briefly absent until Noctalia next applies the theme
  # (shell start / wallpaper change) — starship just falls back to defaults in
  # the meantime.
  home.activation.starshipConfigSeed = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      DEST="$HOME/.config/starship.toml"
      STAMP="$HOME/.cache/noctalia/.starship-base-src"
      SRC="${pkgs.writeText "starship-base.toml" ''
        add_newline = false
        palette = "noctalia"

        [character]
        success_symbol = "[➜](bold subtext1)"
        error_symbol = "[➜](bold text)"

        [directory]
        style = "text bold"

        [git_branch]
        style = "overlay1"

        [git_status]
        style = "subtext1"

        [cmd_duration]
        style = "overlay0"

        [hostname]
        style = "overlay1"

        [username]
        style_user = "overlay1"
        style_root = "text bold"

        # Off by default in starship. In a directory with an .envrc it shows
        # "direnv loaded/allowed" (or "not allowed" for an .envrc that still
        # needs `direnv allow`) — see programs.direnv. The prompt-side
        # replacement for the env-diff spam hide_env_diff suppresses.
        [direnv]
        disabled = false
        style = "overlay1"
      ''}"
      ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$DEST")" \
                                     "$(${pkgs.coreutils}/bin/dirname "$STAMP")"
      # Stamp on a hash of the CONTENT, not the store path: writeText's path
      # changes on every nixpkgs bump, which used to reseed (and strip
      # Noctalia's injected theme) after each flake update.
      WANT="$(${pkgs.coreutils}/bin/sha256sum "$SRC" | ${pkgs.coreutils}/bin/cut -d' ' -f1)"
      if [ ! -f "$DEST" ] || \
         [ "$(${pkgs.coreutils}/bin/cat "$STAMP" 2>/dev/null)" != "$WANT" ]; then
        ${pkgs.coreutils}/bin/rm -f "$DEST"
        ${pkgs.coreutils}/bin/install -m 0644 "$SRC" "$DEST"
        printf '%s' "$WANT" > "$STAMP"
      fi
    '';
  };

  # Shared agent CLI status line — wires the single `agent-statusline` command
  # (built from ./assets/agent-statusline/statusline.sh in the `let` block and
  # installed on PATH via home.packages) into both Claude Code and Antigravity
  # CLI (`agy`).
  #
  # Both CLIs write to their own settings.json at runtime (plugins,
  # permissions, model selection, marketplaces), so home-manager cannot own
  # either file as a read-only store symlink. Instead, this hook merges just
  # the `statusLine` key with jq and leaves everything else untouched — same
  # reasoning as btop.conf below.
  #
  # Heads-up on runtime network calls: when invoked by Claude Code, the script
  # still reads the Claude OAuth token (env var, macOS Keychain, or
  # ~/.claude/.credentials.json) and calls api.anthropic.com/api/oauth/usage
  # (cached 60s) to render the 5h/7d/extra usage segments. Antigravity uses
  # stdin telemetry only (no outbound network calls).
  home.activation.agentStatusline = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      merge_statusline() {
        local settings="$1"
        local want="$2"
        if [ -f "$settings" ]; then
          local tmp
          tmp=$(${pkgs.coreutils}/bin/mktemp)
          if ${pkgs.jq}/bin/jq --argjson sl "$want" '.statusLine = $sl' \
               "$settings" > "$tmp" 2>/dev/null; then
            ${pkgs.coreutils}/bin/mv "$tmp" "$settings"
          else
            # Malformed settings.json (hand-edited mid-save?) — leave it alone
            # rather than overwrite something we failed to parse.
            ${pkgs.coreutils}/bin/rm -f "$tmp"
          fi
        else
          ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$settings")"
          printf '{"statusLine":%s}\n' "$want" > "$settings"
        fi
      }

      merge_statusline "$HOME/.claude/settings.json" \
        '{"type":"command","command":"agent-statusline"}'

      merge_statusline "$HOME/.gemini/antigravity-cli/settings.json" \
        '{"type":"command","command":"agent-statusline","enabled":true,"stack_with_default":false}'

      # Clean up the old per-Claude copied script now superseded by PATH `agent-statusline`.
      ${pkgs.coreutils}/bin/rm -f "$HOME/.claude/statusline/statusline.sh"
      ${pkgs.coreutils}/bin/rmdir "$HOME/.claude/statusline" 2>/dev/null || true
    '';
  };

  # btop temperature scale — Fahrenheit.
  #
  # Deliberately NOT programs.btop.settings. Noctalia's builtin `btop`
  # template writes `color_theme = "noctalia"` into this same btop.conf (see
  # the builtin_ids note above), so home-manager can't own the file as a
  # read-only store symlink without breaking theming — the same collision
  # that bit bat and fuzzel.
  #
  # So instead of owning btop.conf, enforce the one line. btop rewrites the
  # whole file on exit, keeping its own defaults and Noctalia's theme line
  # intact; we only ever touch temp_scale. Idempotent, so reruns are no-ops.
  #
  # On a fresh $HOME btop.conf doesn't exist yet (btop writes it on first
  # run), so seed a minimal file with just this key — btop fills in the rest
  # of its defaults around it.
  home.activation.btopFahrenheit = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      CONF="$HOME/.config/btop/btop.conf"
      ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$CONF")"
      if [ ! -f "$CONF" ]; then
        echo 'temp_scale = "fahrenheit"' > "$CONF"
      elif ${pkgs.gnugrep}/bin/grep -q '^temp_scale' "$CONF"; then
        ${pkgs.gnused}/bin/sed -i 's/^temp_scale = .*/temp_scale = "fahrenheit"/' "$CONF"
      else
        echo 'temp_scale = "fahrenheit"' >> "$CONF"
      fi
    '';
  };

  # bat base config — writable, for the same reason as starship above (see the
  # long note at programs.bat). Carries the `--map-syntax` line that
  # home-manager's ghostty module would otherwise inject via
  # programs.bat.config, which is exactly what used to materialize this path
  # as a read-only symlink. `--theme=noctalia` is deliberately NOT set here:
  # Noctalia's apply.sh appends it and strips any pre-existing `--theme=` line,
  # so declaring it would just be overwritten. Re-seeding on a content change
  # drops that appended line, but the template re-appends on the next palette
  # apply (or a `noctalia msg session ...`-triggered re-theme).
  home.activation.batConfigSeed = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      DEST="${config.xdg.configHome}/bat/config"
      STAMP="$HOME/.cache/noctalia/.bat-base-src"
      SRC="${pkgs.writeText "bat-base-config" ''
        --map-syntax='${config.xdg.configHome}/ghostty/config:Ghostty Config'
      ''}"
      ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$DEST")" \
                                     "$(${pkgs.coreutils}/bin/dirname "$STAMP")"
      # Stamp on a hash of the CONTENT, not the store path: writeText's path
      # changes on every nixpkgs bump, which used to reseed (and strip
      # Noctalia's injected theme) after each flake update.
      WANT="$(${pkgs.coreutils}/bin/sha256sum "$SRC" | ${pkgs.coreutils}/bin/cut -d' ' -f1)"
      if [ ! -f "$DEST" ] || \
         [ "$(${pkgs.coreutils}/bin/cat "$STAMP" 2>/dev/null)" != "$WANT" ]; then
        ${pkgs.coreutils}/bin/rm -f "$DEST"
        ${pkgs.coreutils}/bin/install -m 0644 "$SRC" "$DEST"
        printf '%s' "$WANT" > "$STAMP"
      fi
    '';
  };

  # User avatar at ~/.face (the conventional path login managers, greeters,
  # and AccountsService read). Pulled from GitHub; download to a temp file
  # and move into place so a failed fetch never leaves a truncated ~/.face.
  home.activation.faceIcon = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      if [ ! -e "$HOME/.face" ]; then
        TMP=$(${pkgs.coreutils}/bin/mktemp)
        if ${pkgs.curl}/bin/curl -fsSL -o "$TMP" "https://avatars.githubusercontent.com/u/44774?v=4"; then
          ${pkgs.coreutils}/bin/mv "$TMP" "$HOME/.face"
        else
          ${pkgs.coreutils}/bin/rm -f "$TMP"
        fi
      fi
    '';
  };

  # Noctalia config is fully declarative in v5 — see programs.noctalia.settings
  # above (→ ~/.config/noctalia/config.toml, build-time validated). v4's
  # home.activation.noctaliaConfigSeed (which hand-wrote settings.json +
  # plugins.json and jq-asserted the fprintd flags) is gone: v5 renamed and
  # restructured every one of those keys, moved the polkit agent into
  # [shell].polkit_agent, and dropped the QML LockContext fingerprint flags
  # entirely (auth is now native C++). Runtime settings-UI changes are written
  # to a separate ~/.local/state/noctalia/settings.toml overrides file, so nothing
  # here needs to hand a mutable file to Noctalia the way v4 did.

  # Default browser. Signal's Electron shell rewrites ~/.config/mimeapps.list
  # on first launch when no default is set, hijacking http/https/text/html
  # for itself — so `xdg-open https://...` (e.g. `gh auth refresh`) opens
  # Signal instead of a browser. home-manager replaces mimeapps.list with a
  # store-path symlink, which Signal can't clobber.
  #
  # The handler is open-link.desktop (xdg.desktopEntries), not
  # chromium-browser.desktop directly: it opens the URL in the same Chromium
  # and then focuses that window, which niri otherwise never does for a link
  # handed to an already-running Chromium (`openLink` in the let block).
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "text/html" = "open-link.desktop";
      "x-scheme-handler/http" = "open-link.desktop";
      "x-scheme-handler/https" = "open-link.desktop";
      "x-scheme-handler/about" = "open-link.desktop";
      "x-scheme-handler/unknown" = "open-link.desktop";
      # Claude Code's URL handler (claude-cli://...) — preserved from the
      # runtime mimeapps.list so `claude` URL launches still work.
      "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
      # Default file manager (`xdg-open <dir>`, browser "Show in folder").
      "inode/directory" = "dev.noctalia.luciole.desktop";
    };
  };

  # Web apps — one launcher entry per `webApps` attr in the let block (see
  # the comment there for the app-id convention). Files land at
  # ~/.local/share/applications/webapp-<key>.desktop. Exec args are
  # double-quoted because the desktop-entry spec reserves '?' (yarr's
  # actions) and requires quoting around reserved characters.
  xdg.desktopEntries =
    lib.mapAttrs' (
      key: app:
      let
        host = lib.head (lib.match "https://([^/]+)/.*" app.url);
        startPath = webappStartPath app;
        # Each arg double-quoted (desktop-entry Exec quoting, not shell's);
        # none of them contain a char that would need escaping inside.
        launch =
          extra: p:
          lib.concatMapStringsSep " " (a: ''"${a}"'') (
            [ (lib.getExe webappLaunch) ] ++ extra ++ webappArgs app p
          );
      in
      lib.nameValuePair "webapp-${key}" {
        inherit (app) name;
        genericName = "Web App";
        exec = launch [ ] startPath;
        icon = "${app.icon}";
        terminal = false;
        categories = [ "Network" ];
        # Lets docks/launchers tie the running window back to this entry.
        # Only knowable at eval time for public URLs; tailnet app-ids embed the
        # tailnet suffix, which this public repo never writes down.
        settings = lib.optionalAttrs (!(app ? tailnetHost)) {
          StartupWMClass = "chrome-${host}${lib.replaceStrings [ "/" ] [ "_" ] "_${startPath}"}-Default";
        };
        actions = lib.mapAttrs (actionName: actionPath: {
          name = actionName;
          exec = launch [ "--new" ] actionPath;
        }) (app.actions or { });
      }
    ) webApps
    // {
      # The default URL handler (`openLink` in the let block); see xdg.mimeApps.
      # NoDisplay keeps it out of the launcher — it only ever opens links.
      open-link = {
        name = "Open Link";
        exec = "${lib.getExe openLink} %U";
        terminal = false;
        noDisplay = true;
        mimeType = [
          "text/html"
          "x-scheme-handler/http"
          "x-scheme-handler/https"
          "x-scheme-handler/about"
          "x-scheme-handler/unknown"
        ];
      };
    };

  # charmbracelet/crush — global config at ~/.config/crush/crush.json.
  #
  # Providers: local Ollama daemon; auto-discovery on empty models list picks
  # up everything in `ollama list`, so every model in
  # services.ollama.loadModels becomes available immediately — including ones
  # not bound to a role below, which stay selectable in the model picker.
  #
  # Top-level `models` binds crush's two agent roles:
  #   - large (coder agent): qwen3.8 — 27B with a 256K context and tool use,
  #     built for coding and long-horizon agentic work, which is exactly this
  #     role. The long context is the real win over gpt-oss:20b for coding:
  #     more of a repo fits in one conversation.
  #   - small (task agent):  gpt-oss:20b — meant to be the faster of the two.
  #     Still larger than ideal; llama3.2 (2 GB, already pulled) would restore
  #     a genuine speed difference if task-agent latency ever grates.
  #
  # MCP servers — mirror what Claude Code would use where it's portable:
  #   - context7:      up-to-date library docs; remote HTTP (no auth for
  #                    the free tier). Set CONTEXT7_API_KEY via headers if
  #                    you hit rate limits.
  #   - memory:        knowledge-graph store persisted to
  #                    ~/.local/share/crush/memory.json — cross-session
  #                    notes crush can query. Approximates (does not
  #                    replicate) Claude Code's built-in auto-memory.
  #   - github:        official remote GitHub MCP. Auth via $(gh auth token)
  #                    at load time — no PAT lives in the repo, and it
  #                    rotates whenever `gh auth refresh` runs. If gh isn't
  #                    authenticated yet, the header resolves empty and gets
  #                    dropped; the MCP will 401 cleanly.
  #   - playwright:    browser automation (Microsoft's active replacement
  #                    for the archived puppeteer reference server).
  #                    First run downloads Chromium under ~/.cache/ms-playwright.
  #   - agent-browser: Vercel's browser-automation CLI. Invoked via npx
  #                    because pkgs.agent-browser is 0.27.0 and the `mcp`
  #                    subcommand only landed in 0.28.0. First run
  #                    downloads its bundled Chromium; see TODO.md for the
  #                    one-time `agent-browser install` step.
  #
  # Node is pulled from pkgs.nodejs by absolute store path so crush finds
  # `npx` even when the invocation happens outside a mise-shim shell.
  #
  # NOTE: this is a store-path symlink (read-only). Crush's built-in
  # `crush-config` skill writes here to persist model swaps — that call
  # will fail. Change providers/models/mcps by editing this block, not from
  # inside crush. Project-local `.crush.json` still works for one-off
  # overrides in a repo.
  xdg.configFile."crush/crush.json".text = builtins.toJSON {
    "$schema" = "https://charm.land/crush.json";
    providers = {
      ollama = {
        name = "Ollama";
        base_url = "http://localhost:11434/v1/";
        type = "ollama";
      };
    };
    models = {
      large = {
        provider = "ollama";
        model = "qwen3.8";
      };
      small = {
        provider = "ollama";
        model = "gpt-oss:20b";
      };
    };
    mcp = {
      context7 = {
        type = "http";
        url = "https://mcp.context7.com/mcp";
      };
      memory = {
        type = "stdio";
        command = "${pkgs.nodejs}/bin/npx";
        args = [
          "-y"
          "@modelcontextprotocol/server-memory"
        ];
        env = {
          MEMORY_FILE_PATH = "${config.home.homeDirectory}/.local/share/crush/memory.json";
        };
        # First launch cold-downloads the package from npm before stdio is
        # ready; crush's default 15s init window isn't enough. Subsequent
        # launches hit npx's cache and start in <1s.
        timeout = 300;
      };
      github = {
        type = "http";
        url = "https://api.githubcopilot.com/mcp/";
        # Reuse the token gh CLI is already holding — no PAT stored anywhere,
        # rotates whenever `gh auth refresh` runs. Crush expands $(...) at
        # config load; an empty result drops the header (per crush semantics),
        # which the GH MCP will answer with 401 → clean failure if gh isn't
        # authenticated yet.
        headers.Authorization = "Bearer $(${pkgs.gh}/bin/gh auth token)";
      };
      playwright = {
        type = "stdio";
        command = "${pkgs.nodejs}/bin/npx";
        args = [
          "-y"
          "@playwright/mcp"
        ];
        timeout = 300;
      };
      agent-browser = {
        type = "stdio";
        command = "${pkgs.nodejs}/bin/npx";
        args = [
          "-y"
          "agent-browser"
          "mcp"
          "--tools"
          "core,state,debug,tabs"
        ];
        # Longer than the others because agent-browser's postinstall also
        # unpacks its bundled Chromium (~150 MiB) the first time.
        timeout = 600;
      };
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

  # Post-install TODO checklist
  home.activation.todoMd = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
            if [ ! -f "$HOME/TODO.md" ]; then
              ${pkgs.coreutils}/bin/cat > "$HOME/TODO.md" <<'TODO'
      # Post-install TODO

      Things the flake can't do for you.

      - [ ] Connect to Wifi (or verify NetworkManager picked it up)
      - [ ] Sign into 1Password (desktop + Chromium extension)
      - [ ] Sign into Gmail
      - [ ] Sign into GitHub: `gh auth login`
      - [ ] Join Tailscale: `sudo tailscale up`
      - [ ] Set up Obsidian Sync + enable Iconize community plugin
      - [ ] Register Typora license
      - [ ] Pick Typora theme: Themes → Noctalia (renamed from "Noctalia Mono" —
            re-pick it if Typora still has the old name selected)
      - [ ] Chromium extensions: sign in to 1Password / Obsidian Web Clipper / Instapaper (the extensions install themselves via profiles/desktop.nix)
      - [ ] Sign in to Slack, Discord, Signal, Zoom
      - [ ] AnythingLLM Desktop: first launch → Settings → LLM Preference → **Ollama** → Base URL `http://localhost:11434`, then pick a model from `ollama list` (e.g. `gpt-oss:20b`). Data lives under `~/.config/AnythingLLM/` (or `~/.local/share/AnythingLLM/`); nothing is stored in the Nix store.
      - [ ] wishlist Tailscale discovery: run `wishlist-ts-setup`. It points you at
            https://login.tailscale.com/admin/settings/oauth to generate an OAuth
            client (tick ONLY `devices:read`), then prompts for the id and secret and
            writes ~/.config/wishlist-ts/oauth at 0600. It prompts rather than
            taking arguments ON PURPOSE: passing a secret on a command line would
            record it in ~/.zsh_history in plaintext.
            An OAuth client is used rather than an API key because Tailscale API keys
            expire every 90 days. The credential is deliberately NOT in the flake —
            Nix store paths are world-readable.
            Then `wishlist-ts` lists the tailnet alongside ~/.ssh/config. Plain
            `wishlist` works without any of this (ssh config only).
      - [ ] herdr desktop app (https://herdr.dev/): launch `herdr-app` once and sign
            in to whichever agent you use; herdr-core starts on demand and keeps
            agents alive after the window closes. The app and core are PINNED in
            home.nix and self-update is switched off on purpose (the store is
            read-only) — upstream ships several releases a week, so check
            https://releases.herdr.dev/app/latest.json and .../core/latest.json
            and bump the version + hash together. `hc update` will refuse with
            "update it in your Nix configuration", which is the intended answer.
            The look is declared too (migrated from the herdr TUI's config.toml):
            appearance, theme and 12 colours are merged into
            ~/.config/herdr-app/settings.json on every rebuild, so changing the
            theme in the app's own picker does NOT stick — edit home.nix instead.
            Everything else in that file (zoom, sounds, telemetry) stays yours.
      - [ ] Hermes Agent: the model (qwen3.6:35b-a3b on local Ollama) is declared
            in home.nix, so there is no provider or key to enter. Check that
            `ollama list` shows qwen3.6:35b-a3b (~22 GB, pulled by
            ollama-model-loader.service on first start), then run `hermes`.
            Config is managed: `hermes setup`, `hermes config set` and the
            app's settings panes all refuse, so change
            services.hermes-agent.settings instead. Optional API keys
            (OpenRouter, xAI, ...) go in ~/.hermes/.env by hand. The CLI is pinned in flake.nix (hermes-agent input), so
            bump the tag there instead of using `hermes update`.
      - [ ] Download Playdate Simulator: https://play.date/dev/
      - [ ] Check mise toolchains landed: `mise ls` — if python/node/go show `(missing)`, look at `journalctl -t mise-install --since -10m` for the failure, then re-run `mise install`. The rebuild hook is non-fatal by design so a transient network hiccup can't block activation.
      - [ ] Install pipx + jsongrep: `pip install --user pipx && pipx ensurepath && pipx install jsongrep`
      - [ ] Authenticate Claude Code: run `claude`
      - [ ] Sign in to Antigravity CLI: run `agy`
      - [ ] (Optional) Customize wallpaper in Noctalia — default ships in ~/Pictures/Wallpapers
      - [ ] Sync noctalia-greeter to the shell's palette + wallpaper: Noctalia → Settings → Shell → Security → Noctalia Greeter → Sync Now (writes /var/lib/noctalia-greeter — needs admin creds, not something Nix owns)
      - [ ] Noctalia app themes (bat/zellij/discord/obsidian/zed/steam/…) are community templates fetched from api.noctalia.dev at runtime — offline first-boot won't have them until the shell reaches the network. If they're missing, confirm connectivity and toggle the wallpaper (or restart Noctalia) to re-apply.
      - [ ] Verify the template list actually took effect: `grep -A20 community_ids ~/.local/state/noctalia/settings.toml`. Once the settings UI has written a `[theme.templates]` block there, that list WINS over `community_ids` in home.nix — permanently, and silently. An app listed in the flake but missing from settings.toml is simply never themed, with no error. Fix by ticking it in Noctalia → Settings → Theme → Templates, or by stopping the shell (`systemctl --user stop noctalia`), editing that list, and starting it again.
      - [ ] Pick a wallpaper if you don't want the shipped default — the Material You palette is derived from it, so this re-colours everything. `noctalia msg wallpaper-set <path>` (the flake's `wallpaper.default.path` only seeds a fresh $HOME; settings.toml wins after that).
      - [ ] Crush browser MCPs need Chromium downloaded once:
            `npx -y agent-browser install` and `npx -y @playwright/mcp install chromium`
            (both write to their own ~/.cache dirs — no root; skip if you don't use those MCPs).
      - [ ] Crush's GitHub MCP authenticates via `gh auth token`, so run `gh auth login` (see the GitHub sign-in TODO above) before first launch — otherwise the MCP will 401.
      - [ ] `sudo fwupdmgr update` for BIOS/EC firmware
      - [ ] Set up the backup drive (see the Backups section in profiles/desktop.nix).
            Two manual steps Nix can't own — a physical disk, and a secret:
            1. Label an external drive `timemachine` (ERASES IT):
                 `sudo mkfs.ext4 -L timemachine /dev/sdX1`
               The label is how the config finds it, so any port/enclosure works.
            2. Create the repo password, root-only. Store a copy in 1Password —
               lose this and every snapshot is unreadable, by design:
                 `sudo install -d -m 0700 /etc/restic`
                 `sudo sh -c 'umask 077; head -c 32 /dev/urandom | base64 > /etc/restic/home-password'`
            Then plug the drive in; it mounts and backs up on its own.
            Running, verifying, and restoring are all covered in backup.md.
      - [ ] Test a restore once, while everything still works: recover a file to
            /tmp and diff it (see backup.md). A backup you've never restored
            from is a hypothesis, not a backup.
      - [ ] Seed Canarytokens host defense (see canary.md): mint per-host tokens
            at https://canarytokens.org/nest/ (Microsoft Word, Microsoft Excel,
            Acrobat PDF, MCP Configuration, AWS Keys for randomized backup env
            vars, plus Web bug/URL or DNS tokens for SSH and auditd read alerts),
            save manage URLs in 1Password, then run `sudo canary-setup` and
            verify with `sudo canary-status` and `sudo canary-test ssh`.
      TODO
            fi
    '';
  };
}
