# The project page (https://sroberts.github.io/quartermaster/), built from the
# repo by site/build.py. Build and preview locally:
#
#   nix build .#site && python3 -m http.server -d result
#
# The build fails, rather than publishing a stale page, if an excerpt anchor
# in site/excerpt.json no longer matches its file.
{
  lib,
  runCommand,
  writeText,
  python3,
  src,
  rev,
  keybinds,
}:
let
  python = python3.withPackages (ps: [ ps.pillow ]);
  keybindsJson = writeText "keybinds.json" (builtins.toJSON keybinds);
in
runCommand "quartermaster-site"
  {
    nativeBuildInputs = [ python ];
    meta.description = "GitHub Pages project page for this flake";
  }
  ''
    python3 ${./build.py} \
      --repo ${src} \
      --site ${./.} \
      --keybinds ${keybindsJson} \
      --rev ${lib.escapeShellArg rev} \
      --out $out
  ''
