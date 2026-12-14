{
  lib,
  stdenvNoCC,
  fetchurl,
}:
let
  # ── herdr.dev desktop app ───────────────────────────────────────
  # The GUI sibling of the `herdr` TUI already installed below (inputs.herdr,
  # herdrdev/herdr — the site calls it "the original terminal version"; the
  # old ogulcancelik/herdr URL now redirects to the herdrdev org). Two
  # separate programs, deliberately both installed:
  #
  #   herdr        the TUI runtime           herdrdev/herdr      v0.9.5
  #   herdr-app    the desktop frontend      herdrdev/herdr-app  v0.1.12
  #   herdr-core   the agent/terminal server herdrdev/herdr-core v0.1.17
  #
  # herdr-app is a thin frame: herdr-core is a background server holding the
  # terminals and agents, so they keep running when the window closes. The
  # app finds the core by running `command -v herdr-core` (it already searches
  # Nix paths — see client.rs), which is why both are simply on PATH here
  # rather than wired together with a systemd unit.
  #
  # PREBUILT, NOT BUILT FROM SOURCE. Building would need Rust 1.95.0 and Zig
  # 0.16.0 pinned, ten vendored submodules (GPUI, ghostty-sys, taffy,
  # quickjs-jit-runtime, …) and a working Vulkan driver at test time; there is
  # no flake.nix upstream and nothing in nixpkgs. The release tarballs are
  # pinned by sha256 from https://releases.herdr.dev/{app,core}/latest.json,
  # which is the same manifest the official installer verifies against.
  #
  # Upstream's installer is imperative and SELF-UPDATING (~/.local/share, then
  # hourly checks). Both halves of that are switched off here, each by a
  # mechanism upstream built on purpose, not by patching:
  #
  #   - App updates: `checks_app()` (src/update.rs) only runs when `root()` is
  #     Some, and on Linux `find_root()` returns Some only if herdr-app.svg
  #     sits NEXT TO the binary — that is how upstream tells a release folder
  #     from cargo's target/. Installing the icon under share/icons instead of
  #     beside bin/herdr-app therefore makes the updater inert. Do not move
  #     the icon into $out/bin, and do not set HERDR_RELEASES_URL: either one
  #     switches hourly self-update back on, and it would then try to unpack
  #     a tarball into the read-only store.
  #
  #   - Core updates: `manager_of()` (herdr-core src/client.rs) reports the
  #     owning package manager from the canonicalized exe path, and
  #     `/nix/store/` is a case it handles by name — there is an upstream unit
  #     test asserting /nix/store/... yields "nix". So the core reports
  #     installed_by = "nix", the app's `check_core()` returns early, and
  #     `hc update` refuses with "update it in your Nix configuration".
  #
  # So both are pinned here and bumping is a deliberate edit: change the
  # version AND the matching hash below. Upstream ships often (multiple
  # releases a week), so expect this to lag; `latest.json` is the check.
  # Keep app and core compatible — the app manifest carries a `core_min`
  # (0.1.11 for app 0.1.12), and core is forward-compatible within a
  # "generation" (currently 1).
  herdrTarget =
    {
      x86_64-linux = "linux-x86_64";
      aarch64-linux = "linux-aarch64";
    }
    .${stdenvNoCC.hostPlatform.system}
      or (throw "herdr: no upstream build for ${stdenvNoCC.hostPlatform.system}");
in
# Static-pie, so nothing to patch and no library closure at all.
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "herdr-core";
  version = "0.1.17";

  src = fetchurl {
    url = "https://releases.herdr.dev/core/${finalAttrs.version}/herdr-core-${herdrTarget}.tar.gz";
    hash =
      {
        x86_64-linux = "sha256-guxEBD9olL/bcWuXm4fNpD/X+kawEE57e9k+ZNGpuHc=";
        aarch64-linux = "sha256-OjekVOxjSUz0MG2yZIH+nblmc9iIcjcB0k+KmSroq4w=";
      }
      .${stdenvNoCC.hostPlatform.system};
  };

  # The tarball is flat (binary + licences at the top level), so the usual
  # single-directory sourceRoot guess does not apply.
  sourceRoot = ".";

  installPhase = ''
    runHook preInstall
    install -Dm755 herdr-core "$out/bin/herdr-core"
    # `hc` is the short name upstream's installer also creates, and the one
    # its docs and error messages use.
    ln -s herdr-core "$out/bin/hc"
    install -Dm644 LICENSE "$out/share/doc/${finalAttrs.pname}/LICENSE"
    install -Dm644 THIRD-PARTY-NOTICES "$out/share/doc/${finalAttrs.pname}/THIRD-PARTY-NOTICES"
    runHook postInstall
  '';

  meta = {
    description = "Background server that runs terminals and coding agents for herdr";
    homepage = "https://herdr.dev/";
    license = lib.licenses.asl20;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "herdr-core";
  };
})
