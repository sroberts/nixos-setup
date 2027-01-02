# Base system configuration shared by every host (desktops, laptops, servers;
# both x86_64-linux and aarch64-linux).
#
# Everything here is hardware- and role-agnostic: Nix/GC policy, locale/tz,
# Tailscale, key-only SSH, zsh, the `sroberts` user, and core CLI utilities.
# Role-specific config lives in profiles/desktop.nix and profiles/server.nix.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    ../modules/canary.nix
  ];

  ############################################################
  # Canarytokens host defense (inert until seeded via `sudo canary-setup`)
  ############################################################
  services.canary.enable = true;

  ############################################################
  # Kernel hardening (hibernate-safe; shared across all hosts)
  ############################################################
  # Do NOT enable `security.protectKernelImage`: it locks down hibernation,
  # which desktop laptops (sjr-fw13) rely on for suspend-then-hibernate.
  boot.kernel.sysctl = {
    # Hide kernel pointers and restrict dmesg to CAP_SYSLOG (`sudo dmesg`).
    "kernel.kptr_restrict" = 2;
    "kernel.dmesg_restrict" = 1;

    # Block unprivileged eBPF and harden the BPF JIT compiler against spraying.
    "kernel.unprivileged_bpf_disabled" = 1;
    "net.core.bpf_jit_harden" = 2;

    # Restrict ptrace to direct descendants (attaching a debugger to an
    # arbitrary running process requires sudo / CAP_SYS_PTRACE).
    "kernel.yama.ptrace_scope" = 1;

    # Prevent FIFO and regular-file spoofing in world-writable sticky dirs.
    "fs.protected_fifos" = 2;
    "fs.protected_regular" = 2;

    # Loose reverse-path filtering (RFC 3704), matching Tailscale's
    # `networking.firewall.checkReversePath = "loose"`. Strict mode (1) on
    # `all` overrides per-interface settings and can drop Tailscale asymmetric
    # routes and exit-node return traffic.
    "net.ipv4.conf.all.rp_filter" = 2;
    "net.ipv4.conf.default.rp_filter" = 2;

    # Ignore and never emit ICMP redirects (IPv4 + IPv6).
    "net.ipv4.conf.all.accept_redirects" = 0;
    "net.ipv4.conf.default.accept_redirects" = 0;
    "net.ipv6.conf.all.accept_redirects" = 0;
    "net.ipv6.conf.default.accept_redirects" = 0;
    "net.ipv4.conf.all.send_redirects" = 0;
    "net.ipv4.conf.default.send_redirects" = 0;
  };

  # Block rarely used legacy network protocols with a history of kernel CVEs.
  boot.blacklistedKernelModules = [
    "dccp"
    "sctp"
    "rds"
    "tipc"
  ];

  ############################################################
  # Nix / nixpkgs
  ############################################################
  # Flake-only fleet: disable legacy nix-channel state and NIX_PATH entries.
  nix.channel.enable = false;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  # Default download buffer is 1 MiB, which fills constantly on big builds
  # (first install, umbriel/noctalia/claude-code together). 256 MiB silences the
  # "download buffer is full" warnings without meaningful memory cost.
  nix.settings.download-buffer-size = 256 * 1024 * 1024;
  # Weekly GC keeps /nix/store bounded; the 30-day window preserves enough
  # rollback headroom for a bad kernel or flake bump.
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  # Weekly store deduplication (hard-links identical files across /nix/store
  # on a timer instead of slowing down every build with auto-optimise-store;
  # especially valuable on sjr-outpost's SD card; #219).
  nix.optimise.automatic = true;
  # nh — friendlier front end for nixos-rebuild (`nh os switch` builds with
  # nix-output-monitor, shows a package diff, then elevates). `flake` sets
  # NH_FLAKE, so `nh os switch` needs no `.#<host>` and `os-update` (home.nix)
  # reads the same variable to find the repo — one place says where the
  # checkout lives.
  #
  # nh.clean stays OFF on purpose: nix.gc above already collects weekly, and
  # running two GC timers is exactly what the nh module warns about. nix.gc's
  # age-based `--delete-older-than 30d` is the policy this repo wants (it
  # pairs with bootloader configurationLimit), so there is nothing to gain by
  # swapping it for `nh clean all --keep-since`.
  programs.nh = {
    enable = true;
    flake = "${config.users.users.sroberts.home}/nixos-setup";
  };
  nixpkgs.config.allowUnfree = true; # typora, 1password, spotify, slack, discord, zoom
  system.stateVersion = lib.mkDefault "26.05";

  ############################################################
  # Locale + timezone
  # America/New_York follows EST/EDT (DST-aware). en_US.UTF-8 gives
  # imperial measurement units, US paper sizes, etc.
  ############################################################
  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";

  ############################################################
  # Tailscale + SSH + modern networking/D-Bus defaults
  ############################################################
  # Modern Linux firewall & D-Bus backends shared across all hosts.
  # Rootless Docker (profiles/desktop/ollama.nix) lives in a user namespace and
  # never injects host iptables chains, and Tailscale natively manages nftables
  # rules.
  networking.nftables.enable = true;
  services.dbus.implementation = "broker";

  # networking.hostName is set per-host in hosts/<hostname>/default.nix.
  services.tailscale.enable = true;
  # Allow `sroberts` to run `tailscale` commands (including `tailscale cert`
  # and `tailscale up`) without sudo.
  services.tailscale.extraSetFlags = [ "--operator=sroberts" ];

  # SSH, keys only (no passwords, no root); allowed public keys are on
  # users.users.sroberts.openssh.authorizedKeys below. Whether port 22 is open
  # on LAN is decided per profile (profiles/desktop.nix keeps it tailscale0-only;
  # profiles/server.nix opens LAN SSH for headless bringup and recovery).
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
      AllowUsers = [ "sroberts" ];
    };
  };
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 22 ];

  # mDNS resolution (`<host>.local`) on every host, so `ssh sjr-outpost.local`
  # works from the laptop. Resolve-only here: publishing this host's own name is
  # opted into per profile (profiles/server.nix).
  services.avahi = {
    enable = true;
    nssmdns4 = true;
  };

  ############################################################
  # Shell
  ############################################################
  programs.zsh.enable = true;
  environment.shells = [ pkgs.zsh ];

  # NixOS's built-in command-not-found looks commands up in the
  # programs.sqlite that ships with a nixos *channel*; a flake system has no
  # channel, so it can only ever answer "not found". The zsh handler comes
  # from nix-index instead (prebuilt database via nix-index-database, set up
  # in home-manager). Disabled explicitly — not left to whatever nixpkgs
  # defaults to — so /etc/zshrc can never define a second, broken
  # command_not_found_handler competing with home-manager's.
  programs.command-not-found.enable = false;

  ############################################################
  # User
  ############################################################
  users.users.sroberts = {
    # Public keys allowed to SSH in (services.openssh above). Public keys
    # are safe to commit; one line per client machine.
    openssh.authorizedKeys.keys = [
      # From github.com/sroberts/sshpubkeys pubkeys.txt (2026-12-05).
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJKKFmj1RSfcedLm/PBHo60QkAg4Xm2ns0h2yUYuRa8K sroberts@sjr-fw13"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIH25XOiEgm1YVboqqJRIKBugI9+5MNj3R5GENsg0AfBY sroberts@Scotts-Mac-mini.local"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOdCXgJTyCHdvpAT/0IhAKgF9zVjd/9vaZiuwleQH4UI sroberts@scotts-macbook-pro.local"
      # From github.com/sroberts.keys (2026-11-07).
      "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDD2UtEE/wZVLcQUgDqj60t+WUoPdLoURNlbXR6qtLe95ruHS6iy4pOa91yRx9fizPAixlj1FzPwt8JTrqpmHsGQfgTEAnmTvUBlDybefh6OFJV2F9VOV08teKtAw92360bH4dB3kln1Ku7t6cp5Zgj18SmUsUF6clHZ4fRYTfA32arITG++NXmrWWWGVz0EzdSK2Bc1M7BG+VWHmLxRA+yn2Ias5jsPnAPJQ+yyGEQvA1spcF+Wrx94PiPMJ7hkPmqGrrKnS5tiQhMwZnY2GQQv6Dr4yaSVNTQu3lexqw42GqaJ588KUiSMGtown85dWoqZj9ekNXKOcpsIfxvzG3p"
    ];
    isNormalUser = true;
    description = "Scott";
    shell = pkgs.zsh;
    extraGroups = [ "wheel" ];

    # Keep user units alive across logout and start them at boot. On desktops
    # this lets herdr-core's background agents survive logout (and keeps Nix in
    # ownership of /var/lib/systemd/linger/sroberts); on servers it ensures any
    # user-scoped timers or services start unattended after reboot.
    linger = true;
  };

  ############################################################
  # Core utilities + firmware
  ############################################################
  environment.systemPackages = with pkgs; [
    anthropic-cli
    git
    curl
    wget
    unzip
  ];

  hardware.enableRedistributableFirmware = true;
}
