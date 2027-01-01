# NixOS module for Outpost (https://github.com/sroberts/outpost) — a small Go
# daemon that supervises local services and gives each one a Tailscale identity
# and optional login gateway.
#
# Packaging note:
#   Outpost publishes static, cgo-free release binaries for linux-amd64 and
#   linux-arm64 with a SHA256SUMS file and GitHub build provenance attestations.
#   We pin the release binary directly rather than building from source:
#     1. Upstream's go.mod tracks a newer Go point release (1.27.4) than
#        nixpkgs' default toolchain, so building from source on a Raspberry Pi 4
#        would first bootstrap Go from source on ARM64.
#     2. The binary is completely static (pure Go SQLite + tsnet), so there are
#        zero dynamic library dependencies to patch.
#     3. `outpost update --self` explicitly detects `/nix/store/` as a package
#        manager path and refuses to overwrite it, keeping Nix as the source of
#        truth for Outpost itself (apps under ~/.outpost/bin/ still update via
#        `outpost update`).
#
# Version bump:
#   Check https://github.com/sroberts/outpost/releases/latest, update `version`
#   below, and convert the two linux entries in the release's SHA256SUMS to SRI:
#     nix hash convert --hash-algo sha256 --to sri <hex>
{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.services.outpost;

  outpostTarget =
    {
      x86_64-linux = "linux-amd64";
      aarch64-linux = "linux-arm64";
    }
    .${pkgs.stdenv.hostPlatform.system}
      or (throw "outpost: no upstream build for ${pkgs.stdenv.hostPlatform.system}");

  defaultPackage = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "outpost";
    version = "0.9.11";

    src = pkgs.fetchurl {
      url = "https://github.com/sroberts/outpost/releases/download/v${finalAttrs.version}/outpost-${outpostTarget}";
      hash =
        {
          x86_64-linux = "sha256-SreQnC07xrv8bkaNBg2+v67SsMxVOW7+RKb4Z5Q38W4=";
          aarch64-linux = "sha256-/3UFUNSyf5f7RXBYBa7sBUqlj64jyLtezx1l4wSqGVM=";
        }
        .${pkgs.stdenv.hostPlatform.system};
    };

    dontUnpack = true;
    dontBuild = true;

    installPhase = ''
      runHook preInstall
      install -Dm755 "$src" "$out/bin/outpost"
      runHook postInstall
    '';

    meta = {
      description = "Lightweight service supervisor with per-service Tailscale identities and login gateway";
      homepage = "https://github.com/sroberts/outpost";
      license = lib.licenses.mit;
      platforms = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      mainProgram = "outpost";
    };
  });
