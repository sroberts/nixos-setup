# Bootloader, silent Plymouth boot, zramSwap, ananicy-cpp, hibernation/lid
# policy, firmware updates, and power-profiles-daemon.
{
  inputs,
  lib,
  pkgs,
  ...
}:
{
  imports = [
    # ── SECURE BOOT ──
    # Uncomment together with the input in flake.nix and the block below:
    # inputs.lanzaboote.nixosModules.lanzaboote
  ];

  ############################################################
  # Boot — systemd-boot now; lanzaboote later (see SECURE BOOT)
  ############################################################
  boot.loader.systemd-boot.enable = true;
  # Short menu timeout trims ~4s off every cold boot; hold Space to show the
  # generation picker whenever needed.
  boot.loader.timeout = 1;
  # Cap /boot entries. The ESP is 1G; each generation writes a kernel + initrd
  # + entry. 10 entries ≈ 30 days of weekly rebuilds and keeps /boot well under
  # the fail line where nixos-rebuild switch dies mid-activation.
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;

  # Silent graphical boot: Noctalia-themed Plymouth splash + LUKS passphrase
  # prompt transitioning smoothly into noctalia-greeter without scrolling
  # kernel text (#283).
  boot.plymouth = {
    enable = true;
    theme = "noctalia";
    themePackages = [
      inputs.noctalia-plymouth.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
    font = "${pkgs.nerd-fonts.jetbrains-mono}/share/fonts/truetype/NerdFonts/JetBrainsMono/JetBrainsMonoNerdFont-Regular.ttf";
  };
  boot.consoleLogLevel = 3;
  boot.kernelParams = [
    "quiet"
    "splash"
    "udev.log_level=3"
    "rd.udev.log_level=3"
  ];

  # High-priority compressed in-RAM swap (priority 100 > encrypted disk swap):
  # absorbs memory spikes during heavy Nix/Rust builds and local Ollama runs
  # in RAM while leaving the LUKS swap partition dedicated for hibernation.
  zramSwap = {
    enable = true;
    priority = 100;
    memoryPercent = 25;
  };

  # Proactive OOM protection (#287): terminate runaway memory hogs before the
  # Wayland session stalls during heavy ~22 GB Ollama + Nix build workloads.
  # Note on swap thresholds: desktop hosts with hibernation-sized disk swap
  # (~126 GiB) plus 25% zram (~24 GiB) have ~84% of total swap on slow disk;
  # setting freeSwapThreshold = 80 / freeSwapKillThreshold = 75 triggers right
  # after zram fills and spills into disk swap instead of thrashing 100+ GiB.
  services.earlyoom = {
    enable = true;
    enableNotifications = true;
    freeMemThreshold = 5;
    freeMemKillThreshold = 2;
    freeSwapThreshold = 80;
    freeSwapKillThreshold = 75;
    extraArgs = [
      "--avoid"
      "^(umbriel|noctalia|pipewire|wireplumber|sshd|systemd|dbus-broker|ghostty)$"
      "--prefer"
      "^(cc1|cc1plus|rustc|ld|lld|nix|ollama|chromium)$"
    ];
  };

  # Automatic process niceness (CachyOS rules): deprioritizes background
  # compilers (`rustc`, `cc1`, `nix-daemon`) so Umbriel, PipeWire audio, and
  # Ghostty stay responsive during from-source rebuilds.
  services.ananicy = {
    enable = true;
    package = pkgs.ananicy-cpp;
    rulesProvider = pkgs.ananicy-rules-cachyos;
  };

  # eBPF sched_ext desktop CPU scheduler (#288): mainline on kernel 6.18 LTS
  # (CONFIG_SCHED_CLASS_EXT=y). `scx_bpfland` prioritizes interactive Wayland,
  # audio, and terminal threads over heavy Nix/Rust/LLM background loads while
  # respecting ananicy-cpp nice values (and avoids `scx_lavd` RCU stalls).
  services.scx-loader = {
    enable = true;
    config.default_sched = lib.mkDefault "scx_bpfland";
  };

  # Kernel selection is host-specific (e.g. hosts/sjr-fw13 pins 6.18 LTS for
  # AMD S4 hibernation stability and patches framework-laptop-kmod).

  # FAT32 doesn't support Unix perms, so the ESP defaults to world-readable.
  # bootctl writes a kernel random-seed file in /boot/loader and (correctly)
  # complains: any local user could read the seed and learn things about the
  # kernel's entropy pool. Mount /boot with restrictive masks so files and
  # directories under the ESP are owner-only (root). Merges with the
  # /boot entry that nixos-generate-config wrote to hardware-configuration.nix.
  fileSystems."/boot".options = [
    "fmask=0077"
    "dmask=0077"
  ];

  ############################################################
  # Disk encryption + hibernation (suspend-to-disk)
  #
  # The per-host hibernation swap unlock and boot.resumeDevice are
  # machine-specific (LUKS UUIDs differ per disk), so they live in the host's
  # own module: hosts/<hostname>/default.nix. See hosts/README.md for how a
  # new machine sets them up.
  ############################################################

  # Idle escalation timing (Noctalia in home.nix triggers the actions, via
  # programs.noctalia.settings.idle.behavior): lock @ 10 min, screens off
  # @ 11 min, then `systemctl suspend-then-hibernate` @ 15 min — the last
  # step on battery only (suspendUnlessOnAc). That
  # suspends to RAM and, HibernateDelaySec later, wakes and hibernates to
  # disk — so hibernate lands at 3h 15m total idle. The long delay favors
  # quick lid-open resume for the common short-break case; hibernate still
  # catches the laptop before the battery drains overnight.
  systemd.sleep.settings.Sleep.HibernateDelaySec = 10800; # 3h

  # Lid close. On BATTERY this suspends to RAM, then hibernates
  # HibernateDelaySec later — the same escalation the idle timeout uses.
  #
  # On AC it is "ignore": plugged in, closing the lid leaves the machine
  # running. HandleLidSwitchExternalPower would otherwise inherit
  # HandleLidSwitch's value, which is how a plugged-in lid close used to
  # suspend. This matches the idle path, where suspendUnlessOnAc (home.nix)
  # skips the sleep step on AC — between the two, nothing puts this machine
  # to sleep while it has wall power. It still LOCKS on lid close (Umbriel's
  # events.lid_close in home/umbriel.nix) and still turns its screens off on
  # idle, so "awake for long jobs" never means "open and lit".
  #
  # Consequence worth knowing: on AC with the lid shut and no external
  # display, the session stays live on a blanked internal panel. It still
  # locks (Noctalia's 10-min idle lock is not gated), so this is a power
  # choice, not a security hole.
  #
  # HandleLidSwitchDocked stays at its "ignore" default, so an external
  # display keeps the session alive with the lid shut regardless of power.
  #
  # To keep a long job alive on BATTERY with the lid shut, run it under
  # `keepawake <cmd…>` or toggle Mod+Alt+I (home.nix): a logind
  # handle-lid-switch block inhibitor makes logind skip this setting, while
  # Umbriel still locks on lid close.
  services.logind.settings.Login = {
    HandleLidSwitch = "suspend-then-hibernate";
    HandleLidSwitchExternalPower = "ignore";
  };

  ############################################################
  # SECURE BOOT (lanzaboote) — uncomment after install, see secure-boot.md
  ############################################################
  # environment.systemPackages = with pkgs; [ sbctl ];
  # boot.loader.systemd-boot.enable = lib.mkForce false;
  # boot.lanzaboote = {
  #   enable = true;
  #   pkiBundle = "/var/lib/sbctl";
  # };

  ############################################################
  # Desktop power & firmware (hardware-specific overrides live in hosts/)
  ############################################################
  services.fwupd.enable = true;
  # Default power-profile backend for Noctalia's power widget; hosts that need
  # a different daemon (or explicit tlp disable) override in hosts/<name>/.
  services.power-profiles-daemon.enable = lib.mkDefault true;
  services.fstrim.enable = true;
  # Noctalia's battery widget (and any UPower consumer) needs the daemon
  # registered on the system bus; without it the shell logs
  # `org.freedesktop.DBus.Error.ServiceUnknown` and silently drops battery
  # state. power-profiles-daemon doesn't pull it in on its own.
  services.upower.enable = true;
}
