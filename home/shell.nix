# Interactive shell, terminal, prompt, git, direnv, mise, and TUI dev tools.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  ############################################################
  # Shell + integrations (replaces the script's ~/.zshrc edits)
  ############################################################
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
    # Append ~/.local/bin to PATH for imperatively-installed user binaries:
    # pipx drops console scripts here (see pipx note in home.packages above),
    # and `claude update` maintains its own native install at
    # ~/.local/bin/claude. Appended (not prepended via home.sessionPath) so
    # the Nix-managed claude-code from the flake input still wins on PATH;
    # ~/.local/bin/claude exists but is shadowed, which silences `claude
    # update`'s PATH warning without changing which binary actually runs.
    # In initExtra (interactive-shell .zshrc) because Ghostty (and most
    # terminal emulators) launch zsh as a non-login interactive shell, so
    # .zprofile never sources; .zshrc does. `typeset -U path` dedupes if a
    # parent shell already appended it.
    initContent = lib.mkMerge [
      ''
        typeset -U path
        path+=("$HOME/.local/bin")
      ''

      # direnv's hook, pinned AFTER mise's `activate` (default order 1000) —
      # see programs.direnv below for why the order is load-bearing. Owned
      # here instead of via programs.direnv.enableZshIntegration, whose line
      # sits at the same default priority as mise's, so which came first was
      # an accident of module order rather than something the config said.
      (lib.mkAfter ''
        eval "$(${lib.getExe config.programs.direnv.package} hook zsh)"
      '')
    ];
  };

  # nix-index + comma, backed by nix-index-database's prebuilt index (the
  # module imported above sets programs.nix-index.package to a nix-locate
  # wrapped around the pinned database, and symlinks that database into
  # ~/.cache/nix-index/files for anything that reads the default location).
  #
  #   - zsh integration installs a command_not_found_handler, so typing a
  #     command that isn't installed prints which nixpkgs attribute(s)
  #     provide it instead of a bare "command not found". This is the only
  #     handler: NixOS's own programs.command-not-found is disabled in
  #     profiles/base.nix (it reads a channel-built programs.sqlite that a
  #     flake system doesn't have).
  #   - comma: `, cowsay hi` looks the binary up in the index and runs it via
  #     `nix shell` without installing anything. The module's wrapper bakes
  #     the database in; don't also add `comma` or `nix-index` to
  #     home.packages, or they collide with these wrappers.
  #
  # The index is as fresh as the flake.lock pin — `nix flake update
  # nix-index-database` pulls upstream's latest weekly build.
  programs.nix-index = {
    enable = true;
    enableZshIntegration = true;
  };
  programs.nix-index-database.comma.enable = true;

  programs.zoxide = {
    enable = true;
    enableZshIntegration = true;
    options = [ "--cmd cd" ]; # cd -> zoxide, matching the script
  };

  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
    # Hand Ctrl-R cleanly to Atuin below while keeping fzf's Alt-C / Ctrl-T widgets.
    historyWidget.command = "";
  };

  # atuin — searchable, directory- and exit-code-aware SQLite shell history
  # on Ctrl-R (#293). Kept 100% local (`auto_sync = false`, no cloud account;
  # can point at a self-hosted `services.atuin` on sjr-outpost later).
  # `--disable-up-arrow` preserves standard instant Up-arrow recall in zsh.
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
      filter_mode_shell_up_key_binding = "directory";
      secrets_filter = true;
    };
  };

  programs.eza = {
    enable = true;
    enableZshIntegration = true;
  };

  # yazi — fast Rust terminal file manager with native Ghostty Kitty-graphics
  # image/PDF/SVG/archive previews (#292). `shellWrapperName = "y"` installs
  # the zsh `y` function that changes the shell's cwd on exit. `theme` is left
  # unset so Noctalia's community `yazi` template (home/noctalia.nix) can write
  # `~/.config/yazi/flavors/noctalia.yazi/` and `~/.config/yazi/theme.toml`.
  programs.yazi = {
    enable = true;
    enableZshIntegration = true;
    shellWrapperName = "y";
    extraPackages = with pkgs; [
      poppler-utils # PDF previews (`pdftoppm`)
      p7zip # archive previews (`7z`)
      resvg # crisp SVG previews
    ];
    settings = {
      mgr = {
        ratio = [
          1
          3
          4
        ];
        sort_by = "natural";
        sort_dir_first = true;
        show_hidden = false;
        show_symlink = true;
      };
      preview = {
        max_width = 1600;
        max_height = 1200;
      };
    };
  };

  # bat — syntax-highlighted `cat` (see shellAliases above).
  #
  # Noctalia owns the palette via its community `bat` template (enabled in
  # community_ids above): the template writes
  # ~/.config/bat/themes/noctalia.tmTheme from the current Material palette,
  # then apply.sh appends `--theme=noctalia` to ~/.config/bat/config and runs
  # `bat cache --build` so the theme registers.
  #
  # That in-place edit requires a writable config. Not setting
  # `programs.bat.config` here is NOT sufficient to get one: enabling
  # programs.ghostty flips its `installBatSyntax` (which defaults to
  # `package != null`), and that sets `programs.bat.config.map-syntax`
  # behind our back — home-manager's bat module materializes bat/config
  # whenever `config != {}`, so the file became a read-only store symlink
  # anyway. apply.sh opens with `touch "$config_file"` under
  # `set -euo pipefail`, which fails on it and aborts the whole script.
  #
  # So force the option set empty to free the path, and re-add ghostty's
  # map-syntax line in the writable seed below. mkForce only clears
  # `config`; `programs.bat.syntaxes.ghostty` still installs
  # bat/syntaxes/ghostty.sublime-syntax (a separate file, no collision) and
  # the module's batCache hook still runs, so ghostty-config highlighting is
  # preserved.
  programs.bat.enable = true;
  programs.bat.config = lib.mkForce { };

  # starship — prompt. Noctalia owns the palette now (issue #62). The
  # `starship` builtin template writes ~/.cache/noctalia/starship-palette.toml
  # and its apply.sh injects a `[palettes.noctalia]` block into
  # ~/.config/starship.toml between markers. That in-place edit REQUIRES a
  # writable config, so — unlike ghostty — we can't let home-manager own
  # starship.toml as a read-only store symlink (settings must be empty or HM
  # writes the file and Noctalia clobbers it). Instead we keep programs.starship
  # enabled only for the shell init and seed a writable base config in
  # home.activation.starshipConfigSeed below.
  #
  # Module styles reference Noctalia's palette color NAMES, which are
  # Catppuccin-compatible (text/subtext/overlay/…) — NOT the old
  # accent/dim/faint/bright/fg. Remap under m3-monochrome (all grayscale):
  #   accent/git_status → subtext1   bright/root → text
  #   fg/directory      → text       dim  → overlay1   faint → overlay0
  # The [palettes.noctalia] table itself is deliberately NOT defined here —
  # Noctalia injects it; defining it too would make a duplicate TOML table.
  programs.starship.enable = true;

  # ghostty — primary terminal (see Umbriel binds + home.sessionVariables.TERMINAL).
  # Noctalia owns the theme now (issue #62): the `ghostty` builtin template
  # renders the colors to ~/.config/ghostty/themes/noctalia, and its apply.sh
  # no-ops on THIS config the moment it sees `theme = noctalia` already set —
  # so our read-only home-manager symlink is never materialized/clobbered
  # (that clobber is exactly what broke the first v5 rebuild). Under
  # theme.wallpaper_scheme = "m3-monochrome" the generated palette stays
  # grayscale, matching the nvim mono aesthetic. font stays declarative.
  programs.ghostty = {
    enable = true;
    settings = {
      theme = "noctalia";
      font-family = "JetBrainsMono Nerd Font";
      font-size = 11;
    };
  };

  # lazygit — git TUI. Colors take YAML list form: [hex, "bold"] etc.
  # nerdFontsVersion = "3" to match the JetBrainsMono Nerd Font shipped
  # in profiles/desktop.nix.
  programs.lazygit = {
    enable = true;
    settings = {
      gui = {
        nerdFontsVersion = "3";
        theme = {
          activeBorderColor = [
            "#cccccc"
            "bold"
          ];
          inactiveBorderColor = [ "#3c3c3c" ];
          searchingActiveBorderColor = [
            "#dddddd"
            "bold"
          ];
          selectedLineBgColor = [ "#191919" ];
          optionsTextColor = [ "#aaaaaa" ];
          cherryPickedCommitBgColor = [ "#3c3c3c" ];
          cherryPickedCommitFgColor = [ "#cccccc" ];
          markedBaseCommitBgColor = [ "#3c3c3c" ];
          markedBaseCommitFgColor = [ "#cccccc" ];
          unstagedChangesColor = [ "#dddddd" ];
          defaultFgColor = [ "#aaaaaa" ];
        };
      };
    };
  };

  # mise for per-project runtime pins (python/node/go)
  #
  # nix-ld (in profiles/desktop.nix) is what makes mise's pre-built binaries
  # runnable on NixOS at all — without it the linker path under /lib64
  # 404s and nothing launches. The settings below tune *which* pre-built
  # binaries mise reaches for.
  #
  # python.compile / node.compile = false force mise to use the precompiled
  # binaries (python-build-standalone for python; nodejs.org tarballs for
  # node) rather than building from source via python-build / node-build.
  # Compiling needs a full build toolchain on PATH (gcc, make, openssl-dev,
  # bzip2-dev, readline-dev, sqlite-dev, …) — exactly the FHS-shaped pile of
  # dev libs NixOS doesn't make convenient. Both also default to "try
  # precompiled, fall back to compile" and the fallback path is silent;
  # pinning to `false` turns it into a loud failure instead of a 5-minute
  # source build that ends in `make: command not found`. go is precompiled
  # only — no equivalent knob — and nix-ld alone covers it at runtime.
  programs.mise = {
    enable = true;
    enableZshIntegration = true;
    globalConfig = {
      tools = {
        python = "latest";
        node = "lts";
        pnpm = "latest";
        go = "latest";
      };
      settings = {
        python.compile = false;
        node.compile = false;
      };
    };
  };

  # direnv + nix-direnv — per-project Nix dev shells, loaded on `cd`.
  #
  # A project with a flake.nix devShell and an `.envrc` containing `use flake`
  # gets that shell's tools + env on entry and drops them on exit. Scaffold one
  # with `nix flake init -t ~/nixos-setup#<python|node|rust|go>` (the
  # `templates` output in flake.nix). nix-direnv replaces direnv's built-in
  # `use flake` with a cached one: the evaluated env is kept in .direnv/ and
  # GC-rooted, so re-entering is instant and `nix-collect-garbage` doesn't
  # pull the shell out from under an open project. (.direnv/ is already in
  # the restic excludes in profiles/desktop.nix.)
  #
  # Coexistence with mise (above) — both hook zsh's prompt and both edit PATH,
  # so the split is by intent: mise owns the *global* default toolchains
  # (python/node/go everywhere), direnv owns *per-project* Nix shells. Inside
  # a direnv-loaded project the devShell's python/node/go must win over
  # mise's, and that rests on two things:
  #   1. mise's `activate_aggressive` stays at its default (false), so mise
  #      leaves PATH entries added after its activation ahead of its own tool
  #      dirs instead of re-prepending itself. Leave it alone or devShells get
  #      silently shadowed.
  #   2. direnv's precmd hook runs AFTER mise's on every prompt (mise's docs:
  #      a prompt hook that runs after mise's decides the final order). That
  #      is why the hook line lives in programs.zsh.initContent under
  #      lib.mkAfter rather than enableZshIntegration — see above.
  # Don't also put a mise.toml in a
  # direnv project — two tools managing one directory's toolchain is
  # ambiguous by construction. (`programs.direnv.mise.enable` — the reverse
  # wiring, `use mise` inside .envrc — is deliberately off for the same
  # reason.)
  #
  # Quieter prompt: direnv normally prints every exported var name on each
  # load ("direnv: export +AR +AS +CC …" — dozens for a Nix shell).
  # hide_env_diff drops that list but keeps the one-line "loading" notice, so
  # it's still obvious when an env changed. warn_timeout raises the "taking a
  # while" nag from 5s to 30s, since the FIRST load of a flake shell
  # legitimately builds/fetches; cached loads are instant regardless. State is
  # surfaced in the prompt by starship's direnv module instead (enabled in
  # the starshipConfigSeed below).
  #
  # enableGitIntegration (off by default in home-manager) adds `.direnv/` to
  # programs.git's global ignores, so a project scaffolded without a template
  # .gitignore never commits the cache either.
  programs.direnv = {
    enable = true;
    # The zsh hook is added by hand in programs.zsh.initContent (ordered
    # after mise); letting the module add it too would hook twice.
    enableZshIntegration = false;
    enableGitIntegration = true;
    nix-direnv.enable = true;
    config.global = {
      hide_env_diff = true;
      warn_timeout = "30s";
    };
  };

  # The global gitignore used to be a hand-written file. Its one pattern now
  # lives in programs.git.ignores above. force = true lets the first switch
  # replace that unmanaged file instead of aborting with "would be clobbered".
  # Nothing is lost: the file only ever held that one pattern.
  xdg.configFile."git/ignore".force = true;

  programs.git = {
    enable = true;
    # Global gitignore (~/.config/git/ignore). Once anything sets git ignores
    # (programs.direnv's enableGitIntegration adds `.direnv/`), home-manager
    # owns this file, so every global pattern has to be declared here.
    # Claude Code's per-user, per-repo permission overrides must never be
    # committed. This was a hand-written ~/.config/git/ignore before.
    ignores = [ "**/.claude/settings.local.json" ];
    settings = {
      user = {
        name = "Scott J Roberts";
        # GitHub's "no-reply" form for this account (numeric user ID +
        # username). Lets the repo go public without putting the real
        # email in future commits' diffs / Author lines, while still
        # being correctly attributed on GitHub.
        email = "44774+sroberts@users.noreply.github.com";
      };
      # Delegate GitHub HTTPS auth to gh so git push uses the token gh stores
      # in the system keyring. Declared here because home-manager renders
      # ~/.config/git/config as a read-only store symlink — `gh auth setup-git`
      # can't write into it at runtime.
      credential."https://github.com".helper = "!gh auth git-credential";
      credential."https://gist.github.com".helper = "!gh auth git-credential";
    };
  };

  # Jujutsu (`jj`) + `jjui` TUI (#294): Git-compatible VCS with first-class
  # stacked-branch workflows (replaces manual multi-PR `git rebase` chains
  # while interoperating seamlessly with colocated Git repos and `gh`).
  programs.jujutsu = {
    enable = true;
    settings = {
      user = {
        name = "Scott J Roberts";
        email = "44774+sroberts@users.noreply.github.com";
      };
      ui = {
        default-command = "log";
        editor = "nvim";
        diff-formatter = ":git";
      };
      snapshot = {
        auto-update-stale = true;
      };
    };
  };

  programs.jjui.enable = true;

}
