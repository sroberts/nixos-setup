{ fetchurl, linkFarm }:
# Parakeet model for voxtype dictation (services.voxtype below), fetched
# reproducibly into the store instead of via `voxtype setup --download` /
# the HM module's `loadModels`, which download imperatively into ~/.local
# at service start. Parakeet's model is a directory of files, so each file
# is a fetchurl pinned to one Hugging Face commit (not `main`, which upstream
# re-uploads to) and linkFarm assembles the directory voxtype expects.
# Repo, file names and the int8 choice match voxtype's own
# `parakeet-tdt-0.6b-v3-int8` catalog entry; the two big files' hashes are
# the LFS sha256s Hugging Face publishes for that commit.
#
# Why Parakeet TDT 0.6b v3 over Whisper: Whisper (small.en) kept returning
# empty or "♪♪" transcripts for longer and quieter clips, its known
# hallucination mode; Parakeet is a transducer, so it doesn't invent text
# over silence, and it adds punctuation and capitalisation itself.
# Why int8: voxtype-onnx runs it on the CPU (nixpkgs' onnxruntime has no
# ROCm/MIGraphX provider for the 780M), where the 652 MB int8 encoder is
# several times faster than the 2.6 GB fp32 one at near-identical accuracy.
let
  rev = "8f23f0c03c8761650bdb5b40aaf3e40d2c15f1ce";
  hf = name: hash: {
    inherit name;
    path = fetchurl {
      url = "https://huggingface.co/istupakov/parakeet-tdt-0.6b-v3-onnx/resolve/${rev}/${name}";
      inherit hash;
    };
  };
in
linkFarm "parakeet-tdt-0.6b-v3-int8" [
  (hf "encoder-model.int8.onnx" "sha256-YTnS+n4bCGCXsnfHFJcl7bq4nMfHrmSyPHQb5AVa/wk=")
  (hf "decoder_joint-model.int8.onnx" "sha256-7qdIPuPRowN12u3I7YPjlgyRsJiBISeg2Z0ciXdmenA=")
  (hf "vocab.txt" "sha256-1YVEZ56kvGrFY9H1Ret9R0vWz6Rn8KbiwdwcfTfjw10=")
  (hf "config.json" "sha256-ZmkDx2uXmMrywhCv1PbNYLCKjb+YAOyNejvA0hSKxGY=")
]
