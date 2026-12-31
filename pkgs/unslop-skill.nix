# heydamir/unslop — AI UI design/de-slopping skill for Claude Code
# (~/.claude/skills/unslop) and Antigravity CLI (~/.gemini/skills/unslop).
#
# Pinned by commit rev + SRI hash so activation works 100% offline.
#
# Version bump:
#   Check `gh api repos/heydamir/unslop/commits/main --jq .sha`, update `rev`
#   and `version` (date), then recompute `hash` via:
#     nix-prefetch-url --unpack https://github.com/heydamir/unslop/archive/<rev>.tar.gz
#     nix hash convert --hash-algo sha256 --to sri <hash>
{
  lib,
  stdenvNoCC,
  fetchFromGitHub,
}:
stdenvNoCC.mkDerivation {
  pname = "unslop-skill";
  version = "0-unstable-2026-12-31";

  src = fetchFromGitHub {
    owner = "heydamir";
    repo = "unslop";
    rev = "86c7e48a902b3ebab404a79489efdf16ae068773";
    hash = "sha256-QXzzfgelQU/rDVDEPJfwhVTEQwwLCs/Bdc04Tjfe3Sk=";
  };

  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -r skills/unslop/. "$out/"
    runHook postInstall
  '';

  meta = {
    description = "Unslop AI frontend design skill (Claude Code + Antigravity CLI)";
    homepage = "https://github.com/heydamir/unslop";
    license = lib.licenses.cc-by-40;
    platforms = lib.platforms.all;
  };
}
