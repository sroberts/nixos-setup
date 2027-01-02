# Lightweight CLI-only home-manager config for headless servers.
#
# Shares Scott's shell muscle memory (zsh, starship, zoxide, fzf, eza, bat,
# git/gh) without pulling any desktop stack (Umbriel, Noctalia, Ghostty, webapps,
# GUI packages, voxtype) onto small ARM/headless boxes.
{
  inputs,
  pkgs,
  ...
}:

{
  imports = [
    inputs.nix-index-database.homeModules.nix-index
  ];

  home.username = "sroberts";
  home.homeDirectory = "/home/sroberts";
  home.stateVersion = "26.05";

  home.packages = with pkgs; [
    btop
    fd
    jq
    neovim
    nvd
    ripgrep
    tree
  ];

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    shellAliases = {
      ls = "eza";
      ll = "eza -l";
      la = "eza -la";
      tree = "eza --tree";
      cat = "bat";
    };
    initContent = ''
      typeset -U path
      path+=("$HOME/.local/bin")
    '';
  };

  programs.nix-index = {
    enable = true;
    enableZshIntegration = true;
  };
  programs.nix-index-database.comma.enable = true;

  programs.zoxide = {
    enable = true;
    enableZshIntegration = true;
    options = [ "--cmd cd" ];
  };

  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
    historyWidget.command = "";
  };

  programs.atuin = {
    enable = true;
    enableZshIntegration = true;
    flags = [ "--disable-up-arrow" ];
    settings = {
      auto_sync = false;
      update_check = false;
      sync_address = "";
      style = "compact";
      inline_height = 20;
      search_mode = "fuzzy";
      secrets_filter = true;
    };
  };

  programs.eza = {
    enable = true;
    enableZshIntegration = true;
  };

  programs.bat.enable = true;

  programs.starship = {
    enable = true;
    enableZshIntegration = true;
    settings = {
      add_newline = false;
      hostname.ssh_only = false;
      username.show_always = true;
    };
  };

  programs.tmux = {
    enable = true;
    mouse = true;
    escapeTime = 10;
    historyLimit = 10000;
  };

  programs.gh.enable = true;

  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "Scott J Roberts";
        email = "44774+sroberts@users.noreply.github.com";
      };
    };
  };

  programs.home-manager.enable = true;
}
