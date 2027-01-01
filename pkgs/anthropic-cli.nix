# anthropics/anthropic-cli (`ant`) — official CLI for the Claude API.
# Not in nixpkgs; packaged from upstream's static Linux release tarballs for
# both architectures this flake targets (`x86_64-linux` and `aarch64-linux`).
#
# Version bump:
#   Check https://github.com/anthropics/anthropic-cli/releases/latest, update
#   `version` below, and convert the two linux `.tar.gz` entries in
#   `ant_<ver>_checksums.txt` to SRI:
#     nix hash convert --hash-algo sha256 --to sri <hex>
{
  lib,
  stdenvNoCC,
  fetchurl,
  installShellFiles,
}:
let
  antArch =
    {
      x86_64-linux = "amd64";
      aarch64-linux = "arm64";
    }
    .${stdenvNoCC.hostPlatform.system}
      or (throw "anthropic-cli: no upstream build for ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "anthropic-cli";
  version = "2.19.0";

  src = fetchurl {
    url = "https://github.com/anthropics/anthropic-cli/releases/download/v${finalAttrs.version}/ant_${finalAttrs.version}_linux_${antArch}.tar.gz";
    hash =
      {
        x86_64-linux = "sha256-m7N6YoIH8ZqslajVdr8MgKSHb+uap8f3tFP7GCkZWU0=";
        aarch64-linux = "sha256-6DhJkd7VsMJZzHO0n7gU8X076iOHiAwOI97KylCSi74=";
      }
      .${stdenvNoCC.hostPlatform.system};
  };

  nativeBuildInputs = [ installShellFiles ];

  # Flat tarball (binary, completions/, man/, and licenses at the top level).
  sourceRoot = ".";
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 ant "$out/bin/ant"
    installManPage man/man1/ant.1.gz
    installShellCompletion --cmd ant \
      --bash completions/ant.bash \
      --fish completions/ant.fish \
      --zsh completions/ant.zsh
    install -Dm644 LICENSE "$out/share/doc/${finalAttrs.pname}/LICENSE"
    install -Dm644 LICENSE-MIT "$out/share/doc/${finalAttrs.pname}/LICENSE-MIT"
    runHook postInstall
  '';

  meta = {
    description = "The CLI for the Claude API";
    homepage = "https://github.com/anthropics/anthropic-cli";
    license = lib.licenses.asl20;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "ant";
  };
})
