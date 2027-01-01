# Containers (Docker) and local LLM serving (Ollama declarative model roles).
{
  # Rootless Docker — avoids adding `sroberts` to the root-equivalent `docker`
  # group (where any user process can bind-mount `/` and escalate to root) and
  # keeps container networking inside a user namespace (no host iptables chains
  # competing with nftables). `setSocketVariable` exports
  # `DOCKER_HOST=unix://$XDG_RUNTIME_DIR/docker.sock` so `docker`,
  # `docker compose`, and `lazydocker` work unmodified.
  virtualisation.docker = {
    enable = false;
    rootless = {
      enable = true;
      setSocketVariable = true;
      autoPrune.enable = true;
    };
  };

  services.ollama = {
    enable = true;
    # GPU backend (ollama-rocm, rocmOverrideGfx, OLLAMA_IGPU_ENABLE) is
    # hardware-specific and declared per-host (see hosts/sjr-fw13/default.nix).
    # Keep a loaded model resident for a day instead of Ollama's 5 minutes,
    # as Hermes' Ollama guide recommends: Hermes' ~20 GB model otherwise
    # unloads between sessions and every new one waits for the reload.
    environmentVariables.OLLAMA_KEEP_ALIVE = "24h";
    # Pulled on first start by ollama-model-loader.service.
    # Trimmed to three explicit roles (#235) so Hermes, Crush, voxtype, and
    # quick-ask share one coherent set instead of pulling 8 overlapping models
    # (~80 GB). Pull any one-off comparison models by hand via `ollama pull`.
    #
    # Keep in sync with `config.my.ai.models` in home/options.nix:
    #   - agent : qwen3.6:35b-a3b       — ~22 GB MoE (3B active, vision + tools
    #             + thinking, 256K ctx). Default for Hermes and Crush `large`.
    #   - fast  : nemotron-3.5-bolt:e4b — ~7.2 GB on disk (~3.1 GB loaded with
    #             q8_0 KV, 4B effective active, vision + tools + thinking).
    #             Crush `small` task agent, voxtype dictation post-processing
    #             (`think: false`, ~1s warm), and the quick-ask box.
    #   - alt   : gemma4:26b-a4b        — ~18 GB MoE (4B active, tools +
    #             thinking, 256K ctx). Side-by-side comparison model.
    loadModels = [
      "qwen3.6:35b-a3b"
      "nemotron-3.5-bolt:e4b"
      "gemma4:26b-a4b"

      # NVIDIA Dory 2.0 4B (nvidia/NVIDIA-Nemotron-Labs-Dory2.0-4B-GGUF) is NOT
      # here yet: its looped/recurrent architecture requires an unmerged
      # llama.cpp PR (ggml-org/llama.cpp#32766) and is not yet supported by
      # stock Ollama. Revisit for the `fast` role once Ollama adds native
      # support.

      # inkling-2-mini (26b-a5b) is NOT here: same size class as the two MoE
      # models above; pull by hand if comparing.
    ];
  };
}
