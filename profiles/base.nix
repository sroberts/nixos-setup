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

let
  # anthropics/anthropic-cli (`ant`) — official CLI for the Claude API.
  # Not in nixpkgs; packaged from upstream's static Linux release tarballs for
  # both architectures this flake targets (`x86_64-linux` and `aarch64-linux`).
  #
  # Version bump:
  #   Check https://github.com/anthropics/anthropic-cli/releases/latest, update
  #   `version` below, and convert the two linux `.tar.gz` entries in
  #   `ant_<ver>_checksums.txt` to SRI:
  #     nix hash convert --hash-algo sha256 --to sri <hex>
  antArch =
    {
      x86_64-linux = "amd64";
      aarch64-linux = "arm64";
    }
    .${pkgs.stdenv.hostPlatform.system}
      or (throw "anthropic-cli: no upstream build for ${pkgs.stdenv.hostPlatform.system}");

  anthropic-cli = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "anthropic-cli";
    version = "2.19.0";

    src = pkgs.fetchurl {
      url = "https://github.com/anthropics/anthropic-cli/releases/download/v${finalAttrs.version}/ant_${finalAttrs.version}_linux_${antArch}.tar.gz";
      hash =
        {
          x86_64-linux = "sha256-m7N6YoIH8ZqslajVdr8MgKSHb+uap8f3tFP7GCkZWU0=";
          aarch64-linux = "sha256-6DhJkd7VsMJZzHO0n7gU8X076iOHiAwOI97KylCSi74=";
        }
        .${pkgs.stdenv.hostPlatform.system};
    };

    nativeBuildInputs = [ pkgs.installShellFiles ];

    # Flat tarball (binary, completions/, man/, and licenses at the top level).
    sourceRoot = ".";
    dontBuild = true;

    installPhase = ''
      runHook preInstall
      install -Dm755 ant "$out/bin/ant"
      installManPage man/man1/ant.1.gz
      installShellCompletion --cmd ant \
        --bash completions/ant.bash \
        --fish completions/ant.fish \
        --zsh completions/ant.zsh
      install -Dm644 LICENSE "$out/share/doc/${finalAttrs.pname}/LICENSE"
      install -Dm644 LICENSE-MIT "$out/share/doc/${finalAttrs.pname}/LICENSE-MIT"
      runHook postInstall
    '';

    meta = {
      description = "The CLI for the Claude API";
      homepage = "https://github.com/anthropics/anthropic-cli";
      license = lib.licenses.asl20;
      platforms = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      mainProgram = "ant";
    };
  });
in
{
  imports = [
    ../modules/canary.nix
  ];

  ############################################################
  # Canarytokens host defense (inert until seeded via `sudo canary-setup`)
  ############################################################
  services.canary.enable = true;

  ############################################################
  # Nix / nixpkgs
  ############################################################
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];
  # Default download buffer is 1 MiB, which fills constantly on big builds
  # (first install, niri/noctalia/claude-code together). 256 MiB silences the
  # "download buffer is full" warnings without meaningful memory cost.
  nix.settings.download-buffer-size = 256 * 1024 * 1024;
  # Weekly GC keeps /nix/store bounded; the 30-day window preserves enough
  # rollback headroom for a bad kernel or flake bump.
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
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
  nixpkgs.config.allowUnfree = true; # lmstudio, typora, 1password, spotify
  system.stateVersion = lib.mkDefault "26.05";

  ############################################################
  # Locale + timezone
  # America/New_York follows EST/EDT (DST-aware). en_US.UTF-8 gives
  # imperial measurement units, US paper sizes, etc.
  ############################################################
  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";

  ############################################################
  # Tailscale + SSH
  ############################################################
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
