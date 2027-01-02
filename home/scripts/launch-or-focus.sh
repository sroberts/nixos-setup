# shellcheck shell=bash
if [ "$#" -lt 2 ]; then
  echo "usage: launch-or-focus <app-id-regex> <command> [args…]" >&2
  exit 2
fi
pattern="$1"
shift

target="$(umbriel windows --json | jq -r --arg re "$pattern" '
  [ .[] | select((.app_id // "") | test($re; "i")) ] as $m
  | if ($m | length) == 0 then empty
    else
      ($m | sort_by(.id)) as $s
      | ($s | map(.active) | index(true)) as $i
      | if $i == null then
          ($s | map(select(.focused)) | first // $s[0]).id
        else
          $s[($i + 1) % ($s | length)].id
        end
    end
')"

if [ -n "$target" ]; then
  exec umbriel msg window-focus "$target"
fi
exec umbriel msg spawn "$(sh_quote_cmd "$@")"
