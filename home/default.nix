# Desktop Home Manager entrypoint — imports external modules, feature modules
# under home/, and wires locally packaged derivations from pkgs/.
{
  config,
  inputs,
  pkgs,
  ...
}:
{
  imports = [
    inputs.noctalia.homeModules.default
    # niri-nix's home-manager module. niri-flake's NixOS module used to pull
    # its home-manager side in implicitly; niri-nix keeps them separate, so it
    # is imported explicitly here.
    inputs.niri.homeModules.default
    # Umbriel's home-manager module (`programs.umbriel.*`), installed
    # side-by-side with niri.
    inputs.umbriel.homeModules.default
    # Luciole's home-manager module (`programs.luciole.*`), Noctalia's native
    # Wayland file manager (replaces Nautilus).
    inputs.luciole.homeModules.default
    # Prebuilt nix-index database + comma; configured in home/shell.nix.
    inputs.nix-index-database.homeModules.default
    # Hermes Agent's own module; configured in home/ai.nix.
    inputs.hermes-agent.homeManagerModules.default

    ./options.nix
    ./scripts.nix
    ./screensaver.nix
    ./webapps.nix
    ./noctalia.nix
    ./niri.nix
    ./umbriel.nix
    ./shell.nix
    ./ai.nix
    ./packages.nix
    ./activation.nix
  ];

  home.username = "sroberts";
  home.homeDirectory = "/home/sroberts";
  home.stateVersion = "26.05";
  home.sessionVariables.TERMINAL = "ghostty";
  programs.home-manager.enable = true;

  my.packages = {
    qq = pkgs.callPackage ../pkgs/qq.nix { };
    tally = pkgs.callPackage ../pkgs/tally.nix { };
    herdr-core = pkgs.callPackage ../pkgs/herdr-core.nix { };
    herdr-app = pkgs.callPackage ../pkgs/herdr-app.nix {
      herdr-core = config.my.packages.herdr-core;
    };
    voxtypeParakeetModel = pkgs.callPackage ../pkgs/voxtype-parakeet-model.nix { };
    impeccable-skill = pkgs.callPackage ../pkgs/impeccable-skill.nix { };
    unslop-skill = pkgs.callPackage ../pkgs/unslop-skill.nix { };
  };

  # Default browser. Signal's Electron shell rewrites ~/.config/mimeapps.list
  # on first launch when no default is set, hijacking http/https/text/html
  # for itself — so `xdg-open https://...` (e.g. `gh auth refresh`) opens
  # Signal instead of a browser. home-manager replaces mimeapps.list with a
  # store-path symlink, which Signal can't clobber.
  #
  # The handler is open-link.desktop (xdg.desktopEntries), not
  # chromium-browser.desktop directly: it opens the URL in the same Chromium
  # and then focuses that window, which niri otherwise never does for a link
  # handed to an already-running Chromium (`openLink` in the let block).
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "text/html" = "open-link.desktop";
      "x-scheme-handler/http" = "open-link.desktop";
      "x-scheme-handler/https" = "open-link.desktop";
      "x-scheme-handler/about" = "open-link.desktop";
      "x-scheme-handler/unknown" = "open-link.desktop";
      # Claude Code's URL handler (claude-cli://...) — preserved from the
      # runtime mimeapps.list so `claude` URL launches still work.
      "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
      # Default file manager (`xdg-open <dir>`, browser "Show in folder") and
      # archive handler (Luciole v1.1.0+ browses and drag-extracts archives
      # natively).
      "inode/directory" = "dev.noctalia.luciole.desktop";
      "application/zip" = "dev.noctalia.luciole.desktop";
      "application/x-tar" = "dev.noctalia.luciole.desktop";
      "application/x-7z-compressed" = "dev.noctalia.luciole.desktop";
      "application/vnd.rar" = "dev.noctalia.luciole.desktop";
      "application/x-rar" = "dev.noctalia.luciole.desktop";
      "application/x-rar-compressed" = "dev.noctalia.luciole.desktop";
      "application/x-compressed-tar" = "dev.noctalia.luciole.desktop";
      "application/x-bzip2-compressed-tar" = "dev.noctalia.luciole.desktop";
      "application/x-bzip-compressed-tar" = "dev.noctalia.luciole.desktop";
      "application/x-xz-compressed-tar" = "dev.noctalia.luciole.desktop";
      "application/x-zstd-compressed-tar" = "dev.noctalia.luciole.desktop";
      "application/gzip" = "dev.noctalia.luciole.desktop";
      "application/x-bzip2" = "dev.noctalia.luciole.desktop";
      "application/x-xz" = "dev.noctalia.luciole.desktop";
      "application/zstd" = "dev.noctalia.luciole.desktop";
    };
  };
}
