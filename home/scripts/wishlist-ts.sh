# shellcheck shell=bash
# NOT .../wishlist — see home/scripts.nix; that exact path is one of
# wishlist's own config candidates and a directory there is fatal.
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/wishlist-ts"
CREDS="$CONF_DIR/oauth"

if [ ! -r "$CREDS" ]; then
  echo "wishlist-ts: no Tailscale credential at $CREDS" >&2
  echo "" >&2
  echo "Create a Tailscale OAuth client (scope: devices:read) at" >&2
  echo "  https://login.tailscale.com/admin/settings/oauth" >&2
  echo "then write it, root-free and 0600:" >&2
  echo "  install -d -m 0700 $CONF_DIR" >&2
  echo "  umask 077; editor $CREDS" >&2
  echo "with two lines:" >&2
  echo "  TAILSCALE_CLIENT_ID=<id>" >&2
  echo "  TAILSCALE_CLIENT_SECRET=<secret>" >&2
  exit 1
fi

# A credential readable by group/world is worse than no credential.
PERM=$(stat -c '%a' "$CREDS")
case "$PERM" in
  600 | 400) ;;
  *)
    echo "wishlist-ts: $CREDS is mode $PERM, want 600" >&2
    echo "  chmod 600 $CREDS" >&2
    exit 1
    ;;
esac

set -a
# shellcheck disable=SC1090
. "$CREDS"
set +a

if [ -z "${TAILSCALE_CLIENT_ID:-}" ] && [ -z "${TAILSCALE_KEY:-}" ]; then
  echo "wishlist-ts: $CREDS sets neither TAILSCALE_CLIENT_ID nor TAILSCALE_KEY" >&2
  exit 1
fi

NET="${WISHLIST_TAILNET:-}"
if [ -z "$NET" ]; then
  NET=$(tailscale status --json 2>/dev/null | jq -r '.MagicDNSSuffix // empty')
fi
if [ -z "$NET" ]; then
  echo "wishlist-ts: could not determine the tailnet name." >&2
  echo "Is tailscaled running? \`tailscale status\` to check," >&2
  echo "or set WISHLIST_TAILNET=<tailnet> explicitly." >&2
  exit 1
fi

exec wishlist --tailscale.net="$NET" "$@"
