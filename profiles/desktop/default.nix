# Desktop / workstation profile (niri + Umbriel + Noctalia, PipeWire, GUI apps,
# Docker, Ollama, USB restic backups, full home.nix).
#
# Shared across graphical machines; hardware-specific bits (disk UUIDs,
# nixos-hardware model module, hibernation swap UUIDs) stay in hosts/<name>/.
{
  imports = [
    ./boot-power.nix
    ./backup.nix
    ./audio-network.nix
    ./greeter.nix
    ./ollama.nix
    ./apps.nix
    ./security.nix
    ../../modules/voxtype-hotkey.nix
  ];

  home-manager.users.sroberts = import ../../home.nix;

  ############################################################
  # Isolated voxtype push-to-talk hotkey relay (#227)
  ############################################################
  # Replaces `input` group membership on `sroberts` so ordinary user processes
  # (including AI coding agents) cannot read raw keystrokes from `/dev/input/*`.
  services.voxtype-hotkey.enable = true;

  ############################################################
  # User groups (desktop/hardware additions to profiles/base.nix)
  ############################################################
  users.users.sroberts.extraGroups = [
    "networkmanager"
    "video"
  ];
}
