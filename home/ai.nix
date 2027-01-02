# AI coding assistants, voice dictation, Herdr/Tally agent workspaces, and Crush MCPs.
{
  config,
  inputs,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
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

  # Playwright MCP only uses Chromium; override both `playwright-mcp` and its
  # `playwright-test` dependency so Firefox (317 MiB) and WebKit/WebKitGTK
  # (~300 MiB) stay out of the system closure completely.
  playwrightBrowsers = pkgs.playwright-driver.browsers.override {
    withFirefox = false;
    withWebkit = false;
  };
  playwrightTestSlim = pkgs.playwright-test.overrideAttrs (old: {
    installPhase =
      builtins.replaceStrings
        [ "${pkgs.playwright-driver.browsers}" ]
        [
          "${playwrightBrowsers}"
        ]
        old.installPhase;
  });
  playwrightMcp = pkgs.playwright-mcp.override {
    playwright-driver = pkgs.playwright-driver // {
      browsers = playwrightBrowsers;
    };
    playwright-test = playwrightTestSlim;
  };

  # Canonical MCP servers shared across every AI agent on this host (#233):
  # Crush, Claude Code, Hermes, and Antigravity CLI. Defined once here and
  # rendered into each agent's native schema below so they never drift apart.
  # All stdio servers run from locked nixpkgs store paths (no unversioned npx).
  mcpServers = {
    context7 = {
      transport = "http";
      url = "https://mcp.context7.com/mcp";
      description = "Up-to-date library documentation (remote HTTP)";
    };
    github = {
      transport = "stdio";
      command = "${config.my.scripts.githubMcp}/bin/github-mcp";
      args = [ ];
      env = { };
      description = "GitHub repos, issues, and PRs (via gh auth token)";
    };
    memory = {
      transport = "stdio";
      command = "${pkgs.mcp-server-memory}/bin/mcp-server-memory";
      args = [ ];
      env = {
        MEMORY_FILE_PATH = "${config.home.homeDirectory}/.local/share/crush/memory.json";
      };
      description = "Cross-session knowledge-graph memory";
    };
    playwright = {
      transport = "stdio";
      command = "${playwrightMcp}/bin/playwright-mcp";
      args = [ ];
      env = {
        PLAYWRIGHT_BROWSERS_PATH = "${playwrightBrowsers}";
      };
      description = "Playwright browser automation";
    };
    agent-browser = {
      transport = "stdio";
      command = "${pkgs.agent-browser}/bin/agent-browser";
      args = [
        "mcp"
        "--tools"
        "core,state,debug,tabs"
      ];
      env = {
        AGENT_BROWSER_EXECUTABLE_PATH = "${pkgs.chromium}/bin/chromium";
      };
      description = "Vercel agent-browser automation CLI";
    };
  };

  renderTypedMcp =
    _name: s:
    if s.transport == "http" then
      {
        type = "http";
        inherit (s) url;
      }
    else
      {
        type = "stdio";
        inherit (s) command;
      }
      // lib.optionalAttrs (s.args != [ ]) { inherit (s) args; }
      // lib.optionalAttrs (s.env != { }) { inherit (s) env; };

  renderUntypedMcp =
    _name: s:
    if s.transport == "http" then
      {
        inherit (s) url;
      }
    else
      {
        inherit (s) command;
      }
      // lib.optionalAttrs (s.args != [ ]) { inherit (s) args; }
      // lib.optionalAttrs (s.env != { }) { inherit (s) env; };

  claudeMcpServersJson = pkgs.writeText "claude-mcp-servers.json" (
    builtins.toJSON (lib.mapAttrs renderTypedMcp mcpServers)
  );

  # Short machine map generated from Nix and loaded at startup by every agent
  # (#238): Claude Code (~/.claude/CLAUDE.md), Antigravity
  # (~/.gemini/config/GEMINI.md), Crush (options.global_context_paths), and
  # Hermes (~/.hermes/AGENTS.md), with canonical copy at ~/.config/ai/MACHINE.md.
  # Kept intentionally concise (<2 KB) to stay cheap in every agent's context.
  fleetHosts = builtins.attrNames (
    lib.filterAttrs (_: type: type == "directory") (builtins.readDir ../hosts)
  );

  hostDescriptions = {
    sjr-fw13 = "Framework 13 AMD (Ryzen AI 5 340, Radeon 840M), Umbriel + Noctalia v5";
    sjr-outpost = "Raspberry Pi 4 (`aarch64-linux`), headless Outpost supervisor over Tailscale";
  };

  fleetLines = lib.concatMapStringsSep "\n" (
    h: "- `${h}`: ${hostDescriptions.${h} or "NixOS host"}"
  ) fleetHosts;

  mcpLines = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (name: s: "- `${name}` (${s.transport}): ${s.description}") mcpServers
  );

  machineMap = pkgs.writeText "MACHINE.md" ''
    # Machine Map (`${osConfig.networking.hostName}`)

    Declarative NixOS workstation managed from `~/nixos-setup` (edit the flake and run `nh os switch`; never install tools imperatively).

    ## Fleet Hosts
    ${fleetLines}

    ## Local Ollama Models (`http://127.0.0.1:11434`)
    - **agent** (`${config.my.ai.models.agent}`): primary coding/agent model (Hermes default, Crush `large`)
    - **fast** (`${config.my.ai.models.fast}`): fast small model (Crush `small`, dictation cleanup, quick-ask)
    - **alt** (`${config.my.ai.models.alt}`): side-by-side comparison model

    ## Shared MCP Servers
    ${mcpLines}

    ## Helper Scripts & Commands
    - `nh os switch` — rebuild and activate this host from `~/nixos-setup`
    - `os-update` — branch, `nix flake update`, build, `nvd diff`, and open PR (never activates)
    - `os-diff [N [M]]` — `nvd diff` between NixOS generations
    - `keepawake [--toggle | <cmd>]` — inhibit sleep/lid-suspend without blocking screen lock (`Mod+Alt+I`)
    - `wishlist-ts` / `wishlist-ts-setup` — SSH + Tailscale host picker
    - `webapp-launch` / `webapp-menu` — launch-or-focus Chromium `--app` webapps (`Mod+Alt+W`)
    - `system-menu` — Noctalia `dmenu` system hub (`Mod+Alt+Space`)
    - `usbguard-menu` — Noctalia `dmenu` USBGuard device approval & rule-copy picker (`Mod+Alt+U`)
    - `screen-ocr` — offline Wayland region OCR to clipboard (`Mod+Alt+Shift+S`)
    - `lock-secrets [--all]` — clear cached SSH keys + clipboard (runs before sleep; `--all` also locks GNOME keyring)
    - `quick-ask [--window | <question>]` — local Ollama quick-ask with 1-key Claude hand-off (`Mod+Alt+A`)
    - `pbcopy` / `pbpaste` — Wayland clipboard wrappers (`wl-copy` / `wl-paste --no-newline`)
    - `cyberchef` — offline nixpkgs CyberChef launcher

    ## Tools & Dev Environments
    - Run any uninstalled nixpkgs binary on demand with comma: `, <cmd>` (backed by `nix-index-database`)
    - Project toolchains use flake devShells + direnv: `nix flake init -t ~/nixos-setup#<python|node|rust|go>`
    - Global fallback toolchains (Python, Node, Go, pnpm) are managed by `mise`
  '';

