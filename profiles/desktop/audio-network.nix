# Desktop audio (PipeWire), networking, firewall openings (tally, LocalSend),
# and Bluetooth.
{ lib, ... }:
{
  ############################################################
  # Audio (PipeWire)
  ############################################################
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
    wireplumber.enable = true;
  };

  ############################################################
  # Networking, Bluetooth, LocalSend
  ############################################################
  networking.networkmanager.enable = true;
  # Keep port 22 closed on Wi-Fi/LAN; sshd is reachable on tailscale0 only
  # (opened in profiles/base.nix).
  services.openssh.openFirewall = lib.mkDefault false;
  # tally's browser pad (`tally serve --web`): HTTPS on 47825, reached by this
  # machine's MagicDNS name, so it opens on the tailnet only. Sign-in is a
  # password (`tally web`), so the open port alone grants nothing. Port 22
  # (sshd) is opened on tailscale0 in profiles/base.nix.
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 47825 ];
  # tally's soft-pad listener (systemd.user.services.tally in home.nix runs
  # `tally serve --remote --web`): TLS WebSocket on 47824 for paired vibepad
  # phones, plus mDNS on 5353 so the phone can find the laptop via Bonjour
  # (_tally._tcp) when its address changes. Auth is the pinned cert + token
  # from `tally pair`, so the open port alone grants nothing.
  networking.firewall.allowedTCPPorts = [ 47824 ];
  networking.firewall.allowedUDPPorts = [ 5353 ];
  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;
  # Fingerprint hardware (fprintd + PAM hooks) is host-specific — see
  # hosts/sjr-fw13/default.nix.

  # LocalSend (AirDrop-style file sharing on the local network). The module
  # installs the app (so it is not in systemPackages) and, with openFirewall
  # (its default, spelled out here), opens port 53317 on TCP and UDP on every
  # interface: UDP multicast for discovery and TCP for the transfer. That
  # covers Wi-Fi/LAN as well as the tailnet. Nothing is listening on that port
  # unless the LocalSend window is open.
  programs.localsend = {
    enable = true;
    openFirewall = true;
  };
}
