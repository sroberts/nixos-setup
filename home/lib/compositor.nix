# Shared shell snippets for dual-compositor (niri / Umbriel) scripts.
{
  # Detect the active Wayland compositor: prints "umbriel", "niri", or "unknown".
  # Both compositors run side-by-side (picked in noctalia-greeter), so every
  # helper script below dispatches through this instead of hardcoding niri.
  # XDG_CURRENT_DESKTOP wins because both overwrite it on startup (umbriel sets
  # lowercase "umbriel" in src/server/server.cpp; match case-insensitively to
  # cover capitalized DesktopNames too). Socket existence (-S) is the fallback
  # when XDG_CURRENT_DESKTOP is absent, and checking -S avoids tripping on a
  # stale socket env var left over from a previous session without rebooting.
  compositorDetectFn = ''
    active_compositor() {
      case ":''${XDG_CURRENT_DESKTOP:-}:" in
        *:umbriel:* | *:Umbriel:*) echo umbriel; return ;;
        *:niri:* | *:Niri:*) echo niri; return ;;
      esac
      if [ -S "''${UMBRIEL_SOCKET:-}" ]; then
        echo umbriel
      elif [ -S "''${NIRI_SOCKET:-}" ]; then
        echo niri
      else
        echo unknown
      fi
    }
  '';

  # POSIX-safe single-quoting of an argv vector into one shell command line.
  # Unlike `niri msg action spawn -- argv...`, `umbriel msg spawn` joins its
  # remaining words with spaces and hands the string to `/bin/sh -c`, so
  # arguments carrying spaces or metacharacters must be shell-quoted.
  shQuoteCmdFn = ''
    sh_quote_cmd() {
      local out="" arg q
      for arg in "$@"; do
        q="''${arg//\'/\'\\\'\'}"
        out="''${out:+$out }'$q'"
      done
      printf '%s' "$out"
    }
  '';
}
