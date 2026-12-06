# Hardware configuration for sjr-outpost (Raspberry Pi 4, aarch64-linux).
#
# Matches the standard NixOS official aarch64 SD-image layout (`NIXOS_SD` ext4
# root partition booted via U-Boot + extlinux), which works on both an SD card
# and a USB SSD flashed from the official NixOS Pi 4 image.
#
# If you partition the drive manually or use a different filesystem/label,
# replace this file with the output of `nixos-generate-config --show-hardware-config`
# on the Pi and commit it.
{
  lib,
  modulesPath,
  ...
}:

{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  # Ensure USB SSD / UAS boot works in initrd alongside raspberry-pi-4's
  # pcie-brcmstb and reset-raspberrypi modules.
  boot.initrd.availableKernelModules = [
    "uas"
    "usb_storage"
    "xhci_pci"
  ];

  fileSystems."/" = {
    device = "/dev/disk/by-label/NIXOS_SD";
    fsType = "ext4";
  };

  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";
}
