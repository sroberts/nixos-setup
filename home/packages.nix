# User-level packages installed into the Home Manager profile.
{
  config,
  inputs,
  pkgs,
  ...
}:
{
  ############################################################
  # CLI / TUI tools
  ############################################################
  home.packages = with pkgs; [
    # From the bootstrap script
    neovim
    typst
    yara-x # binary is `yr`
    cyberchef # ships both `cyberchef` launcher and cyberchef.desktop (#213)
    gum
    crush # charmbracelet/crush

    # keepawake (let block) — `keepawake <cmd…>` holds off sleep and
    # lid-close suspend while a long job runs, without blocking the lock.
    config.my.scripts.keepawake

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
    config.my.scripts.wishlistTailscale
    config.my.scripts.wishlistTailscaleSetup
    # On PATH too (the desktop entries call it by store path) so binds,
    # launch-or-focus and the shell can open a web app the same way.
    config.my.scripts.webappLaunch
    config.my.scripts.quickAsk
    config.my.scripts.localsendShare
    config.my.scripts.usbguardMenu
    config.my.scripts.screenOcr
    config.my.scripts.lockSecrets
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
    # Workaround: nixpkgs enabled pythonMetadataCheckPhase, which fails on
    # q-text-as-data because its upstream metadata uses project name `q` rather
    # than `q-text-as-data`. Drop once nixpkgs fixes its recipe.
    (q-text-as-data.overrideAttrs {
      pythonMetadataCheckPhase = ":";
    })
    qq
    jsongrep # binary is `jg`; replaces manual pipx install (#225)
    playdate-sdk # PlaydateSimulator + pdc + pdutil; replaces manual download (#225)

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
    config.my.scripts.agentStatusline

    # ogulcancelik/herdr — terminal workspace manager for AI coding agents
    # (panes, sessions that survive detach). Tag-pinned in flake.nix to
    # match the herdr server version; bump by editing the tag there.
    inputs.herdr.packages.${pkgs.stdenv.hostPlatform.system}.default

    # herdr.dev desktop app + its agent server. Separate programs from the
    # TUI above; see the long note in the let block for why these are
    # prebuilt and how self-update is kept switched off.
    herdr-app
    herdr-core

    # sroberts/tally — vibepad daemon for herdr (pkgs/tally.nix via overlay).
    # Runs via systemd.user.services.tally in home/ai.nix.
    tally

    # Update & fleet deploy tooling (see os-update / os-diff in home/scripts.nix;
    # nh itself is programs.nh in profiles/base.nix). On PATH so they work by
    # hand too:
    #   nom build .#…          readable build progress (nix-output-monitor)
    #   nvd diff OLD NEW       package-level diff of two system closures
    #   deploy .#sjr-outpost   push-deploy aarch64 fleet hosts with magicRollback
    nix-output-monitor
    nvd
    deploy-rs
    config.my.scripts.osUpdate
    config.my.scripts.osDiff
  ];

  # Shadow upstream LocalSend.desktop so launching LocalSend from Noctalia's
  # launcher goes through `localsend-share` (opens port 53317 on demand and
  # closes it when LocalSend exits).
  xdg.desktopEntries.LocalSend = {
    name = "LocalSend";
    genericName = "File Transfer";
    comment = "Open source cross-platform alternative to AirDrop";
    exec = "${config.my.scripts.localsendShare}/bin/localsend-share %U";
    icon = "localsend";
    categories = [
      "GTK"
      "FileTransfer"
      "Network"
      "Utility"
    ];
    settings = {
      Keywords = "Sharing;LAN;Files";
      StartupNotify = "true";
      StartupWMClass = "org.localsend.localsend_app";
    };
  };
}
