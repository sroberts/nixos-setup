# Internal Home Manager options shared across modular files under home/.
{ lib, ... }:
{
  options.my = {
    packages = lib.mkOption {
      type = lib.types.attrsOf lib.types.package;
      default = { };
      internal = true;
      description = "Custom locally packaged derivations (pkgs/*.nix).";
    };
    scripts = lib.mkOption {
      type = lib.types.attrsOf lib.types.package;
      default = { };
      internal = true;
      description = "User-level writeShellApplication helpers shared across modules.";
    };
    screensaverAppId = lib.mkOption {
      type = lib.types.str;
      default = "dev.sjr.screensaver";
      internal = true;
      description = "Ghostty app-id used by the fullscreen screensaver.";
    };
  };
}
