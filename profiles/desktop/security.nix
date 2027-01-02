# Desktop hardware authentication & YubiKey support (#289, #290).
{
  config,
  pkgs,
  ...
}:
{
  # Smart-card daemon (CCID/PIV/OpenPGP) and udev rules so YubiKeys work
  # seamlessly for non-root users (`ykman`, GPG, FIDO2/U2F, age-plugin-yubikey).
  services.pcscd.enable = true;
  services.udev.packages = [ pkgs.yubikey-personalization ];

  # Desktop notifications (delivered by Noctalia) whenever a YubiKey is waiting
  # for a physical touch (GPG, FIDO2/U2F, SSH sk keys).
  programs.yubikey-touch-detector = {
    enable = true;
    libnotify = true;
  };

  # YubiKey pam_u2f authentication for privilege elevation (#290).
  # Key mappings stay outside the public repo in root-owned `/etc/u2f_mappings`
  # (`0644`, root:root — public key handles only, never secrets, but kept off
  # git so hardware handles aren't published).
  #
  # Enroll once with the YubiKey plugged in:
  #   pamu2fcfg -o "pam://$(hostname)" | sudo tee /etc/u2f_mappings >/dev/null
  #   sudo chmod 0644 /etc/u2f_mappings
  # (Append a backup key with `pamu2fcfg -n -o "pam://$(hostname)"`.)
  #
  # `control = "sufficient"` + `nouserok = true` means if `/etc/u2f_mappings`
  # does not exist yet or the YubiKey is unplugged, PAM silently falls through
  # to fprintd / password with zero lockout risk.
  security.pam.u2f = {
    enable = false; # opt in per-service below; keep `login` password-only for GNOME keyring
    control = "sufficient";
    settings = {
      authfile = "/etc/u2f_mappings";
      origin = "pam://${config.networking.hostName}";
      cue = true;
      nouserok = true;
    };
  };

  security.pam.services = {
    sudo.u2f.enable = true;
    su.u2f.enable = true;
    polkit-1.u2f.enable = true;
    # Explicitly off on `login` so typed passwords unlock GNOME keyring at greetd.
    login.u2f.enable = false;
  };

  environment.systemPackages = with pkgs; [
    yubikey-manager # `ykman` CLI
    age-plugin-yubikey # hardware-backed age encryption/decryption
    pam_u2f # `pamu2fcfg` for enrolling `/etc/u2f_mappings`
  ];
}
