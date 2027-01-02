# System-wide GUI & workstation applications, nix-ld for mise toolchains,
# 1Password, Chromium managed extensions, and fonts.
{
  pkgs,
  ...
}:
{
  ############################################################
  # Non-Nix dynamic binaries (mise / pre-built toolchains)
  #
  # mise downloads upstream pre-built binaries — node from nodejs.org,
  # go from go.dev, python from python-build-standalone — that are all
  # linked against /lib64/ld-linux-x86-64.so.2 and a handful of common
  # shared libraries. NixOS doesn't have an FHS, so without a shim those
  # binaries fail to launch with "No such file or directory" pointing at
  # the linker. `programs.nix-ld` installs a stub at the canonical linker
  # path and uses the `libraries` list as the search path for the .so
  # files those binaries dlopen at runtime.
  #
  # Scope is intentional: this is only for mise-managed toolchains.
  # Everything Nix-native (everything in pkgs / home.packages) ignores
  # nix-ld and resolves through the usual store paths.
  ############################################################
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      stdenv.cc.cc.lib # libstdc++ / libgcc_s — node's V8, many node native modules
      zlib # python zlib, node zlib bindings, gzipped tarballs unpacked at runtime
      openssl # python _ssl, node tls
      libffi # python ctypes
      ncurses # python _curses, readline backend
      readline # python readline
      bzip2 # python _bz2
      xz # python _lzma
      sqlite # python sqlite3
    ];
  };

  ############################################################
  # 1Password (GUI + CLI + browser integration)
  ############################################################
  programs._1password.enable = true;
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ "sroberts" ];
  };

  ############################################################
  # Chromium + auto-installed extensions
  ############################################################
  # `programs.chromium` only writes a managed-policy file under
  # /etc/chromium/policies — it does NOT install chromium. The package
  # itself still has to be added to environment.systemPackages below.
  # The policy pre-installs each extension ID at first launch and locks
  # installation, so the user can disable but not remove without
  # editing this file. One-time sign-in for each extension is still
  # required and lives in TODO.md.
  programs.chromium = {
    enable = true;
    extensions = [
      "aeblfdkhhhdcdjpifhhbdiojplfjncoa" # 1Password
      "cnjifjpddelmedmihgijeibhnjfabmlf" # Obsidian Web Clipper
      "ldjkgaaoikpmhmkelcgkgacicjfbofhh" # Instapaper
    ];
    extraOpts = {
      # 1Password owns credentials; disable Chromium's built-in manager.
      PasswordManagerEnabled = false;
      BlockThirdPartyCookies = true;
      # Balanced HTTPS-First mode upgrades public sites to HTTPS and warns on
      # public HTTP while staying usable on captive portals (cafe/hotel/airplane
      # Wi-Fi) and private/LAN addresses (router, printer, *.local).
      HttpsOnlyMode = "force_balanced_enabled";
      # "automatic" upgrades to DoH when supported while still falling back
      # to OS DNS / Tailscale MagicDNS for *.ts.net and *.local names.
      DnsOverHttpsMode = "automatic";
      # 2 = Enhanced Safe Browsing.
      SafeBrowsingProtectionLevel = 2;
    };
  };

  ############################################################
  # System-wide GUI & workstation applications
  ############################################################
  # Note: 1Password GUI is already installed (with polkitPolicyOwners) by
  # `programs._1password-gui.enable = true` above — don't repeat it here or
  # Nix installs a second 624 MiB unconfigured copy in system-path.
  # One-off tools like `rpi-imager` run on demand via `, rpi-imager`.
  environment.systemPackages = with pkgs; [
    antigravity-hub
    chromium
    discord
    firefox
    obsidian
    slack
    signal-desktop
    spotify
    typora
    zed-editor
    zoom-us

    cryptsetup # handy for inspecting/managing the LUKS volume post-install
  ];

  ############################################################
  # Fonts
  ############################################################
  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    noto-fonts
    noto-fonts-color-emoji
  ];
}
