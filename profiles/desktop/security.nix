# Desktop hardware authentication & YubiKey support (#289).
{ pkgs, ... }:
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

  environment.systemPackages = with pkgs; [
    yubikey-manager # `ykman` CLI
    age-plugin-yubikey # hardware-backed age encryption/decryption
  ];
}
