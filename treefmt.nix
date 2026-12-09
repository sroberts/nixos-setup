# Repo-wide formatting and static analysis orchestrated by treefmt-nix.
# Drives both `nix fmt` (formats the whole tree with no arguments) and
# `nix flake check` (`checks.<system>.formatting`, enforced in CI).
_: {
  projectRootFile = "flake.nix";

  programs = {
    nixfmt.enable = true;
    statix.enable = true;
    deadnix.enable = true;
  };

  settings.formatter = {
    deadnix.priority = 1;
    statix.priority = 2;
    nixfmt.priority = 3;
  };

  settings.global.excludes = [
    "flake.lock"
    "*.md"
    "*.json"
    "*.toml"
    "*.sh"
    "*.css"
    "*.svg"
    "*.png"
    "*.jpg"
    "*.jpeg"
  ];
}
