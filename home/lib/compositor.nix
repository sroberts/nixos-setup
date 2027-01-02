# Shared shell helpers for Umbriel compositor scripts.
{
  # POSIX-safe single-quoting of an argv vector into one shell command line.
  # `umbriel msg spawn` joins its remaining words with spaces and hands the
  # string to `/bin/sh -c`, so arguments carrying spaces or metacharacters must
  # be shell-quoted.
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
