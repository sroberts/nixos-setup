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
  ];

  home-manager.users.sroberts = import ../../home.nix;

  ############################################################
  # User groups (desktop/hardware additions to profiles/base.nix)
  ############################################################
  users.users.sroberts.extraGroups = [
    "networkmanager"
    "docker"
    "video"
    # evdev access for voxtype's Right Ctrl push-to-talk listener
    # (services.voxtype in home.nix). Note what it grants: any process
    # running as this user can read raw keyboard events.
    "input"
  ];
}
