# Build-time validation for programs.umbriel.settings.
#
# Upstream's Home Manager module removed `programs.umbriel.validateConfig`
# (relying on runtime error panels instead). Wrapping the rendered TOML with
# `umbriel config validate -c` brings Umbriel in line with niri's build-time
# `niri validate` and Noctalia's `checkConfig`, catching typos or unknown keys
# during `nixos-rebuild` / `nh os switch` / `os-update` before activation.
#
# Imported via `home-manager.sharedModules` in flake.nix, so it guards on the
# umbriel option existing (headless hosts using home-server.nix don't import
# inputs.umbriel.homeModules.default).
{
  config,
  lib,
  options,
  pkgs,
  ...
}:
let
  hasUmbriel = options ? programs && options.programs ? umbriel;
  cfg = if hasUmbriel then config.programs.umbriel else null;
  tomlFormat = pkgs.formats.toml { };
  rawConfig =
    if lib.isString cfg.settings then
      pkgs.writeText "umbriel-config-raw.toml" cfg.settings
    else if builtins.isPath cfg.settings || lib.isStorePath cfg.settings then
      cfg.settings
    else
      tomlFormat.generate "umbriel-config-raw.toml" cfg.settings;
  extraHeader = lib.attrByPath [ "my" "umbriel" "extraHeader" ] "" config;
  configToValidate =
    if extraHeader == "" then
      rawConfig
    else
      pkgs.runCommand "umbriel-config-with-header.toml" { } ''
        printf '%s\n\n' ${lib.escapeShellArg extraHeader} > $out
        cat ${rawConfig} >> $out
      '';
in
{
  config = lib.mkIf (hasUmbriel && cfg.enable && cfg.settings != null && cfg.package != null) {
    xdg.configFile."umbriel/config.toml".source = lib.mkForce (
      pkgs.runCommand "umbriel-config.toml" { } ''
        ${lib.getExe cfg.package} config validate -c ${configToValidate}
        cp ${configToValidate} $out
      ''
    );
  };
}
