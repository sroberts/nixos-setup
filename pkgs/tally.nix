{
  buildGo127Module,
  go_1_27,
  fetchurl,
  fetchFromGitHub,
}:
# sroberts/tally — host daemon that mirrors the Herdr app's agent states
# (herdr-core, across its connected machines) to the browser pad, the
# vibepad iPhone app and the vibe-macropad, and drives the app's window
# from them. Pinned to a commit; bump `rev`, `hash` and `vendorHash` by
# hand. go.mod asks for Go 1.27, newer than the default `buildGoModule`
# toolchain. The CLI lives at the repo root, so the main package is ".".
# tally's go.mod sets a security floor (Go 1.27.4) newer than nixpkgs'
# go_1_27, so it builds with that release from go.dev's source tarball
# (hash from go.dev/dl). Drop the override once nixpkgs catches up.
(buildGo127Module.override {
  go = go_1_27.overrideAttrs (_: rec {
    version = "1.27.4";
    src = fetchurl {
      url = "https://go.dev/dl/go${version}.src.tar.gz";
      hash = "sha256-c8+4VxrsDAEXdofbhxY9Rqog6XeWcncokaoXZU2aYJk=";
    };
  });
})
  {
    pname = "tally";
    version = "0-unstable-2026-11-19";
    src = fetchFromGitHub {
      owner = "sroberts";
      repo = "tally";
      rev = "958700c11c3e0d1a265e0dc1e0a4236bc3a2d180";
      hash = "sha256-6JR5T3TRZfUBqnHllTmC9aY2m0jIx25N2RY1/h1XWlU=";
    };
    vendorHash = "sha256-RPt6QwkBpr1bntOUQ7/9m/q1JI60DDhBTIc/VBK//N4=";
    subPackages = [ "." ];
    meta = {
      description = "Mirrors Herdr agent states to a browser pad, the vibepad app and the vibe-macropad";
      homepage = "https://github.com/sroberts/tally";
    };
  }