in
{
  my.ai.mcpServers = mcpServers;
  # Hermes Agent (Nous Research): the `hermes` CLI on PATH, plus Hermes
  # Desktop (`desktop.enable`), the Electron app, with a launcher entry. The
  # desktop app is a passthru of `package`, so it runs the same Nix-built
  # Hermes runtime and downloads nothing on first start. services.hermes-agent
  # (gateway daemon) stays off unless explicitly enabled; setup/API keys live
  # in ~/.hermes (see ~/TODO.md).
  #
  # Workaround for hermes-agent v0.23.3: its `nix/pm-packages.nix` patches
  # `patchelf` with `patchelf-fix-executable-header-load-overlap.patch`, which
  # is already merged into nixpkgs' `patchelf 0.19.3` (causing a reversed-patch
  # failure). Making `patchelf.overrideAttrs` a no-op reuses stock `pkgs.patchelf`
  # directly; drop once hermes-agent bumps past v0.23.3.
  programs.hermes-agent = {
    enable = true;
    desktop.enable = true;
    package = inputs.hermes-agent.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
      pmPackages = lib.filterAttrs (_: lib.isDerivation) (
        pkgs.callPackage "${inputs.hermes-agent}/nix/pm-packages.nix" {
          patchelf = pkgs.patchelf // {
            overrideAttrs = _: pkgs.patchelf;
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
    settings = {
      model = {
        provider = "custom";
        base_url = "http://localhost:11434/v1";
        default = config.my.ai.models.agent;
        context_length = 131072;
      };
      # Shared MCP servers (#233), rendered in Hermes's native YAML schema.
      mcp_servers = lib.mapAttrs renderUntypedMcp mcpServers;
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
  #   - Output goes through wtype, which uses zwp_virtual_keyboard_v1 (supported
  #     natively by Umbriel). If typing fails
  #     the text lands on the clipboard instead, with a notification.
  #     dotool/ydotool are deliberately left out of driver_order: they need
  #     /dev/uinput access (input group or a root daemon) for no gain here.
  #   - The key is read by `voxtype-hotkey.service` (modules/voxtype-hotkey.nix),
  #     a tightly sandboxed system service with read-only `char-input` access
  #     that discards every other keystroke and relays ONLY Right Ctrl
  #     start/stop events over `/run/voxtype-hotkey/events.sock` to
  #     `voxtype-hotkey-bridge.service` below (which calls `voxtype record
  #     start` / `stop`). `sroberts` no longer belongs to the `input` group, so
  #     ordinary user processes and AI agents cannot read raw keyboard events.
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
        # Disabled in-process: driven externally via `voxtype-hotkey-bridge`
        # so `sroberts` does not need raw `/dev/input/*` (`input` group) access.
        enabled = false;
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
        model = "${pkgs.voxtype-parakeet-model}";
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
        # Pipe raw transcriptions through the local fast Ollama model to clean
        # up punctuation and filler words (#236); voxtype falls back to the raw
        # transcription automatically if Ollama is unavailable or times out.
        post_process = {
          command = "${config.my.scripts.voxtypePostprocess}/bin/voxtype-postprocess cleanup";
          timeout_ms = 10000;
        };
        notification = {
          # Noctalia's built-in center-top "Microphone Active" privacy toast
          # (plus the gabedunn/voxtype overlay) already indicates recording
          # start, so voxtype's own start notification would duplicate it.
          on_recording_start = false;
          on_recording_stop = false;
          on_transcription = true;
          on_no_speech = false;
        };
      };
      # Prompt profile (triggered via Mod+Alt+V in Umbriel): turns spoken
      # requests into concise, structured AI-agent prompts (#236).
      profiles.prompt = {
        post_process_command = "${config.my.scripts.voxtypePostprocess}/bin/voxtype-postprocess prompt";
        output_mode = "type";
      };
    };
  };

  # User-session bridge from the sandboxed `voxtype-hotkey.service` socket
  # (`/run/voxtype-hotkey/events.sock`) to `voxtype record start` / `stop`.
  systemd.user.services.voxtype-hotkey-bridge =
    let
      voxtypeHotkeyBridge =
        pkgs.writers.writePython3Bin "voxtype-hotkey-bridge"
          {
            flakeIgnore = [ "E501" ];
          }
          ''
            import socket
            import subprocess
            import time

            SOCK_PATH = "/run/voxtype-hotkey/events.sock"
            VOXTYPE = "${config.services.voxtype.package}/bin/voxtype"


            def main() -> None:
                while True:
                    sock = None
                    try:
                        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                        sock.connect(SOCK_PATH)
                        with sock.makefile("r", encoding="utf-8") as stream:
                            for line in stream:
                                cmd = line.strip()
                                if cmd in ("start", "stop"):
                                    subprocess.run([VOXTYPE, "record", cmd], check=False)
                    except OSError:
                        time.sleep(1.0)
                    finally:
                        if sock is not None:
                            try:
                                sock.close()
                            except OSError:
                                pass


            if __name__ == "__main__":
                main()
          '';
    in
    {
      Unit = {
        Description = "Bridge voxtype-hotkey Right Ctrl events to voxtype daemon";
        After = [
          "graphical-session.target"
          "voxtype.service"
        ];
        PartOf = [ "graphical-session.target" ];
      };
      Service = {
        ExecStart = lib.getExe voxtypeHotkeyBridge;
        Restart = "always";
        RestartSec = 2;
      };
      Install.WantedBy = [ "graphical-session.target" ];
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
      ExecStart = "${pkgs.tally}/bin/tally serve --remote --web";
      Restart = "always";
      RestartSec = 2;
    };
    Install.WantedBy = [ "default.target" ];
  };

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

  # charmbracelet/crush — global config at ~/.config/crush/crush.json.
  #
  # Providers: local Ollama daemon; auto-discovery on empty models list picks
  # up everything in `ollama list`, so every model in
  # services.ollama.loadModels becomes available immediately — including ones
  # not bound to a role below, which stay selectable in the model picker.
  #
  # Top-level `models` binds crush's two agent roles to the shared Ollama model
  # roles (`config.my.ai.models`, mirroring `services.ollama.loadModels` in
  # profiles/desktop.nix; #235):
  #   - large (coder agent): `agent` (`qwen3.6:35b-a3b` — 22 GB MoE, 3B active,
  #     256K context, vision + tool use; same default as Hermes so both share
  #     one warm model in Ollama).
  #   - small (task agent):  `fast` (`nemotron-3.5-bolt:e4b` — ~3.1 GB loaded,
  #     4B effective active; fast enough for helper tasks, dictation cleanup,
  #     and quick-ask).
  #   - `alt` (`gemma4:26b-a4b`) stays pulled and selectable in the picker.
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
  #                    for the archived puppeteer reference server), pinned via
  #                    `pkgs.playwright-mcp` (which wraps nixpkgs' Playwright
  #                    browsers out of the box).
  #   - agent-browser: Vercel's browser-automation CLI (`pkgs.agent-browser`,
  #                    0.41.1+ ships the `mcp` subcommand natively).
  #
  # All three stdio MCP servers run directly from locked nixpkgs store paths
  # instead of unversioned `npx -y` downloads (#214), so cold starts need no
  # network fetch and no multi-minute init timeouts.
  #
  # NOTE: this is a store-path symlink (read-only). Crush's built-in
  # `crush-config` skill writes here to persist model swaps — that call
  # will fail. Change providers/models/mcps by editing this block, not from
  # inside crush. Project-local `.crush.json` still works for one-off
  # overrides in a repo.
  xdg.configFile."crush/crush.json".text = builtins.toJSON {
    "$schema" = "https://charm.land/crush.json";
    options = {
      global_context_paths = [ "${config.home.homeDirectory}/.config/ai/MACHINE.md" ];
    };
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
        model = config.my.ai.models.agent;
      };
      small = {
        provider = "ollama";
        model = config.my.ai.models.fast;
      };
    };
    mcp = lib.mapAttrs renderTypedMcp mcpServers;
  };

  # Antigravity CLI global MCP config (~/.gemini/config/mcp_config.json; #233).
  home.file.".gemini/config/mcp_config.json" = {
    text = builtins.toJSON {
      mcpServers = lib.mapAttrs renderUntypedMcp mcpServers;
    };
    force = true;
  };

  # Generated machine map wired into every agent at startup (#238).
  home.file.".config/ai/MACHINE.md" = {
    source = machineMap;
    force = true;
  };
  home.file.".claude/CLAUDE.md" = {
    source = machineMap;
    force = true;
  };
  home.file.".gemini/config/GEMINI.md" = {
    source = machineMap;
    force = true;
  };
  home.file.".hermes/AGENTS.md" = {
    source = machineMap;
    force = true;
  };

  # Claude Code user-scope MCP servers (~/.claude.json `mcpServers`; #233).
  # Claude Code rewrites ~/.claude.json at runtime (caches, stats, projects),
  # so we merge only `mcpServers` with jq (same pattern as herdrAppSettings and
  # agentStatusline) rather than symlinking the file.
  home.activation.claudeMcpServers = {
    after = [ "writeBoundary" ];
    before = [ ];
    data = ''
      # Ensure the shared memory MCP backing directory exists on fresh installs.
      ${pkgs.coreutils}/bin/install -d -m 0755 "$HOME/.local/share/crush"

      F="$HOME/.claude.json"
      WANT="${claudeMcpServersJson}"
      if [ -f "$F" ]; then
        if ! ${pkgs.jq}/bin/jq -e . "$F" >/dev/null 2>&1; then
          echo "claude-mcp: $F is not valid JSON; leaving it untouched" >&2
        else
          TMP=$(${pkgs.coreutils}/bin/mktemp "$HOME/.claude.json.XXXXXX")
          if ${pkgs.jq}/bin/jq --slurpfile want "$WANT" \
               '.mcpServers = ((.mcpServers // {}) * $want[0])' "$F" > "$TMP"; then
            ${pkgs.coreutils}/bin/chmod 0600 "$TMP"
            ${pkgs.coreutils}/bin/mv "$TMP" "$F"
          else
            ${pkgs.coreutils}/bin/rm -f "$TMP"
            echo "claude-mcp: failed to merge mcpServers into $F" >&2
          fi
        fi
      else
        TMP=$(${pkgs.coreutils}/bin/mktemp "$HOME/.claude.json.XXXXXX")
        if ${pkgs.jq}/bin/jq -n --slurpfile want "$WANT" '{mcpServers: $want[0]}' > "$TMP"; then
          ${pkgs.coreutils}/bin/chmod 0600 "$TMP"
          ${pkgs.coreutils}/bin/mv "$TMP" "$F"
        else
          ${pkgs.coreutils}/bin/rm -f "$TMP"
        fi
      fi
    '';
  };

}
