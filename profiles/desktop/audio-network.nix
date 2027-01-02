# Desktop audio (PipeWire), networking, firewall openings (tally, LocalSend),
# and Bluetooth.
{ lib, pkgs, ... }:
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
  # NixOS's graphical-desktop module enables speech-dispatcher by default,
  # pulling ~1.4 GiB (including 645 MiB of mbrola-voices) and an idle user
  # daemon. Disable unless TTS / screen-reader support is needed.
  services.speechd.enable = false;

  ############################################################
  # Networking, Bluetooth, LocalSend
  ############################################################
  networking.networkmanager.enable = true;
  # Keep port 22 closed on Wi-Fi/LAN; sshd is reachable on tailscale0 only
  # (opened in profiles/base.nix).
  services.openssh.openFirewall = lib.mkDefault false;
  # tally's listeners (systemd.user.services.tally in home/ai.nix runs
  # `tally serve --remote --web`):
  #   - 47824: paired vibepad phone WebSocket (pinned cert + token)
  #   - 47825: browser pad HTTPS (MagicDNS cert + password)
  # Both stay scoped to tailscale0 so nothing listens on untrusted Wi-Fi/LAN.
  # Port 22 (sshd) is also opened on tailscale0 in profiles/base.nix.
  # UDP 5353 (mDNS) is NOT opened here — services.avahi in profiles/base.nix
  # owns 5353 solely for `.local` resolution (e.g. `ssh sjr-outpost.local`).
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
    47824
    47825
  ];
  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;
  # Fingerprint hardware (fprintd + PAM hooks) is host-specific — see
  # hosts/sjr-fw13/default.nix.

  # LocalSend (AirDrop-style file sharing on the local network). Keep port
  # 53317 closed globally (`openFirewall = false`) so untrusted/public Wi-Fi
  # networks never see an open listener. Instead, `localsend-firewall.service`
  # adds/removes `53317` (TCP + UDP) in NixOS's built-in `inet nixos-fw`
  # `@temp-ports` nftables set on demand while `localsend-share` runs.
  programs.localsend = {
    enable = true;
    openFirewall = false;
  };

  systemd.services.localsend-firewall = {
    description = "Temporarily open LocalSend port 53317 (TCP/UDP) in nftables";
    after = [ "nftables.service" ];
    bindsTo = [ "nftables.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${pkgs.nftables}/bin/nft add element inet nixos-fw temp-ports '{ tcp . 53317, udp . 53317 }'";
      ExecStop = "-${pkgs.nftables}/bin/nft delete element inet nixos-fw temp-ports '{ tcp . 53317, udp . 53317 }'";
      PrivateTmp = true;
      ProtectHome = true;
      ProtectSystem = "strict";
      CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
      NoNewPrivileges = true;
    };
  };

  # Allow the active local user to toggle ONLY `localsend-firewall.service`
  # without a sudo prompt (immutable Nix-store nft commands scoped strictly to
  # port 53317 in @temp-ports).
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (
        action.id == "org.freedesktop.systemd1.manage-units" &&
        action.lookup("unit") == "localsend-firewall.service" &&
        (action.lookup("verb") == "start" || action.lookup("verb") == "stop") &&
        subject.local &&
        subject.active &&
        subject.user == "sroberts"
      ) {
        return polkit.Result.YES;
      }
    });
  '';
}
