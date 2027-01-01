# shellcheck shell=bash
# NOT .../wishlist — see home/scripts.nix; that exact path is one of
# wishlist's own config candidates and a directory there is fatal.
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/wishlist-ts"
CREDS="$CONF_DIR/oauth"

echo "Create the OAuth client first, if you have not:"
echo "  https://login.tailscale.com/admin/settings/oauth"
echo "  Generate OAuth client -> tick ONLY  Devices > Read  (devices:read)"
echo "wishlist only enumerates nodes, so no other scope is needed."
echo

if [ -e "$CREDS" ]; then
  printf 'A credential already exists at %s. Replace it? [y/N] ' "$CREDS"
  IFS= read -r REPLY_RAW
  case "$REPLY_RAW" in
    y | Y | yes | YES) ;;
    *)
      echo "left unchanged"
      exit 0
      ;;
  esac
fi

install -d -m 0700 "$CONF_DIR"

printf 'Client ID: '
IFS= read -r CLIENT_ID
printf 'Client secret (hidden): '
IFS= read -rs CLIENT_SECRET
echo

if [ -z "$CLIENT_ID" ] || [ -z "$CLIENT_SECRET" ]; then
  echo "error: both values are required; nothing written" >&2
  exit 1
fi

# umask before the redirect so the file is never briefly world-readable.
umask 077
printf 'TAILSCALE_CLIENT_ID=%s\nTAILSCALE_CLIENT_SECRET=%s\n' \
  "$CLIENT_ID" "$CLIENT_SECRET" > "$CREDS"
chmod 600 "$CREDS"

echo "wrote $CREDS (mode $(stat -c '%a' "$CREDS"))"
echo "id starts ${CLIENT_ID:0:6}; secret not echoed"
echo
echo "Now run: wishlist-ts"
