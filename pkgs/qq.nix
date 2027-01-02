{ buildGoModule, fetchFromGitHub }:
# JFryy/qq — jq-like CLI with interchangeable format transcodings. Not in
# nixpkgs; packaged inline so it survives reinstalls instead of needing a
# post-boot `go install`.
buildGoModule rec {
  pname = "qq";
  version = "0.3.4";
  src = fetchFromGitHub {
    owner = "JFryy";
    repo = "qq";
    rev = "v${version}";
    hash = "sha256-GLZKDKJEtZIsOMj9V7q2Po7DDelhl1tg1DOyihOw2bk=";
  };
  vendorHash = "sha256-x4tEGE/ewE4SjUm9m+NTbKZVLNJsvbNg03Wdw7s4qhI=";
  meta = {
    description = "jq-like query tool that reads and writes JSON, YAML, TOML, XML, CSV and more";
    homepage = "https://github.com/JFryy/qq";
  };
}
