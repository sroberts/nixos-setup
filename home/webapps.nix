# Declarative Chromium --app web apps, launcher entries, and Mod+Alt+W picker.
{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}:
let
  inherit (import ./lib/compositor.nix) compositorDetectFn shQuoteCmdFn;
  ############################################################
  # Web apps (Omarchy-style): Chromium `--app=URL` windows
  ############################################################
  # Each entry becomes its own launcher entry (xdg.desktopEntries, in the
  # body below) that opens a chrome-less Chromium window on one site. This
  # replaces Chromium's "Install page as app" PWA shortcuts, which Chromium
  # writes imperatively into ~/.local/share/applications/chrome-<extid>-*.desktop
  # — keyed by a random-looking extension id, with the icon fetched at click
  # time — so they never survived a reinstall. Adding a web app is one line
  # here; the icon is pinned by hash, so nothing is downloaded at runtime.
  #
  # Fields:
  #   name   — launcher label.
  #   url    — public site, opened as-is.
  #   tailnetHost + path — self-hosted site on the tailnet instead of `url`.
  #            The full URL is https://<tailnetHost>.<MagicDNS suffix><path>,
  #            with the suffix read from tailscaled at LAUNCH time. It is not
  #            written down because THIS REPO IS PUBLIC and a tailnet name is
  #            a private identifier for a live network (same reasoning as
  #            wishlist-ts above). The host labels themselves are just
  #            service names.
  #   icon   — a store path. Public icons are pinned-commit raw URLs so the
  #            hash stays valid: homarr-labs/dashboard-icons, or the app's own
  #            repo for the Outpost apps that are public. Private repos can't
  #            be fetched without a token, so their icons are vendored under
  #            assets/webapps/; apps with no icon of their own use a generic
  #            Adwaita one (the desktop icon theme below).
  #   actions — optional right-click shortcuts (name → path on the same host).
  #            They always open a new window (`webapp-launch --new`), since
  #            focusing the open one would drop the action's view.
  #
  # Every entry is also listed in the Mod+Alt+W picker (`webappMenu`), and
  # every launch focuses the app's open window instead of opening a second
  # one (see webappLaunch).
  #
  # Window identity (for niri window rules / launch-or-focus): Chromium names
  # an `--app=URL` window's Wayland app-id
  #     chrome-<host>_<path>-<profile>
  # with '/' (and any other path-illegal char) replaced by '_'. Source:
  # web_app::GenerateApplicationNameFromURL() builds "<host>_<path>", and
  # shell_integration_linux::GetXdgAppIdForWebApp() feeds that through
  # GetShortcutFileName() ("chrome-" + app + "-" + profile dir, illegal chars
  # → '_'). So https://claude.ai/ opens as `chrome-claude.ai__-Default`. The
  # QUERY string is not part of the app-id, but the PATH is — which is why
  # every action below stays on its app's start path (a different path would
  # be a different app-id, i.e. a window that launch-or-focus and window
  # rules would not recognise). The app-id is fixed when the window opens,
  # so navigating inside it (or out to the Outpost login and back) keeps it.
  # Tailnet apps' app-ids contain the tailnet suffix
  # (`chrome-yarr.<tailnet>.ts.net__-Default`), so they can't carry an exact
  # StartupWMClass here; webapp-launch works theirs out at launch time.
  #
  # Do NOT also install any of these with Chromium's "Install page as app":
  # that adds a second, imperative launcher entry with the same name (it
  # happened with Claude) whose windows nothing here recognises.
  webApps = {
    claude = {
      name = "Claude";
      url = "https://claude.ai/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/homarr-labs/dashboard-icons/59f1e9a4108f4f510f41e9588f078631de1e1405/svg/claude-ai.svg";
        hash = "sha256-nmYj6cA0YsUfDPcfJOOL7I5uG5MJI2PmPfWApvCk2+A=";
      };
    };
    gmail = {
      name = "Gmail";
      url = "https://mail.google.com/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/homarr-labs/dashboard-icons/59f1e9a4108f4f510f41e9588f078631de1e1405/svg/gmail.svg";
        hash = "sha256-3rk6+CjZExIr4mLNwHxcq2tWCajoLIhbfYQbc1+uFn4=";
      };
    };
    google-calendar = {
      name = "Google Calendar";
      url = "https://calendar.google.com/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/homarr-labs/dashboard-icons/59f1e9a4108f4f510f41e9588f078631de1e1405/svg/google-calendar.svg";
        hash = "sha256-V+WWbplBZ/GMcplK94aTwcm3o9My1zzLeEBZOVGjlJo=";
      };
    };
    # The white ("-light") octocat: the plain one is black and disappears on
    # Noctalia's dark launcher.
    github = {
      name = "GitHub";
      url = "https://github.com/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/homarr-labs/dashboard-icons/59f1e9a4108f4f510f41e9588f078631de1e1405/svg/github-light.svg";
        hash = "sha256-/z0Yv50GoifM/VVpdLL880T4Mz/lKGOlJcvV5D/eoAQ=";
      };
    };

    # Outpost apps (github.com/sroberts/outpost). Each service is its own
    # tailnet node named after its `tailscale_name`, and every node goes
    # through Outpost's login gateway: the first launch in a window bounces
    # to https://outpost.<tailnet>/login?app=<name> and back, which keeps the
    # window's app-id (fixed at open). Logins live in the Default profile, so
    # signing in once in any window covers the browser and the other apps.
    # Adding one: `tailnetHost` = its tailscale_name, `path = "/"`.
    outpost = {
      name = "Outpost";
      tailnetHost = "outpost";
      path = "/";
      icon = "${pkgs.adwaita-icon-theme}/share/icons/Adwaita/scalable/places/network-server.svg";
    };
    yarr = {
      name = "yarr!";
      tailnetHost = "yarr";
      path = "/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/homarr-labs/dashboard-icons/59f1e9a4108f4f510f41e9588f078631de1e1405/svg/yarr.svg";
        hash = "sha256-TCLbkkxG5XdG1VMxfQqwcpne9Ds0ZMXdrhZ//qSQQqw=";
      };
      actions = {
        Starred = "/?view=starred";
        Triage = "/?view=triage";
        Unread = "/?view=unread";
      };
    };
    tasking = {
      name = "Tasking";
      tailnetHost = "tasking";
      path = "/";
      icon = ../assets/webapps/tasking.png; # private repo, so vendored
    };
    sous = {
      name = "Sous";
      tailnetHost = "sous";
      path = "/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/sroberts/sous/632f60f752b1cf7b67df906de76600893b235a70/web/public/icons/icon.svg";
        hash = "sha256-SfYj5Q/WiIZpNOcCJy2UkHyR1INO8E5pSpmAlHLO76A=";
      };
    };
    domestique = {
      name = "Domestique";
      tailnetHost = "domestique";
      path = "/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/sroberts/domestique/1cd637e61c71ba51af508130ee508792cf54df23/web/public/icons/icon-512.png";
        hash = "sha256-oy4MgUcja++wPDU8PLmL2L9hEVzqO6wcFgOpg9+lFXc=";
      };
    };
    dossier = {
      name = "Dossier";
      tailnetHost = "dossier";
      path = "/";
      icon = "${pkgs.adwaita-icon-theme}/share/icons/Adwaita/scalable/mimetypes/x-office-document.svg";
    };
    soft-serve = {
      name = "Soft Serve";
      tailnetHost = "soft-serve";
      path = "/";
      icon = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/sroberts/soft-serve/fbe263edeb448c1e698e0e7e06e1407bca012742/pkg/web/ui_static/icon-512.png";
        hash = "sha256-VVsEB4eK4BKH6LdZBAN7McgnW6APpC39IuaROSGIdWQ=";
      };
    };
  };

  # Launch arguments for one web app at one path, shared by the desktop
  # entries (xdg.desktopEntries below) and the picker (webappMenu).
  webappArgs =
    app: p:
    if app ? tailnetHost then
      [
        "--tailnet"
        app.tailnetHost
        p
      ]
    else
      [ "https://${lib.head (lib.match "https://([^/]+)/.*" app.url)}${p}" ];
  webappStartPath = app: app.path or (lib.head (lib.match "https://[^/]+(/.*)" app.url));

  # The one launcher every web-app entry, the picker and the Claude bind exec:
  #   webapp-launch [--new] <https-url>
  #   webapp-launch [--new] --tailnet <host> <path>
  # If a window of that app is already open it is focused (launch-or-focus,
  # so repeat presses cycle through several) instead of opening a second one;
  # `--new` always opens a window, which the right-click actions use. The
  # app-id is worked out here from the final URL by the rule in the webApps
  # comment, which is what makes this work for tailnet apps too.
  # It pins `--profile-directory=Default` so the app-id suffix is always
  # "-Default" (and the windows share the main profile's logins and the
  # policy-installed extensions). pkgs.chromium is the same derivation
  # profiles/desktop.nix installs system-wide — one nixpkgs in the closure — so
  # this is not a second Chromium. Errors go to notify-send because it runs
  # from a launcher with no terminal to print to.
  webappLaunch = pkgs.writeShellApplication {
    name = "webapp-launch";
    runtimeInputs = with pkgs; [
      chromium
      tailscale
      jq
      libnotify
      config.my.scripts.launchOrFocus
      osConfig.programs.niri.package # `--new` spawns through the active compositor
      osConfig.programs.umbriel.package
    ];
    text = ''
      ${compositorDetectFn}
      ${shQuoteCmdFn}

      fail() {
        echo "webapp-launch: $*" >&2
        notify-send --app-name=webapp-launch "Web app failed to open" "$*" || true
        exit 1
      }

      new=0
      if [ "''${1:-}" = "--new" ]; then
        new=1
        shift
      fi

      if [ "''${1:-}" = "--tailnet" ]; then
        [ "$#" -eq 3 ] || fail "usage: webapp-launch [--new] --tailnet <host> <path>"
        host=$2
        path=$3
        # Override for testing or a non-MagicDNS setup.
        suffix="''${WEBAPP_TAILNET:-}"
        if [ -z "$suffix" ]; then
          suffix=$(tailscale status --json 2>/dev/null | jq -r '.MagicDNSSuffix // empty')
        fi
        [ -n "$suffix" ] || fail "could not read the tailnet name from tailscaled — is Tailscale up? (\`tailscale status\`)"
        url="https://$host.$suffix$path"
      else
        [ "$#" -eq 1 ] || fail "usage: webapp-launch [--new] <url> | [--new] --tailnet <host> <path>"
        url=$1
      fi

      cmd=(chromium --profile-directory=Default --app="$url")
      if [ "$new" -eq 1 ]; then
        case "$(active_compositor)" in
          niri) exec niri msg action spawn -- "''${cmd[@]}" ;;
          umbriel) exec umbriel msg spawn "$(sh_quote_cmd "''${cmd[@]}")" ;;
          *) exec "''${cmd[@]}" ;;
        esac
      fi

      # chrome-<host>_<path>-Default: drop the scheme, query and fragment,
      # '/' → '_', then regex-escape it for launch-or-focus's exact match.
      rest=''${url#https://}
      rest=''${rest%%[?#]*}
      app_id="chrome-''${rest%%/*}_$(printf '%s' "/''${rest#*/}" | tr '/' '_')-Default"
      re=$(printf '%s' "$app_id" | sed 's/[][\\.^$*+?(){}|]/\\&/g')
      exec launch-or-focus "^$re$" "''${cmd[@]}"
    '';
  };

  # Mod+Alt+W: every web app in one themed picker (Noctalia's launcher in
  # dmenu mode, as in systemMenu), so the Outpost apps don't each need a
  # keybind. Picking one goes through webapp-launch, so an open app is
  # focused rather than opened twice. The list is fixed at build time from
  # `webApps`, sorted by name.
  webappMenu =
    let
      entries = lib.sort (a: b: lib.toLower a.name < lib.toLower b.name) (lib.attrValues webApps);
      cases = lib.concatMapStrings (app: ''
        ${lib.escapeShellArg app.name}) exec webapp-launch ${lib.escapeShellArgs (webappArgs app (webappStartPath app))} ;;
      '') entries;
    in
    pkgs.writeShellApplication {
      name = "webapp-menu";
      runtimeInputs = [
        config.programs.noctalia.package
        webappLaunch
      ];
      text = ''
        choice=$(printf '%s\n' ${lib.escapeShellArgs (map (a: a.name) entries)} \
          | noctalia dmenu --prompt "Web apps") || exit 0
        case "$choice" in
          ${cases}
          *) exit 0 ;;
        esac
      '';
    };
in
{
  my.scripts = {
    inherit webappLaunch webappMenu;
  };

  # Web apps — one launcher entry per `webApps` attr in the let block (see
  # the comment there for the app-id convention). Files land at
  # ~/.local/share/applications/webapp-<key>.desktop. Exec args are
  # double-quoted because the desktop-entry spec reserves '?' (yarr's
  # actions) and requires quoting around reserved characters.
  xdg.desktopEntries =
    lib.mapAttrs' (
      key: app:
      let
        host = lib.head (lib.match "https://([^/]+)/.*" app.url);
        startPath = webappStartPath app;
        # Each arg double-quoted (desktop-entry Exec quoting, not shell's);
        # none of them contain a char that would need escaping inside.
        launch =
          extra: p:
          lib.concatMapStringsSep " " (a: ''"${a}"'') (
            [ (lib.getExe webappLaunch) ] ++ extra ++ webappArgs app p
          );
      in
      lib.nameValuePair "webapp-${key}" {
        inherit (app) name;
        genericName = "Web App";
        exec = launch [ ] startPath;
        icon = "${app.icon}";
        terminal = false;
        categories = [ "Network" ];
        # Lets docks/launchers tie the running window back to this entry.
        # Only knowable at eval time for public URLs; tailnet app-ids embed the
        # tailnet suffix, which this public repo never writes down.
        settings = lib.optionalAttrs (!(app ? tailnetHost)) {
          StartupWMClass = "chrome-${host}${lib.replaceStrings [ "/" ] [ "_" ] "_${startPath}"}-Default";
        };
        actions = lib.mapAttrs (actionName: actionPath: {
          name = actionName;
          exec = launch [ "--new" ] actionPath;
        }) (app.actions or { });
      }
    ) webApps
    // {
      # The default URL handler (`config.my.scripts.openLink` in the let block); see xdg.mimeApps.
      # NoDisplay keeps it out of the launcher — it only ever opens links.
      open-link = {
        name = "Open Link";
        exec = "${lib.getExe config.my.scripts.openLink} %U";
        terminal = false;
        noDisplay = true;
        mimeType = [
          "text/html"
          "x-scheme-handler/http"
          "x-scheme-handler/https"
          "x-scheme-handler/about"
          "x-scheme-handler/unknown"
        ];
      };
    };
}