in
{
  options.services.outpost = {
    enable = lib.mkEnableOption "Outpost service supervisor daemon";

    package = lib.mkOption {
      type = lib.types.package;
      default = defaultPackage;
      description = "Outpost package to run and install on PATH.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "sroberts";
      description = ''
        User account that owns the Outpost daemon and all supervised services.
        Running as the interactive user lets `outpost list`, `outpost logs`,
        `outpost add`, and `outpost tui` work directly against `~/.outpost`
        without sudo or `--home`.
      '';
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "users";
      description = "Primary group for the Outpost daemon.";
    };

    home = lib.mkOption {
      type = lib.types.str;
      default = "/home/${cfg.user}/.outpost";
      defaultText = lib.literalExpression ''"/home/''${config.services.outpost.user}/.outpost"'';
      description = "Outpost root directory (`--home`).";
    };

    extraArgs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Extra arguments appended to `outpost --home <home> serve`.";
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = "Additional environment variables passed to `outpost.service`.";
    };

    extraReadWritePaths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional writable paths granted inside the systemd sandbox for supervised apps.";
    };

    backup = {
      enable = lib.mkEnableOption "scheduled daily `outpost backup` systemd timer";

      dates = lib.mkOption {
        type = lib.types.str;
        default = "*-*-* 03:30:00";
        description = "systemd OnCalendar schedule for `outpost-backup.timer`.";
      };
    };
  };

  config =
    let
      # Shared systemd sandboxing (#218, mirroring modules/canary.nix).
      # Confines Outpost and any supervised app release to `cfg.home` (plus
      # private /tmp and any explicit `extraReadWritePaths`). `ProtectHome` is
      # deliberately NOT enabled because `cfg.home` defaults under `/home` and
      # `outpost add` invokes `gh`, which reads `~/.config/gh/`.
      sandboxConfig = {
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ReadWritePaths = [ cfg.home ] ++ cfg.extraReadWritePaths;
        PrivateTmp = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        LockPersonality = true;
        RestrictRealtime = true;
        RestrictSUIDSGID = true;
      };
    in
    lib.mkIf cfg.enable {
      # Put `outpost` on PATH so CLI/TUI commands match the exact binary the
      # daemon runs (required by `outpost daemon restart`).
      environment.systemPackages = [ cfg.package ];

      # Ensure the Outpost home directory exists with owner-only permissions
      # before the daemon starts (`outpost.sock`, `auth.db`, `secrets.db`,
      # `config.toml` all live here).
      systemd.tmpfiles.rules = [
        "d ${cfg.home} 0700 ${cfg.user} ${cfg.group} -"
      ];

      # Matches upstream's `internal/autostart/systemd.go` contract:
      #   - Unit name is `outpost.service` (system scope, starts at boot).
      #   - `ExecStart` passes `--home <dir>` directly (NOT via a wrapper script)
      #     so `outpost daemon restart` can parse `/etc/systemd/system/outpost.service`
      #     and drive restarts cleanly.
      #   - `KillMode=mixed` + `TimeoutStopSec=60` sends SIGTERM to the daemon
      #     alone so it can stop supervised services cleanly before systemd
      #     escalates to SIGKILL.
      systemd.services.outpost = {
        description = "Outpost service supervisor";
        documentation = [ "https://github.com/sroberts/outpost" ];
        after = [
          "network-online.target"
          "tailscaled.service"
        ];
        wants = [ "network-online.target" ];
        wantedBy = [ "multi-user.target" ];

        # Disable systemd's restart rate limit so `Restart=always` never gives up.
        unitConfig.StartLimitIntervalSec = 0;

        # Tools the daemon may shell out to (`gh` for private GitHub releases in
        # `outpost add` / portal Add App, `tar`/`gzip` for archive extraction).
        path = with pkgs; [
          coreutils
          gh
          git
          gnutar
          gzip
        ];

        inherit (cfg) environment;

        serviceConfig = sandboxConfig // {
          Type = "simple";
          User = cfg.user;
          Group = cfg.group;
          WorkingDirectory = cfg.home;
          ExecStart = lib.concatStringsSep " " (
            [
              "${lib.getExe cfg.package}"
              "--home"
              cfg.home
              "serve"
            ]
            ++ cfg.extraArgs
          );
          Restart = "always";
          RestartSec = 5;
          KillMode = "mixed";
          KillSignal = "SIGTERM";
          TimeoutStopSec = 60;
          StandardOutput = "journal";
          StandardError = "journal";
          SyslogIdentifier = "outpost";
        };
      };

      # Optional scheduled backup timer (`outpost backup` archives each service's
      # storage directory into `<home>/backups/<service>/<timestamp>.tar.gz`).
      systemd.services.outpost-backup = lib.mkIf cfg.backup.enable {
        description = "Outpost scheduled service backups";
        after = [ "outpost.service" ];
        requires = [ "outpost.service" ];
        serviceConfig = sandboxConfig // {
          Type = "oneshot";
          User = cfg.user;
          Group = cfg.group;
          WorkingDirectory = cfg.home;
          ExecStart = "${lib.getExe cfg.package} --home ${cfg.home} backup";
          SyslogIdentifier = "outpost-backup";
        };
      };

      systemd.timers.outpost-backup = lib.mkIf cfg.backup.enable {
        description = "Run Outpost service backups on a schedule";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = cfg.backup.dates;
          Persistent = true;
        };
      };
    };
}
