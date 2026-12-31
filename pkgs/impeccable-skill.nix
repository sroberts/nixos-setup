# pbakaus/impeccable — AI frontend design skill + static native engine binary
# for Claude Code (~/.claude/skills/impeccable) and Antigravity CLI
# (~/.gemini/skills/impeccable).
#
# Replaces the switch-time `npx --yes impeccable install` activation hook (#213)
# with hash-pinned GitHub release artifacts so activation works 100% offline
# and every machine gets identical skill files and engine bits.
#
# Version bump:
#   1. Check https://github.com/pbakaus/impeccable/releases for the latest
#      `skill-v<ver>` release (`universal.zip`).
#   2. Fetch `universal.zip` and inspect `.claude/skills/impeccable/scripts/VERSION`
#      and `.claude/skills/impeccable/scripts/engine-checksums.txt` for the
#      matching `engine-v<engineVersion>` release and its linux-x64/arm64 SHA256s.
#   3. Update `version`, `engineVersion`, and SRI hashes below
#      (`nix hash convert --hash-algo sha256 --to sri <hex>`).
{
  lib,
  stdenvNoCC,
  fetchurl,
  unzip,
}:
let
  version = "4.13.22";
  engineVersion = "0.1.57";

  engineArch =
    {
      x86_64-linux = "x64";
      aarch64-linux = "arm64";
    }
    .${stdenvNoCC.hostPlatform.system}
      or (throw "impeccable-skill: unsupported platform ${stdenvNoCC.hostPlatform.system}");

  skillZip = fetchurl {
    url = "https://github.com/pbakaus/impeccable/releases/download/skill-v${version}/universal.zip";
    hash = "sha256-1j96oWnW9/iEDl9QPMG8Y6TpqZM1Dk6EY4Q3+PhpxYY=";
  };

  engineBin = fetchurl {
    url = "https://github.com/pbakaus/impeccable/releases/download/engine-v${engineVersion}/impeccable-linux-${engineArch}";
    hash =
      {
        x86_64-linux = "sha256-FRfhdrtcb/5MvsEV2vFg1buZP8YS0/upQquHPeHrXzo=";
        aarch64-linux = "sha256-SQYcLXQ2nnyGiW8OSh7nhIHCZA8Rz9jJY8kpOYDAn5k=";
      }
      .${stdenvNoCC.hostPlatform.system};
  };
in
stdenvNoCC.mkDerivation {
  pname = "impeccable-skill";
  inherit version;

  dontUnpack = true;
  dontBuild = true;
  nativeBuildInputs = [ unzip ];

  installPhase = ''
    runHook preInstall
    mkdir -p work "$out"
    unzip -q ${skillZip} ".claude/skills/impeccable/*" ".gemini/skills/impeccable/*" -d work

    cp -r work/.claude/skills/impeccable "$out/claude"
    cp -r work/.gemini/skills/impeccable "$out/gemini"

    for dir in "$out/claude" "$out/gemini"; do
      chmod +x "$dir/scripts/impeccable"
      install -Dm755 ${engineBin} "$dir/scripts/bin/linux-${engineArch}/impeccable"
    done
    runHook postInstall
  '';

  meta = {
    description = "Impeccable AI frontend design skill and static engine binary";
    homepage = "https://impeccable.style";
    license = lib.licenses.asl20;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
}
