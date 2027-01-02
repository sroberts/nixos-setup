# User-level helper scripts (writeShellApplication) shared across compositors,
# menus, idle hooks, and shell workflows.
#
# Script bodies live as standalone `.sh` files under `home/scripts/` (#220) for
# proper shell highlighting and editor shellcheck; this file owns `runtimeInputs`,
# `runtimeEnv` (Nix-interpolated store paths / model names), and rationale notes.
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  inherit (import ./lib/compositor.nix) shQuoteCmdFn;
  onAcFn = builtins.readFile ./scripts/on-ac.sh;

  # wishlist (charmbracelet) — SSH + Tailscale directory wrapper. Derives the
  # tailnet suffix from tailscaled at runtime (public repo) and loads OAuth
  # creds from 0600 ~/.config/wishlist-ts/oauth (NOT ~/.config/wishlist, which
  # collides with wishlist's own config search path).
  wishlistTailscale = pkgs.writeShellApplication {
    name = "wishlist-ts";
    runtimeInputs = with pkgs; [
      wishlist
      tailscale
      jq
      coreutils
    ];
    text = builtins.readFile ./scripts/wishlist-ts.sh;
  };

  # One-time interactive credential writer for wishlist-ts (avoids leaking
  # secrets into ~/.zsh_history).
  wishlistTailscaleSetup = pkgs.writeShellApplication {
    name = "wishlist-ts-setup";
    runtimeInputs = with pkgs; [ coreutils ];
    text = builtins.readFile ./scripts/wishlist-ts-setup.sh;
  };

  # Idle-sleep gate for Noctalia's idle manager: skips suspend-then-hibernate
  # on AC (or desktops with no battery/mains); only sleep is gated — lock still
  # runs on AC.
  suspendUnlessOnAc = pkgs.writeShellApplication {
    name = "suspend-unless-on-ac";
    runtimeInputs = [ pkgs.systemd ];
    text = onAcFn + "\n" + builtins.readFile ./scripts/suspend-unless-on-ac.sh;
  };

  # Rewrites Noctalia's idle timeouts live via `noctalia msg config-set` when
  # power source changes (battery 5/10/11 min vs AC 15/20/21 min) and toggles
  # power profiles automatically (`power-saver` on battery, restoring `balanced`
  # on AC while preserving a manual `performance` selection).
  idleTimeouts = pkgs.writeShellApplication {
    name = "idle-timeouts";
    runtimeInputs = [
      config.programs.noctalia.package
      osConfig.services.power-profiles-daemon.package
    ];
    text = onAcFn + "\n" + builtins.readFile ./scripts/idle-timeouts.sh;
  };

  # launch-or-focus <app-id-regex> <command…> — jump to or cycle matching
  # windows in Umbriel, or spawn through Umbriel.
  launchOrFocus = pkgs.writeShellApplication {
    name = "launch-or-focus";
    runtimeInputs = [
      osConfig.programs.umbriel.package
      pkgs.jq
    ];
    text = shQuoteCmdFn + "\n" + builtins.readFile ./scripts/launch-or-focus.sh;
  };

  # Default URL handler (xdg.mimeApps): opens links in Chromium and focuses the
  # normal browser window in Umbriel.
  openLink = pkgs.writeShellApplication {
    name = "open-link";
    runtimeInputs = [
      osConfig.programs.umbriel.package
      pkgs.chromium
      pkgs.jq
    ];
    text = builtins.readFile ./scripts/open-link.sh;
  };

  # System menu (Mod+Alt+Space) via `noctalia dmenu`.
  systemMenu = pkgs.writeShellApplication {
    name = "system-menu";
    runtimeInputs = [
      config.programs.noctalia.package
      osConfig.programs.umbriel.package
      config.programs.ghostty.package
      osConfig.services.power-profiles-daemon.package
      config.my.scripts.screensaver
      quickAsk
      usbguardMenu
      screenOcr
      pkgs.systemd
      pkgs.util-linux # mountpoint
    ];
    text = builtins.readFile ./scripts/system-menu.sh;
  };

  # keepawake — inhibit sleep + lid-switch suspend without inhibiting `idle`
  # (so Noctalia's lock and screen-off still fire).
  keepawake = pkgs.writeShellApplication {
    name = "keepawake";
    runtimeInputs = [
      pkgs.systemd
      pkgs.libnotify
    ];
    text = builtins.readFile ./scripts/keepawake.sh;
  };

  # os-update — bump flake.lock in a temporary worktree, build, show nvd diff +
  # input-rev table, and (on yes) push + open a PR. Never activates.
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
    runtimeEnv.OS_UPDATE_LOCK_DIFF = "${./scripts/os-update-lock-diff.jq}";
    text = builtins.readFile ./scripts/os-update.sh;
  };

  # os-diff — generation-aware nvd diff between NixOS generations.
  osDiff = pkgs.writeShellApplication {
    name = "os-diff";
    runtimeInputs = [
      pkgs.nvd
      pkgs.coreutils
    ];
    text = builtins.readFile ./scripts/os-diff.sh;
  };

  # Generalized single-line status bar for Claude Code + Antigravity CLI (`agy`).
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

  # Stdio wrapper for nixpkgs' `github-mcp-server` using `gh auth token` at
  # launch time (no PAT in repo or /nix/store; #233).
  githubMcp = pkgs.writeShellApplication {
    name = "github-mcp";
    runtimeInputs = [
      pkgs.gh
      pkgs.github-mcp-server
    ];
    text = builtins.readFile ./scripts/github-mcp.sh;
  };

  # Local Ollama post-processor for voxtype transcriptions (#236).
  voxtypePostprocess = pkgs.writeShellApplication {
    name = "voxtype-postprocess";
    runtimeInputs = [
      pkgs.curl
      pkgs.jq
      pkgs.gnused
      pkgs.coreutils
    ];
    runtimeEnv.OLLAMA_FAST_MODEL = config.my.ai.models.fast;
    text = builtins.readFile ./scripts/voxtype-postprocess.sh;
  };

  # System-wide quick-ask entry point (#237): local Ollama fast model first,
  # single-keystroke hand-off to Claude or local agent model.
  quickAsk = pkgs.writeShellApplication {
    name = "quick-ask";
    runtimeInputs = [
      config.programs.ghostty.package
      pkgs.curl
      pkgs.glow
      pkgs.gum
      pkgs.jq
      pkgs.wl-clipboard
      pkgs.coreutils
    ];
    runtimeEnv = {
      OLLAMA_FAST_MODEL = config.my.ai.models.fast;
      OLLAMA_AGENT_MODEL = config.my.ai.models.agent;
    };
    text = builtins.readFile ./scripts/quick-ask.sh;
  };

  # Launch LocalSend with on-demand firewall access (#229): opens TCP/UDP 53317
  # via `localsend-firewall.service` (nftables `@temp-ports`, Polkit-authorized
  # for the active local session) while LocalSend is running and closes it on
  # exit.
  localsendShare = pkgs.writeShellApplication {
    name = "localsend-share";
    runtimeInputs = [
      pkgs.localsend
      pkgs.procps
      pkgs.systemd
    ];
    text = builtins.readFile ./scripts/localsend-share.sh;
  };

  # USBGuard IPC event handler (#254): invoked by `usbguard watch -w -e` and
  # posts a Noctalia v5 notification only when policy blocks/rejects a device.
  usbguardNotify = pkgs.writeShellApplication {
    name = "usbguard-notify";
    runtimeInputs = [
      config.programs.noctalia.package
    ];
    text = builtins.readFile ./scripts/usbguard-notify.sh;
  };

  # Noctalia v5 dmenu picker for USBGuard devices (#254): authorize blocked
  # devices for the session, block allowed devices (with confirmation), or copy
  # sanitized declarative rules (no serial/hash/port) for hosts/<host>/.
  usbguardMenu = pkgs.writeShellApplication {
    name = "usbguard-menu";
    runtimeInputs = [
      config.programs.noctalia.package
      pkgs.usbguard
      pkgs.wl-clipboard
    ];
    text = builtins.readFile ./scripts/usbguard-menu.sh;
  };

  # Offline Wayland screen OCR (#284): drag a region with slurp, capture with
  # grim, run English-only tesseract (~15 MiB vs ~1 GiB for all 129 languages),
  # copy to clipboard, and toast a preview via Noctalia v5.
  screenOcr = pkgs.writeShellApplication {
    name = "screen-ocr";
    runtimeInputs = [
      config.programs.noctalia.package
      pkgs.grim
      pkgs.slurp
      (pkgs.tesseract.override { enableLanguages = [ "eng" ]; })
      pkgs.wl-clipboard
      pkgs.gawk
      pkgs.gnused
      pkgs.coreutils
    ];
    text = builtins.readFile ./scripts/screen-ocr.sh;
  };

  # Scrub cached session secrets before suspend/hibernate (#291) or on demand
  # (`lock-secrets --all` also locks the GNOME login keyring).
  lockSecrets = pkgs.writeShellApplication {
    name = "lock-secrets";
    runtimeInputs = [
      config.programs.noctalia.package
      pkgs.openssh
      pkgs.libsecret
      pkgs.wl-clipboard
    ];
    text = builtins.readFile ./scripts/lock-secrets.sh;
  };
in
{
  my.scripts = {
    inherit
      wishlistTailscale
      wishlistTailscaleSetup
      suspendUnlessOnAc
      idleTimeouts
      launchOrFocus
      openLink
      systemMenu
      keepawake
      osUpdate
      osDiff
      agentStatusline
      githubMcp
      voxtypePostprocess
      quickAsk
      localsendShare
      usbguardNotify
      usbguardMenu
      screenOcr
      lockSecrets
      ;
  };

  # Watch USBGuard IPC events in graphical sessions and show a Noctalia
  # notification whenever a newly attached device is blocked (#254). Guarded
  # on `osConfig.services.usbguard.enable` so hosts without USBGuard no-op.
  systemd.user.services.usbguard-notifier = lib.mkIf osConfig.services.usbguard.enable {
    Unit = {
      Description = "Notify via Noctalia when USBGuard blocks a USB device";
      After = [ "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.usbguard}/bin/usbguard watch -w -e ${lib.getExe usbguardNotify}";
      Restart = "on-failure";
      RestartSec = 3;
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
