# Declarative headless server disk layout for `disko` + `nixos-anywhere` (#211):
#   - GPT ESP (`/boot`, 512 MiB)
#   - Btrfs subvolumes: `@root`, `@root-blank` (read-only blank snapshot for
#     wipe-on-boot impermanence), `@nix` (`noatime`), `@persist`, and `@home`.
#
# Opt-in per host: import `inputs.disko.nixosModules.disko`, this file, and
# `../../modules/impermanence.nix` (with `fleet.impermanence.rollback.device =
# "/dev/disk/by-partlabel/disk-main-root"`). See `provisioning.md`.
{
  config,
  lib,
  ...
}:
let
  cfg = config.fleet.disko;
in
{
  options.fleet.disko.device = lib.mkOption {
    type = lib.types.str;
    default = "/dev/sda";
    description = "Target block device formatted by disko (use /dev/disk/by-id/... on multi-disk hosts).";
  };

  config.disko.devices.disk.main = {
    type = "disk";
    inherit (cfg) device;
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "512M";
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

        root = {
          size = "100%";
          content = {
            type = "btrfs";
            extraArgs = [ "-f" ];
            postCreateHook = ''
              MNTPOINT=$(mktemp -d)
              mount -t btrfs /dev/disk/by-partlabel/disk-main-root "$MNTPOINT"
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
            };
          };
        };
      };
    };
  };
}
