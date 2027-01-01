# shellcheck shell=bash
# Expects OLLAMA_FAST_MODEL and OLLAMA_AGENT_MODEL via runtimeEnv.
if [ "${1:-}" = "--window" ]; then
  shift
  exec ghostty \
    --class=dev.sjr.quick-ask \
    --title="Quick Ask" \
    -e "$0" "$@"
fi

fast_model="$OLLAMA_FAST_MODEL"
agent_model="$OLLAMA_AGENT_MODEL"
tmp_resp=$(mktemp)
trap 'rm -f "$tmp_resp"' EXIT

ask_ollama() {
  local model="$1"
  local q="$2"
  local payload
  payload=$(jq -n \
    --arg model "$model" \
    --arg system "Answer concisely and directly in Markdown. Prefer concrete commands, code, or facts over filler." \
    --arg user "$q" \
    '{
      model: $model,
      stream: false,
      messages: [
        { role: "system", content: $system },
        { role: "user", content: $user }
      ]
    }')
  gum spin --spinner dot --title "Asking $model..." -- \
    curl -fsS --max-time 60 \
      -H "Content-Type: application/json" \
      -d "$payload" \
      -o "$tmp_resp" \
      http://127.0.0.1:11434/api/chat || return 1
  jq -r '.message.content // empty' "$tmp_resp"
}

ask_claude_oneshot() {
  local q="$1"
  if ! command -v claude >/dev/null 2>&1; then
    echo "claude is not on PATH" >&2
    return 1
  fi
  gum spin --spinner dot --title "Asking Claude..." --show-output -- \
    claude -p "$q"
}

question="$*"
while true; do
  printf '\033[2J\033[H'
  if [ -z "$question" ]; then
    question=$(gum input --width 76 --placeholder "Ask $fast_model (Esc to close)...") || exit 0
    [ -n "$question" ] || exit 0
  fi

  printf '\033[1m› %s\033[0m\n\n' "$question"
  answer=$(ask_ollama "$fast_model" "$question") || answer="_Local Ollama unavailable — press [c] to ask Claude._"
  printf '%s\n' "$answer" | glow -

  while true; do
    printf '\n\033[2m[c] Claude (-p)  [s] Claude session  [a] %s  [y] Copy  [n] New  [q] Quit\033[0m ' "$agent_model"
    IFS= read -r -n 1 key || exit 0
    printf '\n'
    case "$key" in
      c|C)
        printf '\n\033[1m── Claude ──\033[0m\n\n'
        if claude_ans=$(ask_claude_oneshot "$question"); then
          answer="$claude_ans"
          printf '%s\n' "$answer" | glow -
        else
          printf 'Claude hand-off failed.\n' >&2
        fi
        ;;
      s|S)
        if command -v claude >/dev/null 2>&1; then
          exec claude "$question"
        fi
        printf 'claude is not on PATH.\n' >&2
        ;;
      a|A)
        printf '\n\033[1m── %s ──\033[0m\n\n' "$agent_model"
        if agent_ans=$(ask_ollama "$agent_model" "$question"); then
          answer="$agent_ans"
          printf '%s\n' "$answer" | glow -
        else
          printf 'Ollama (%s) failed.\n' "$agent_model" >&2
        fi
        ;;
      y|Y)
        printf '%s' "$answer" | wl-copy
        printf 'Copied to clipboard.\n'
        ;;
      n|N)
        question=""
        break
        ;;
      q|Q|$'\e'|"")
        exit 0
        ;;
    esac
  done
done
