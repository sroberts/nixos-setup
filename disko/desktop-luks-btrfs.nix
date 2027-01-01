# Declarative desktop/laptop disk layout for `disko` + `nixos-anywhere` (#211):
#   - GPT ESP (`/boot`, 1 GiB, owner-only `fmask=0077,dmask=0077`)
#   - LUKS2 encrypted container (`cryptroot`, TRIM enabled)
#   - Btrfs subvolumes: `@root`, `@root-blank` (read-only blank snapshot for
#     wipe-on-boot impermanence), `@nix` (`noatime`), `@persist`, `@home`,
#     and `@swap` (hibernation-capable swapfile).
#
# Opt-in per host: import `inputs.disko.nixosModules.disko`, this file, and
# `../../modules/impermanence.nix`, then set `fleet.disko.device` and
# `fleet.disko.swapSize`. See `provisioning.md`.
{
  config,
  lib,
  ...
}:
let
  cfg = config.fleet.disko;
in
{
  options.fleet.disko = {
    device = lib.mkOption {
      type = lib.types.str;
      default = "/dev/nvme0n1";
      description = "Target block device formatted by disko (use /dev/disk/by-id/... on multi-disk hosts).";
    };

    swapSize = lib.mkOption {
      type = lib.types.str;
      default = "64G";
      description = "Hibernation swapfile size inside the encrypted `@swap` subvolume (set >= RAM).";
    };
  };

  config.disko.devices.disk.main = {
    type = "disk";
    inherit (cfg) device;
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [
              "fmask=0077"
              "dmask=0077"
            ];
          };
        };

        luks = {
          size = "100%";
          content = {
            type = "luks";
            name = "cryptroot";
            settings.allowDiscards = true;
            content = {
              type = "btrfs";
              extraArgs = [ "-f" ];
              # Capture a read-only blank snapshot of `@root` immediately after
              # creation so `modules/impermanence.nix` can roll back to it on
              # every boot.
              postCreateHook = ''
                MNTPOINT=$(mktemp -d)
                mount -t btrfs /dev/mapper/cryptroot "$MNTPOINT"
                trap 'umount "$MNTPOINT"; rm -rf "$MNTPOINT"' EXIT
                btrfs subvolume snapshot -r "$MNTPOINT/@root" "$MNTPOINT/@root-blank"
              '';
              subvolumes = {
                "@root" = {
                  mountpoint = "/";
                  mountOptions = [
                    "compress=zstd"
                    "noatime"
                  ];
                };
                "@nix" = {
                  mountpoint = "/nix";
                  mountOptions = [
                    "compress=zstd"
                    "noatime"
                  ];
                };
                "@persist" = {
                  mountpoint = "/persist";
                  mountOptions = [
                    "compress=zstd"
                    "noatime"
                  ];
                };
                "@home" = {
                  mountpoint = "/home";
                  mountOptions = [
                    "compress=zstd"
                    "noatime"
                  ];
                };
                "@swap" = {
                  mountpoint = "/.swapvol";
                  swap.swapfile.size = cfg.swapSize;
                };
              };
            };
          };
        };
      };
    };
  };
}
