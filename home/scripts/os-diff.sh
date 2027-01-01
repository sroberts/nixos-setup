# shellcheck shell=bash
profiles=/nix/var/nix/profiles
resolve() {
  case "$1" in
    *[!0-9]*) readlink -f "$1" ;;
    *)
      [ -e "$profiles/system-$1-link" ] || {
        echo "os-diff: no system generation $1" >&2
        exit 1
      }
      readlink -f "$profiles/system-$1-link"
      ;;
  esac
}

cur="$(readlink -f /run/current-system)"
case $# in
  0)
    mapfile -t gens < <(
      for l in "$profiles"/system-*-link; do
        g="${l##*/system-}"
        echo "${g%-link}"
      done | sort -n
    )
    [ "${#gens[@]}" -gt 0 ] || {
      echo "os-diff: no system generations found" >&2
      exit 1
    }
    found=""
    for ((i = ${#gens[@]} - 1; i >= 0; i--)); do
      if [ "$(resolve "${gens[i]}")" = "$cur" ]; then
        found=$i
        break
      fi
    done
    if [ -z "$found" ]; then
      from="${gens[-1]}"
      echo "Running system is not a generation (nixos-rebuild test?): generation $from -> running"
    elif [ "$found" -gt 0 ]; then
      from="${gens[found - 1]}"
      echo "Generation $from -> ${gens[found]} (running)"
    else
      echo "os-diff: the running system is the oldest generation; nothing to diff against" >&2
      exit 1
    fi
    a="$(resolve "$from")"
    b="$cur"
    ;;
  1)
    a="$(resolve "$1")"
    b="$cur"
    ;;
  2)
    a="$(resolve "$1")"
    b="$(resolve "$2")"
    ;;
  *)
    echo "usage: os-diff [FROM [TO]]  (generation numbers or store paths)" >&2
    exit 1
    ;;
esac
exec nvd diff "$a" "$b"
