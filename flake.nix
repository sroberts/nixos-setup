{
  description = "Scott's NixOS machines — multi-host flake (desktops/laptops + headless ARM/x86 servers)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixos-hardware.url = "github:NixOS/nixos-hardware/master";

    # niri — compositor packages + NixOS/home-manager modules.
    #
    # This is niri-nix, NOT sodiboo/niri-flake. The swap happened because
    # niri-flake's main has not moved since 2026-08-04 and cost us real
    # breakage twice: it pins `libdisplay-info_0_2`, which nixpkgs removed, so
    # it cannot follow our nixpkgs at all; and not following meant niri linked
    # a different glibc from the system mesa it dlopens, which black-screened
    # login after a nixpkgs bump. The standing fix for that — rebuilding niri
    # from nixpkgs' recipe with niri-flake's source — is no longer needed.
    #
    # niri-nix builds against `libdisplay-info_0_3`, so it follows our nixpkgs
    # cleanly: one nixpkgs in the closure, and niri/mesa/glibc stay in lockstep
    # by construction rather than by workaround. It also tracks niri daily
    # (source 2026-10-26 vs niri-flake's 2026-08-02), which picks up upstream's
    # removal of the deprecated `systemctl --user import-environment` call.
    #
    # Trade-off: following nixpkgs forfeits niri-nix.cachix.org, so niri builds
    # from source — exactly the cost we already paid under niri-flake. Keeping
    # glibc aligned is worth more than the cache.
    #
    # Option namespaces differ from niri-flake: NixOS side is still
    # `programs.niri.*`, but home-manager moved to
    # `wayland.windowManager.niri.*` (see home.nix).
    niri = {
      url = "git+https://codeberg.org/BANanaD3V/niri-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # umbriel — Noctalia's own wlroots/SceneFX Wayland compositor, installed
    # side-by-side with niri (pick either from noctalia-greeter's session
    # menu / F3). Follows our nixpkgs for the same glibc/mesa lockstep reason
    # as niri above — this forfeits noctalia.cachix.org and builds from source,
    # keeping one nixpkgs in the closure.
    umbriel = {
      url = "github:noctalia-dev/umbriel";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # luciole — Noctalia's native Wayland file manager (replaces Nautilus).
    # Follows our nixpkgs to keep one nixpkgs in the closure (builds from
    # source rather than noctalia.cachix.org, same trade-off as niri/umbriel).
    luciole = {
      url = "github:noctalia-dev/luciole";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    noctalia = {
      # Pinned to a stable v5 tag (the v5 line renamed the home-manager module
      # from programs.noctalia-shell to programs.noctalia, swapped the ipc
      # surface for `noctalia msg`, and moved config to a declarative
      # config.toml). Bump by editing the tag below and re-verifying the
      # programs.noctalia options in home.nix still exist — a plain
      # `nix flake update noctalia` won't move a tag-pinned ref.
      url = "github:noctalia-dev/noctalia-shell/v5.8.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Pinned Noctalia plugin repositories (flake = false). Mounted read-only
    # via `programs.noctalia.settings.plugins.source` (`kind = "path"`) with
    # `auto_update = "none"`, so plugins are offline-safe, tracked in
    # flake.lock, and visible to build-time `noctalia config validate`.
    noctalia-official-plugins = {
      url = "github:noctalia-dev/official-plugins";
      flake = false;
    };
    noctalia-community-plugins = {
      url = "github:noctalia-dev/community-plugins";
      flake = false;
    };

    # noctalia-greeter — greetd greeter that mirrors Noctalia Shell's look.
    # Tracks main (no tagged releases yet). Bump with `nix flake update
    # noctalia-greeter`.
    noctalia-greeter = {
      url = "github:noctalia-dev/noctalia-greeter";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    claude-code-nix = {
      url = "github:sadjow/claude-code-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # rust-overlay — tracked explicitly so tag-pinned Rust inputs (herdr) don't
    # stay frozen on an old rust-overlay lockfile that emits nixpkgs stdenv
    # deprecation warnings (`stdenv.isLinux` / `stdenv.isDarwin`).
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Terminal workspace manager for AI coding agents (panes, sessions
    # that survive detach). Tag-pinned to keep client + server in lockstep;
    # bump by editing the `v0.9.x` in the URL below (plain `nix flake
    # update herdr` won't move a tag-pinned ref).
    herdr = {
      url = "github:ogulcancelik/herdr/v0.9.5";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.rust-overlay.follows = "rust-overlay";
    };

    # Hermes Agent (Nous Research). Upstream's own flake, in place of its
    # `curl … install.sh | bash` installer, which installs into ~ outside
    # Nix. Its home-manager module is imported in home.nix. Tag-pinned to a
    # release; bump by editing the tag. Fetched via GitHub's archive tarball URL
    # (codeload.github.com) instead of `github:` (api.github.com/repos/.../tarball)
    # to avoid intermittent HTTP 429s in CI (#216), and instead of `git+https`
    # because hermes-agent's `.gitattributes` (`*.ps1 eol=crlf`) hashes
    # differently between Nix 2.24 (git checkout in CI) and Nix 2.35 (libgit2).
    # home-manager is only used by upstream's checks, but following ours keeps
    # a second copy out of the lock file.
    hermes-agent = {
      url = "https://github.com/NousResearch/hermes-agent/archive/refs/tags/v0.23.3.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # nix-index-database — a prebuilt nix-index database (file → package
    # index of nixpkgs), rebuilt weekly upstream, plus a home-manager module
    # that wires it into `nix-locate`, zsh's command_not_found_handler and a
    # `comma` wrapper (see home.nix). The alternative is running `nix-index`
    # locally, which takes the better part of an hour and has to be redone
    # by hand to stay current.
    #
    # The database is pinned by flake.lock like any other input, so it only
    # moves when this input does: `nix flake update nix-index-database` (or
    # a plain `nix flake update`) picks up the newest weekly build. Following
    # our nixpkgs only affects the nix-index/comma binaries it wraps — the
    # database itself is a fixed-output download from upstream's releases.
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # treefmt-nix — single source of truth for `nix fmt` (formats the whole
    # tree with no file arguments) and `checks.<system>.formatting` (runs
    # nixfmt + statix + deadnix in `nix flake check` and CI).
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # LazyVim/starter — Neovim starter template copied once into ~/.config/nvim
    # on a fresh machine (kept writable so LazyVim can write lazy-lock.json).
    # Pinned in flake.lock instead of cloning from GitHub at switch time (#223).
    lazyvim-starter = {
      url = "github:LazyVim/starter";
      flake = false;
    };

    # deploy-rs — push-deploy remote fleet hosts (e.g. sjr-outpost from
    # sjr-fw13 via aarch64 binfmt) with automatic magicRollback if SSH drops
    # after activation (#180).
    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # disko — declarative disk partitioning for fresh hosts and nixos-anywhere
    # provisioning (opt-in via disko/*.nix; existing ext4 hosts stay untouched
    # until explicitly migrated; #211).
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # impermanence — declarative bind-mounts for state that survives ephemeral
    # wipe-on-boot roots (opt-in via modules/impermanence.nix; #211).
    impermanence = {
      url = "github:nix-community/impermanence";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # ── SECURE BOOT ────────────────────────────────────────────────
    # Uncomment to enable lanzaboote. Do this ONLY after the system is
    # installed and booting (see secure-boot.md). Enabling it before
    # enrolling keys will leave you unbootable if you flip Secure Boot on.
    # lanzaboote = {
    #   url = "github:nix-community/lanzaboote/v1.0.0";
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };
  };

  # Only the inputs referenced directly in this file are destructured; the rest
  # (niri, noctalia, noctalia-greeter, claude-code-nix, herdr, …) are reached
  # as `inputs.<name>` from profiles/*.nix, modules/*.nix, hosts/*, and home.nix
  # via specialArgs + extraSpecialArgs below.
  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      treefmt-nix,
      deploy-rs,
      ...
    }@inputs:
    let
      inherit (nixpkgs) lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      treefmtEval = lib.genAttrs systems (
        system: treefmt-nix.lib.evalModule nixpkgs.legacyPackages.${system} ./treefmt.nix
      );

      # Every directory under ./hosts is a machine. Drop in a new
      # hosts/<hostname>/ (a default.nix + its hardware-configuration.nix) and
      # it becomes nixosConfigurations.<hostname> automatically — no edit to
      # this file. Each host picks its own role profile (profiles/desktop.nix
      # or profiles/server.nix) and target architecture (nixpkgs.hostPlatform
      # in its hardware-configuration.nix). scripts/new-host.sh scaffolds one;
      # see hosts/README.md.
      hostNames = builtins.attrNames (
        lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./hosts)
      );

      # Local packages under ./pkgs/*.nix, auto-discovered and exposed both as
      # `overlays.default` (applied in `mkHost` so hosts and Home Manager read
      # them as `pkgs.<name>`) and as `packages.<system>.<name>` (`nix build
      # .#tally`, `nix flake check`, etc.; #239).
      pkgFiles = lib.filterAttrs (name: type: type == "regular" && lib.hasSuffix ".nix" name) (
        builtins.readDir ./pkgs
      );

      pkgNames = map (lib.removeSuffix ".nix") (builtins.attrNames pkgFiles);

      pkgsOverlay =
        final: _prev:
        lib.mapAttrs' (
          file: _: lib.nameValuePair (lib.removeSuffix ".nix" file) (final.callPackage ./pkgs/${file} { })
        ) pkgFiles;

      # Shared host builder. Every host gets profiles/base.nix and the
      # home-manager module; desktop vs. server specifics (niri, Noctalia,
      # full home.nix vs. lightweight CLI home-server.nix) are imported by the
      # host's chosen profile. Architecture is NOT hardcoded here — each host
      # declares `nixpkgs.hostPlatform` (x86_64-linux, aarch64-linux, …).
      mkHost =
        hostname:
        lib.nixosSystem {
          specialArgs = { inherit inputs; };
          modules = [
            { nixpkgs.overlays = [ self.overlays.default ]; }
            ./profiles/base.nix
            ./hosts/${hostname}

            home-manager.nixosModules.home-manager
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              # Move aside pre-existing unmanaged files instead of failing
              # activation on switch (#240).
              home-manager.backupFileExtension = "hm-bak";
              home-manager.extraSpecialArgs = { inherit inputs; };
              home-manager.sharedModules = [ ./modules/umbriel-validate.nix ];
            }
          ];
        };
    in
    {
      overlays.default = pkgsOverlay;

      # Self-contained modules another flake can import, e.g.
      #   inputs.quartermaster.url = "github:sroberts/quartermaster";
      #   imports = [ inputs.quartermaster.nixosModules.canary ];
      # The repo is public, so that fetch needs no token. This flake's own
      # hosts still build from the local clone and never take it as an input
      # (CONTRIBUTING.md). modules/impermanence.nix is left out: it imports
      # this flake's own `inputs.impermanence`, which a consumer lacks.
      nixosModules = {
        canary = ./modules/canary.nix;
        outpost = ./modules/outpost.nix;
        voxtype-hotkey = ./modules/voxtype-hotkey.nix;
      };
      homeModules.umbriel-validate = ./modules/umbriel-validate.nix;

      packages = lib.genAttrs systems (
        system:
        let
          pkgs = import nixpkgs {
            inherit system;
            overlays = [ self.overlays.default ];
          };
        in
        lib.genAttrs pkgNames (name: pkgs.${name})
      );

      nixosConfigurations = lib.genAttrs hostNames mkHost;

      # Remote push-deploy targets (`deploy .#sjr-outpost` from sjr-fw13; #180).
      # Built locally on sjr-fw13 (via boot.binfmt.emulatedSystems = ["aarch64-linux"])
      # and pushed over Tailscale/LAN SSH with automatic magicRollback if SSH
      # stops responding after activation.
      deploy = {
        autoRollback = true;
        magicRollback = true;
        nodes.sjr-outpost = {
          hostname = "sjr-outpost";
          sshUser = "sroberts";
          user = "root";
          remoteBuild = false;
          profiles.system.path = deploy-rs.lib.aarch64-linux.activate.nixos self.nixosConfigurations.sjr-outpost;
        };
      };

      # `nix fmt` formats the entire repo via treefmt-nix (nixfmt + statix +
      # deadnix); bare `nix fmt` now works with no file arguments.
      formatter = lib.genAttrs systems (system: treefmtEval.${system}.config.build.wrapper);

      # Flake apps (`nix run .#new-host -- [--profile desktop|server] <host>`).
      # Wrapping scripts/new-host.sh in writeShellApplication pins its runtime
      # tools and enforces shellcheck at build time (#226).
      apps = lib.genAttrs systems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          newHost = pkgs.writeShellApplication {
            name = "new-host";
            runtimeInputs = with pkgs; [
              coreutils
              git
              hostname
              util-linux
            ];
            text = builtins.readFile ./scripts/new-host.sh;
          };
        in
        {
          new-host = {
            type = "app";
            program = "${newHost}/bin/new-host";
            meta.description = "Scaffold a hosts/<hostname>/ directory for a fresh NixOS machine";
          };
        }
      );

      # Flake checks run by `nix flake check` and CI: formatting + static
      # analysis (nixfmt, statix, deadnix) on every system, plus NixOS VM
      # integration tests for the canary and Outpost modules (#221). Umbriel
      # config validation runs at build time via modules/umbriel-validate.nix
      # (not here, so CI doesn't compile niri/noctalia/umbriel from source).
      checks = lib.genAttrs systems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          formatting = treefmtEval.${system}.config.build.check self;
          canary-test = import ./tests/canary.nix { inherit pkgs; };
          outpost-test = import ./tests/outpost.nix { inherit pkgs; };
          impermanence-test = import ./tests/impermanence.nix { inherit pkgs inputs; };
        }
      );

      # Per-project dev environments — the Nix-native take on Omarchy's
      # dev-env installer / Bluefin's devcontainers. Instead of installing a
      # language toolchain globally, each project carries its own flake.nix
      # devShell, and direnv + nix-direnv (programs.direnv in home.nix) load it
      # on `cd`. Scaffold one into the current directory with:
      #
      #   nix flake init -t ~/nixos-setup#python    # or node / rust / go
      #
      # Each template is a minimal flake.nix devShell + an `.envrc` (`use
      # flake`) + a .gitignore that already excludes `.direnv/`. The template
      # flakes are standalone (their own nixpkgs input, their own flake.lock
      # on first use) — they do NOT follow this repo's nixpkgs, so a project
      # stays reproducible when cloned onto a machine without this config.
      #
      # On this machine, reference them by local path. Elsewhere,
      # `nix flake init -t github:sroberts/quartermaster#python` works too: the
      # repo is public, so the fetch needs no token.
      templates =
        let
          # Shared hint printed after `nix flake init`. In a git repo, flakes
          # only see tracked files, so flake.nix must be `git add`ed before
          # `direnv allow` can evaluate it. Nix renders this as Markdown (and
          # reflows plain lines), hence the fenced block.
          welcomeText = ''
            Dev shell scaffolded. Next:

            ```sh
            git add flake.nix .envrc .gitignore   # flakes only see tracked files
            direnv allow                          # load the shell now and on every cd
            ```
          '';
        in
        {
          python = {
            path = ./templates/python;
            description = "Python dev shell: python3 + uv (uv pinned to the Nix interpreter)";
            inherit welcomeText;
          };
          node = {
            path = ./templates/node;
            description = "Node.js dev shell: nodejs + pnpm";
            inherit welcomeText;
          };
          rust = {
            path = ./templates/rust;
            description = "Rust dev shell: cargo, rustc, rust-analyzer, clippy, rustfmt";
            inherit welcomeText;
          };
          go = {
            path = ./templates/go;
            description = "Go dev shell: go + gopls";
            inherit welcomeText;
          };
        };
    };
}
