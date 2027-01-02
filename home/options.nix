# Internal Home Manager options shared across modular files under home/.
{ lib, ... }:
{
  options.my = {
    scripts = lib.mkOption {
      type = lib.types.attrsOf lib.types.package;
      default = { };
      internal = true;
      description = "User-level writeShellApplication helpers shared across modules.";
    };
    screensaverAppId = lib.mkOption {
      type = lib.types.str;
      default = "dev.sjr.screensaver";
      internal = true;
      description = "Ghostty app-id used by the fullscreen screensaver.";
    };
    umbriel.keybindDocs = lib.mkOption {
      type = lib.types.listOf (lib.types.attrsOf lib.types.str);
      default = [ ];
      internal = true;
      description = "Title, category, and keys of each categorised Umbriel bind, read by the project page build (site/).";
    };
    umbriel.extraHeader = lib.mkOption {
      type = lib.types.str;
      default = "";
      internal = true;
      description = "Optional leading comment block prepended to ~/.config/umbriel/config.toml before validation (e.g. keybind group metadata for soul/umbriel-keybinds).";
    };
    ai.models = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {
        agent = "qwen3.6:35b-a3b";
        fast = "nemotron-3.5-bolt:e4b";
        alt = "gemma4:26b-a4b";
      };
      internal = true;
      description = "Shared local Ollama model roles (mirrors services.ollama.loadModels in profiles/desktop.nix).";
    };
    ai.mcpServers = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      internal = true;
      description = "Canonical MCP server definitions shared across Crush, Claude Code, Hermes, Antigravity, and the agent machine map.";
    };
  };
}
