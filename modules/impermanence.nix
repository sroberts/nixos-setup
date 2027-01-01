# Reusable opt-in impermanence module (ephemeral Btrfs root + declarative
# `/persist` state allowlist; #211).
#
# Disabled by default (`fleet.impermanence.enable = false`) so existing ext4
# hosts (`sjr-fw13`, `sjr-outpost`) are unaffected until explicitly migrated or
# provisioned fresh via `disko/*.nix` + `nixos-anywhere`. See `provisioning.md`.
{
  config,
  inputs,
  lib,
  ...
}:
let
  cfg = config.fleet.impermanence;
in
{
  imports = [
    inputs.impermanence.nixosModules.impermanence
  ];

  options.fleet.impermanence = {
    enable = lib.mkEnableOption "ephemeral root with declarative /persist allowlist";

    persistPath = lib.mkOption {
      type = lib.types.str;
      default = "/persist";
      description = "Mountpoint holding persistent state across ephemeral reboots.";
    };

    rollback = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Roll the Btrfs `@root` subvolume back to `@root-blank` on every boot
          in initrd, archiving previous roots under `@old_roots/` for 30 days.
          Disable in non-Btrfs VMs or during initial migration dry-runs.
        '';
      };

      device = lib.mkOption {
        type = lib.types.str;
        default = "/dev/mapper/cryptroot";
        description = "Block device containing the Btrfs filesystem with `@root` and `@root-blank`.";
      };

      retentionDays = lib.mkOption {
        type = lib.types.ints.positive;
        default = 30;
        description = "Days to retain archived `@old_roots/*` snapshots before pruning at boot.";
      };
    };

    extraDirectories = lib.mkOption {
      type = lib.types.listOf lib.types.anything;
      default = [ ];
      description = "Per-host directories appended to the shared `/persist` allowlist.";
    };

    extraFiles = lib.mkOption {
      type = lib.types.listOf lib.types.anything;
      default = [ ];
      description = "Per-host files appended to the shared `/persist` allowlist.";
    };
  };

  config = lib.mkIf cfg.enable {
    # Required for optional user-level Home Manager persistence mounts.
    programs.fuse.userAllowOther = true;

    # Ensure `/persist` is mounted early enough for `/etc/machine-id` and SSH
    # host keys before stage-2 starts services.
    fileSystems.${cfg.persistPath}.neededForBoot = lib.mkDefault true;

    # Roll `@root` back to `@root-blank` in initrd before mounting `/`.
    # Archives the previous root under `@old_roots/<timestamp>` and prunes
    # snapshots older than `retentionDays`, so accidental omissions from the
    # persist allowlist remain recoverable for 30 days.
    # Uses `boot.initrd.systemd.services` on systemd stage-1 (NixOS 26.05+
    # default) and falls back to `boot.initrd.postDeviceCommands` on scripted
    # stage-1 hosts.
    boot.initrd = lib.mkIf cfg.rollback.enable (
      let
        rollbackScript = ''
          mkdir -p /btrfs_tmp
          mount -t btrfs "${cfg.rollback.device}" /btrfs_tmp

          if [[ -e /btrfs_tmp/@root ]]; then
            mkdir -p /btrfs_tmp/@old_roots
            timestamp=$(date --date="@$(stat -c %Y /btrfs_tmp/@root)" "+%Y-%m-%d_%H:%M:%S")
            mv /btrfs_tmp/@root "/btrfs_tmp/@old_roots/$timestamp"
          fi

          delete_subvolume_recursively() {
            IFS=$'\n'
            for i in $(btrfs subvolume list -o "$1" | cut -f 9- -d ' '); do
              delete_subvolume_recursively "/btrfs_tmp/$i"
            done
            btrfs subvolume delete "$1"
          }

          for i in $(find /btrfs_tmp/@old_roots/ -maxdepth 1 -mtime +${toString cfg.rollback.retentionDays}); do
            delete_subvolume_recursively "$i"
          done

          if [[ -e /btrfs_tmp/@root-blank ]]; then
            btrfs subvolume snapshot /btrfs_tmp/@root-blank /btrfs_tmp/@root
          else
            btrfs subvolume create /btrfs_tmp/@root
          fi

          umount /btrfs_tmp
        '';
      in
      lib.mkMerge [
        (lib.mkIf config.boot.initrd.systemd.enable {
          systemd.services.rollback-btrfs-root = {
            description = "Rollback Btrfs @root subvolume to @root-blank";
            wantedBy = [ "initrd.target" ];
            after = [ "initrd-root-device.target" ];
            before = [ "sysroot.mount" ];
            unitConfig.DefaultDependencies = "no";
            serviceConfig.Type = "oneshot";
            script = rollbackScript;
          };
        })
        (lib.mkIf (!config.boot.initrd.systemd.enable) {
          postDeviceCommands = lib.mkAfter rollbackScript;
        })
      ]
    );

    # Generous shared persist allowlist covering system identity, networking,
    # host defense, backups, and desktop/server services. `/home` stays on its
    # own persistent `@home` subvolume by default; per-host extras go in
    # `fleet.impermanence.extraDirectories` / `extraFiles`.
    environment.persistence.${cfg.persistPath} = {
      hideMounts = true;
      directories = [
        "/etc/nixos"
        {
          directory = "/etc/ssh";
          mode = "0755";
        }
        {
          directory = "/etc/canary";
          mode = "0700";
        }
        {
          directory = "/etc/restic";
          mode = "0700";
        }
        {
          directory = "/etc/NetworkManager/system-connections";
          mode = "0700";
        }
        "/var/log"
        "/var/lib/nixos"
        "/var/lib/systemd/coredump"
        "/var/lib/tailscale"
        "/var/lib/bluetooth"
        "/var/lib/fprint"
        "/var/lib/upower"
        "/var/lib/ollama"
        "/var/lib/docker"
        "/var/lib/sbctl"
        "/var/lib/noctalia-greeter"
      ]
      ++ cfg.extraDirectories;

      files = [
        "/etc/machine-id"
      ]
      ++ cfg.extraFiles;
    };
  };
}
