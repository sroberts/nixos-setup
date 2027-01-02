# Headless server profile (Raspberry Pi, NUC, VPS, etc.).
#
# Pairs with profiles/base.nix (imported automatically by flake.nix) and a
# lightweight CLI-only home-manager config (profiles/home-server.nix). Keeps
# disk wear and memory footprint low for small always-on hardware: no GUI,
# audio, Bluetooth, or Docker unless a specific host opts in.
{
  lib,
  pkgs,
  ...
}:

{
  home-manager.users.sroberts = import ./home-server.nix;

  ############################################################
  # Networking & SSH
  ############################################################
  # NetworkManager handles both Ethernet and Wi-Fi (via `nmcli` / `nmtui`)
  # without hardcoding interface names or Wi-Fi credentials in this public repo.
  networking.networkmanager.enable = true;
  users.users.sroberts.extraGroups = [ "networkmanager" ];

  # Open port 22 on LAN in addition to tailscale0 (profiles/base.nix). A
  # headless server has no local console on first boot — you need LAN SSH to
  # run `sudo tailscale up`, and as a fallback if Tailscale ever drops. Auth
  # remains key-only (no passwords, no root). Override to `false` per-host once
  # Tailscale is up if you want tailnet-only SSH.
  services.openssh.openFirewall = lib.mkDefault true;

  # Publish this host's name over mDNS (`sjr-outpost.local`) so a newly booted
  # headless Pi is easy to find on the LAN without hunting through router DHCP
  # leases. Avahi itself + .local resolution are enabled in profiles/base.nix.
  services.avahi.settings.publish = {
    disable-publishing = false;
    publish-addresses = true;
  };

  ############################################################
  # Memory, storage & SD-card longevity
  ############################################################
  # Compressed in-RAM swap: absorbs brief memory spikes from supervised
  # services without hammering an SD card or needing a swap partition.
  zramSwap.enable = true;

  # Cap systemd journal size so verbose logs cannot fill a small SD card.
  services.journald.settings.Journal.SystemMaxUse = "256M";

  # Weekly TRIM for USB SSDs (harmless no-op on SD cards without discard).
  services.fstrim.enable = true;

  # Skip building the offline NixOS HTML manual on headless servers.
  documentation.nixos.enable = false;

  ############################################################
  # Headless resilience defaults (adopted from nix-community/srvos; #297)
  ############################################################
  # Clean /tmp on reboot and prevent headless servers from suspending or
  # halting at an unreachable local emergency-mode prompt.
  boot.tmp.cleanOnBoot = true;
  systemd = {
    enableEmergencyMode = false;
    sleep.settings.Sleep = {
      AllowSuspend = "no";
      AllowHibernation = "no";
    };
    # Hardware watchdog: auto-reboot if systemd/kernel hangs on a headless box.
    settings.Manager = {
      RuntimeWatchdogSec = lib.mkDefault "15s";
      RebootWatchdogSec = lib.mkDefault "30s";
    };
  };

  ############################################################
  # Compatibility for prebuilt Linux binaries
  ############################################################
  # Static Go binaries (like Outpost itself) need nothing here, but enabling
  # nix-ld lets dynamically linked prebuilt binaries installed under Outpost
  # (`outpost add <github-url>`) run cleanly on NixOS without patching.
  programs.nix-ld.enable = true;

  # Alert on unexpected sudo/su privilege escalation on headless servers
  # (inert until PRIVESC_TOKEN_URL is configured via `sudo canary-setup`).
  services.canary.watchPrivilegeEscalation = true;

  ############################################################
  # Server CLI utilities
  ############################################################
  environment.systemPackages = with pkgs; [
    gh # lets `outpost add` fetch private GitHub releases via `gh auth login`
    gnutar
    gzip
    htop
    tmux
  ];
}
