# Wayland session stack: niri, Umbriel, noctalia-greeter (greetd), XDG portals,
# gpu-screen-recorder, GNOME keyring, and GVfs/udisks2/usbmuxd desktop plumbing.
{
  inputs,
  pkgs,
  ...
}:
{
  imports = [
    # niri-nix exposes `nixosModules.default` (niri-flake used
    # `nixosModules.niri`). The home-manager side is imported in
    # home.nix alongside noctalia's and umbriel's.
    inputs.niri.nixosModules.default
    inputs.umbriel.nixosModules.default
    inputs.noctalia-greeter.nixosModules.default
  ];

  ############################################################
  # niri + umbriel + greetd (noctalia-greeter) login
  ############################################################
  programs.niri.enable = true;
  # Pin to niri-unstable: Quickshell-based shells (Noctalia and the ecosystem
  # sharing its Wayland-protocol footprint) track niri's latest, and the
  # stable tag lags.
  #
  # This comes straight from niri-nix now. The previous arrangement — taking
  # niri-flake's source and rebuilding it with nixpkgs' recipe — existed only
  # to work around niri-flake: it pins `libdisplay-info_0_2` (removed from
  # nixpkgs), so it could not follow our nixpkgs, and the resulting glibc skew
  # against the system mesa niri dlopens black-screened login. niri-nix builds
  # against `libdisplay-info_0_3` and follows our nixpkgs, so niri, mesa and
  # glibc share one nixpkgs by construction and the override is unnecessary.
  #
  # Cost is unchanged: following nixpkgs means no niri-nix.cachix.org hit, so
  # niri builds from source — the same price the old workaround paid.
  #
  # No doCheck override: niri-nix's recipe already skips the sandbox-hostile
  # EGL tests (`checkFlags = [ "--skip=::egl" ]`), and the rest of niri's
  # cargo suite passes in the sandbox. (The home-manager side reuses this
  # exact package via osConfig for `niri validate`, so it stays in sync.)
  programs.niri.package = inputs.niri.packages.${pkgs.stdenv.hostPlatform.system}.niri-unstable;

  # Run Electron / Chromium apps natively on Wayland (via Ozone) instead of
  # XWayland so Slack, Obsidian, Discord, Signal, Spotify, and Chromium render
  # crisply at scale = 2.0 with native touchpad scrolling.
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  # Side-by-side Wayland compositor from the Noctalia ecosystem. Its NixOS
  # module registers `umbriel.desktop` in services.displayManager.sessionPackages
  # (so noctalia-greeter lists both Niri and Umbriel in its session picker / F3),
  # installs `umbriel.service` / `umbriel-session.target` (binding to
  # graphical-session.target so Noctalia, swayidle, and voxtype start in both
  # sessions), and wires `xdg-desktop-portal-umbriel` alongside niri's portals
  # (dispatched per $XDG_CURRENT_DESKTOP, no conflict). Like niri-nix, it ships
  # no polkit agent of its own, leaving Noctalia's native one uncontested.
  programs.umbriel.enable = true;

  # noctalia-greeter on tty1 — login screen mirroring Noctalia Shell's active
  # wallpaper, Material You palette, font, corner radius, and monitor layout.
  # The greeter's NixOS module sets services.greetd.enable +
  # default_session.command with mkDefault, so no explicit greetd block is
  # needed here.
  #   - passwordless-sync-users: narrow Polkit rule allowing `sroberts` in an
  #     active local session to run `noctalia-greeter-apply-appearance --sync`
  #     without a password prompt (paired with `shell.greeter_sync.auto_sync`
  #     in home/noctalia.nix).
  #   - appearance.scheme = "Synced": reads the synced palette/wallpaper from
  #     /var/lib/noctalia-greeter/sync.toml. Palette and wallpaper are
  #     deliberately omitted here so greeter.toml never shadows live Sync
  #     updates when the wallpaper changes.
  #   - cursor.theme = "Adwaita": matches the desktop's Adwaita cursor theme.
  #   - keyboard.layout: greeter runs before the session's input config, so
  #     the layout has to be told explicitly.
  services.displayManager.noctalia-greeter = {
    enable = true;
    passwordless-sync-users = [ "sroberts" ];
    settings = {
      user.default = "sroberts";
      appearance = {
        scheme = "Synced";
        theme_mode = "dark";
        scheme_selector_position = "hidden";
      };
      cursor = {
        theme = "Adwaita";
        size = 24;
      };
      # No auth.allow_empty_password: it existed for pam_fprintd's empty reply
      # after a finger match, and the greeter is password-only now.
      keyboard.layout = "us";
    };
  };

  # Polkit auth agent: Noctalia's native one (programs.noctalia.settings.shell
  # .polkit_agent in home.nix). niri-nix, unlike niri-flake, ships no polkit
  # agent of its own, so there is nothing to disable here — don't add a
  # second agent, or the two race on the PolicyKit1 AuthenticationAgent name.

  # Tear out GNOME left behind by the Calamares base install. Harmless
  # to keep on if you used the manual install path (nothing to disable).
  services.xserver.enable = false;
  services.displayManager.gdm.enable = false;
  services.desktopManager.gnome.enable = false;

  xdg.portal = {
    enable = true;
    extraPortals =
      (with pkgs; [
        xdg-desktop-portal-gtk
        xdg-desktop-portal-gnome
      ])
      ++ [
        # Registers luciole.portal + org.freedesktop.impl.portal.desktop.luciole
        # so both Umbriel (whose umbriel-portals.conf already prefers
        # `FileChooser=luciole;gtk`) and niri below use Luciole's file chooser
        # instead of GTK's.
        inputs.luciole.packages.${pkgs.stdenv.hostPlatform.system}.default
      ];
    # Override niri's bundled niri-portals.conf to route FileChooser through
    # Luciole while keeping niri's existing portal defaults intact.
    config.niri = {
      default = [
        "gnome"
        "gtk"
      ];
      "org.freedesktop.impl.portal.Access" = [ "gtk" ];
      "org.freedesktop.impl.portal.Notification" = [ "gtk" ];
      "org.freedesktop.impl.portal.Secret" = [
        "oo7-portal"
        "gnome-keyring"
      ];
      "org.freedesktop.impl.portal.FileChooser" = [
        "luciole"
        "gtk"
      ];
    };
  };

  # Screen recording backend for Noctalia's official `noctalia/screen_recorder`
  # plugin (enabled in home.nix, driven by Super+Alt+R / Super+Alt+Shift+R).
  # The plugin shells out to gpu-screen-recorder, which encodes on the GPU
  # (VAAPI on the Radeon 780M), so a recording costs almost no CPU.
  #
  # The binds record with the plugin's `focused` / `region` sources, which
  # make gpu-screen-recorder capture the output straight from KMS
  # (`-w eDP-1`): compositor-agnostic, no portal picker dialog on every
  # start, and no dependency on niri's PipeWire screencast path. KMS capture
  # needs CAP_SYS_ADMIN, which gpu-screen-recorder confines to a tiny helper
  # (`gsr-kms-server`). This module is what creates the setcap wrapper for
  # that helper in /run/wrappers/bin. Installing the bare package would make
  # every KMS recording fail, or fall back to a pkexec prompt.
  #
  # Why not wf-recorder: it needs wlr-screencopy, which niri supports, but it
  # has no bar indicator, no shell integration and no replay buffer. It would
  # also have needed a hand-rolled pidfile toggle script that the plugin
  # already provides.
  #
  # Privacy caveat: KMS reads the scanout buffer, so niri's
  # `block-out-from "screencast"` window rules do NOT apply to these
  # recordings. Whatever is on screen is recorded.
  programs.gpu-screen-recorder.enable = true;

  services.gnome.gnome-keyring.enable = true;
  services.accounts-daemon.enable = true;
  programs.dconf.enable = true;

  # gvfs + udisks2 + usbmuxd — required at the system level for Luciole's
  # Trash, thumbnails, remote mounts (SFTP/SMB/WebDAV), removable-drive
  # mounting in the sidebar, and iPhone/iPad file transfers via GVfs AFC
  # (Luciole v1.1.0+; nixpkgs' gvfs already links libimobiledevice).
  services.gvfs.enable = true;
  services.udisks2.enable = true;
  services.usbmuxd.enable = true;
}
