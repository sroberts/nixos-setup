# Wayland session stack: Umbriel, noctalia-greeter (greetd), XDG portals,
# gpu-screen-recorder, GNOME keyring, and GVfs/udisks2/usbmuxd desktop plumbing.
{
  inputs,
  pkgs,
  ...
}:
{
  imports = [
    inputs.umbriel.nixosModules.default
    inputs.noctalia-greeter.nixosModules.default
  ];

  ############################################################
  # Umbriel + greetd (noctalia-greeter) login
  ############################################################
  # Run Electron / Chromium apps natively on Wayland (via Ozone) instead of
  # XWayland so Slack, Obsidian, Discord, Signal, Spotify, and Chromium render
  # crisply at scale = 2.0 with native touchpad scrolling.
  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  # Wayland compositor from the Noctalia ecosystem. Its NixOS module registers
  # `umbriel.desktop` in services.displayManager.sessionPackages (picked by
  # noctalia-greeter), installs `umbriel.service` / `umbriel-session.target`
  # (binding to graphical-session.target so Noctalia, swayidle, and voxtype
  # start automatically), and wires `xdg-desktop-portal-umbriel` (whose
  # umbriel-portals.conf already prefers `FileChooser=luciole;gtk`). Ships no
  # polkit agent of its own, leaving Noctalia's native one uncontested.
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
        # so Umbriel (whose umbriel-portals.conf already prefers
        # `FileChooser=luciole;gtk`) uses Luciole's file chooser instead of GTK's.
        inputs.luciole.packages.${pkgs.stdenv.hostPlatform.system}.default
      ];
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
