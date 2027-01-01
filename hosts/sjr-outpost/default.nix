# Per-host module for sjr-outpost — a headless Raspberry Pi 4 (aarch64-linux)
# server running Outpost (https://github.com/sroberts/outpost).
#
# Everything machine-specific lives in this directory:
#   - hardware-configuration.nix : filesystem layout + aarch64-linux platform
#   - this file                  : hostname, raspberry-pi-4 hardware module,
#                                  binary-cached mainline kernel, server profile,
#                                  and the declarative Outpost service
#   - README.md                  : Raspberry Pi 4 bootstrap & Outpost setup steps
{
  inputs,
  pkgs,
  ...
}:
{
  imports = [
    ./hardware-configuration.nix
    inputs.nixos-hardware.nixosModules.raspberry-pi-4
    ../../profiles/server.nix
    ../../modules/outpost.nix
  ];

  networking.hostName = "sjr-outpost";

  # Use nixpkgs' binary-cached mainline LTS kernel (6.18.x) instead of
  # nixos-hardware's vendor raspberrypi/linux kernel. nixos-hardware builds its
  # vendor kernel from source via `buildLinux`, which misses cache.nixos.org
  # and takes hours (or OOMs) on a Pi 4. Mainline Linux has full headless Pi 4
  # support (genet Ethernet, brcmfmac Wi-Fi, XHCI/USB SSD, SD, thermal) and
  # satisfies raspberry-pi-4's >=6.1 assertion directly from the binary cache.
  # Drop this override only if you specifically need downstream Pi-only DT
  # overlays (e.g. camera ISP or hardware video decode).
  boot.kernelPackages = pkgs.linuxPackages;

  # Match sjr-fw13's 10-generation boot menu cap so old kernels/initrds don't
  # accumulate on the SD card or USB SSD.
  boot.loader.generic-extlinux-compatible.configurationLimit = 10;

  # Allow push-deploys from sjr-fw13 (`deploy .#sjr-outpost` / `nh os switch
  # -H sjr-outpost --target-host sroberts@sjr-outpost`; #180) to copy locally
  # built aarch64 store paths over SSH without signature rejection.
  nix.settings.trusted-users = [
    "root"
    "@wheel"
  ];

  # Outpost service supervisor + daily scheduled service backups.
  # Runs as `sroberts` with home at `/home/sroberts/.outpost` so `outpost` CLI
  # and TUI commands work directly over SSH without sudo or `--home`.
  services.outpost = {
    enable = true;
    backup.enable = true;
  };

  # Target directory for daily Tailscale SFTP restic backups pushed from
  # desktop hosts (`services.restic.backups.outpost` in profiles/desktop/backup.nix).
  systemd.tmpfiles.rules = [
    "d /home/sroberts/backups/restic 0750 sroberts users -"
  ];
}
