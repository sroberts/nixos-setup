#!/usr/bin/env bash
# Generalized single-line status bar for AI coding CLIs (Claude Code,
# Antigravity CLI / `agy`, and any future agent that pipes a compatible JSON
# state payload on stdin).
#
# Layout:
#   Model | effort | dir@branch (+a -d) | tokens/max (pct%) | [quota/cost] | vX.Y.Z
#
# Palette is read live from Noctalia's Material You starship palette
# (~/.cache/noctalia/starship-palette.toml) with neutral grey fallbacks.
# Set NOCTALIA_STATUSLINE_ICONS=0 to disable Nerd Font glyphs (e.g. over SSH).
#
# Claude rate-limit / OAuth cache logic is adapted from
# github.com/daniel3303/ClaudeCodeStatusLine (v1.4.4).

set -f # disable globbing

agent="auto"
while [ "$#" -gt 0 ]; do
    case "$1" in
        --agent)
            agent="${2:-auto}"
            shift 2 || break
            ;;
        --agent=*)
            agent="${1#--agent=}"
            shift
            ;;
        *)
            shift
            ;;
    esac
done

input=$(cat)

if [ -z "$input" ]; then
    case "$agent" in
        antigravity) printf "Antigravity" ;;
        claude) printf "Claude" ;;
        *) printf "Agent" ;;
    esac
    exit 0
fi

# ===== Live Noctalia palette =====
noctalia_palette="${XDG_CACHE_HOME:-$HOME/.cache}/noctalia/starship-palette.toml"

hex_to_ansi() {
    local hex="${1#\#}" fallback="$2"
    if [ ${#hex} -ne 6 ]; then
        printf '\033[38;2;%sm' "$fallback"
        return
    fi
    printf '\033[38;2;%d;%d;%dm' "0x${hex:0:2}" "0x${hex:2:2}" "0x${hex:4:2}" 2>/dev/null \
        || printf '\033[38;2;%sm' "$fallback"
}

palette_slot() {
    [ -r "$noctalia_palette" ] || return 1
    sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\"\(#[0-9a-fA-F]\{6\}\)\".*/\1/p" \
        "$noctalia_palette" | head -1
}

slot_or() {
    local hex
    hex=$(palette_slot "$1" 2>/dev/null || true)
    if [ -n "$hex" ]; then
        hex_to_ansi "$hex" "$2"
    else
        printf '\033[38;2;%sm' "$2"
    fi
}

# Slots are chosen for visual distinctness under Noctalia's Material You
# palette, which collapses several Catppuccin names onto shared hues:
#   ok       subtext0  muted grey
#   warning  teal      light blue
#   elevated sapphire  purple
#   critical red       salmon
blue=$(slot_or sapphire '204;204;204')   # model name, token ratio
orange=$(slot_or sapphire '204;204;204') # usage elevated (70-89%), CLI version
green=$(slot_or subtext0 '93;93;93')     # usage ok (<50%), git branch/adds
cyan=$(slot_or mauve '170;170;170')      # directory name
red=$(slot_or red '221;221;221')         # usage critical (>=90%), git removals, max effort
yellow=$(slot_or teal '170;170;170')     # usage warning (50-69%)
purple=$(slot_or mauve '204;204;204')    # xhigh effort
white=$(slot_or text '221;221;221')      # segment labels (5h, 7d, extra, cost)
faint_c=$(slot_or overlay0 '93;93;93')   # low effort
dim_c=$(slot_or overlay1 '130;130;130')  # medium effort
fg_c=$(slot_or subtext1 '170;170;170')   # high / unknown effort
dim='\033[2m'
reset='\033[0m'
sep=" ${dim}|${reset} "

# Nerd Font glyphs (Font Awesome / Devicons codepoints)
if [ "${NOCTALIA_STATUSLINE_ICONS:-1}" = "0" ]; then
    i_model=""; i_dir=""; i_git=""; i_tok=""; i_clock=""; i_ver=""
    i_eff="effort: "
else
    i_model=$'\uf2db ' # microchip — model name
    i_dir=$'\uf07b '   # folder    — working directory
    i_git=$'\ue725 '   # branch    — git branch
    i_tok=$'\uf1c0 '   # database  — context window usage
    i_eff=$'\uf0e7 '   # bolt      — reasoning effort
    i_clock=$'\uf017 ' # clock     — 5h / 7d usage windows
    i_ver=$'\uf02b '   # tag       — CLI version
fi

# ===== Formatting helpers =====
format_tokens() {
    local num=$1
    if [ "$num" -ge 1000000 ]; then
        awk -v n="$num" 'BEGIN {v=sprintf("%.1f", n/1000000)+0; if (v==int(v)) printf "%dm", v; else printf "%.1fm", v}'
    elif [ "$num" -ge 1000 ]; then
        awk -v n="$num" 'BEGIN {printf "%.0fk", n/1000}'
    else
        printf "%d" "$num"
    fi
}

usage_color() {
    local pct=$1
    if [ "$pct" -ge 90 ]; then printf '%s' "$red"
    elif [ "$pct" -ge 70 ]; then printf '%s' "$orange"
    elif [ "$pct" -ge 50 ]; then printf '%s' "$yellow"
    else printf '%s' "$green"
    fi
}

iso_to_epoch() {
    local iso_str="$1"
    local epoch
    epoch=$(date -d "${iso_str}" +%s 2>/dev/null || true)
    if [ -n "$epoch" ]; then
        printf '%s' "$epoch"
        return 0
    fi

    local stripped="${iso_str%%.*}"
    stripped="${stripped%%Z}"
    stripped="${stripped%%+*}"
    stripped="${stripped%%-[0-9][0-9]:[0-9][0-9]}"

    if [[ "$iso_str" == *"Z"* ]] || [[ "$iso_str" == *"+00:00"* ]] || [[ "$iso_str" == *"-00:00"* ]]; then
        epoch=$(env TZ=UTC date -j -f "%Y-%m-%dT%H:%M:%S" "$stripped" +%s 2>/dev/null || true)
    else
        epoch=$(date -j -f "%Y-%m-%dT%H:%M:%S" "$stripped" +%s 2>/dev/null || true)
    fi

    if [ -n "$epoch" ]; then
        printf '%s' "$epoch"
        return 0
    fi
    return 1
}

format_reset_time() {
    local iso_str="$1" style="$2"
    { [ -z "$iso_str" ] || [ "$iso_str" = "null" ]; } && return 0

    local epoch
    epoch=$(iso_to_epoch "$iso_str" || true)
    [ -z "$epoch" ] && return 0

    local formatted=""
    case "$style" in
        time)
            formatted=$(date -d "@$epoch" +"%H:%M" 2>/dev/null \
                || date -j -r "$epoch" +"%H:%M" 2>/dev/null || true)
            ;;
        datetime)
            formatted=$(date -d "@$epoch" +"%a %b %-d, %H:%M" 2>/dev/null \
                || date -j -r "$epoch" +"%a %b %-d, %H:%M" 2>/dev/null || true)
            ;;
        *)
            formatted=$(date -d "@$epoch" +"%b %-d" 2>/dev/null \
                || date -j -r "$epoch" +"%b %-d" 2>/dev/null || true)
            ;;
    esac
    [ -n "$formatted" ] && printf '%s' "$formatted"
}

format_epoch_time() {
    local epoch="$1" fmt="$2"
    { [ -z "$epoch" ] || [ "$epoch" = "null" ] || [ "$epoch" = "0" ]; } && return 0
    date -d "@$epoch" +"$fmt" 2>/dev/null \
        || date -j -r "$epoch" +"$fmt" 2>/dev/null || true
}

# ===== Parse common JSON fields in one jq pass =====
jq_str() {
    printf '%s' "$input" | jq -r "$1" 2>/dev/null || true
}

model_id=$(jq_str '.model.id // empty')
model_display=$(jq_str '.model.display_name // empty')
has_agy_keys=$(jq_str '(.plan_tier != null) or (.agent_state != null) or (.model.effort != null)')
has_claude_keys=$(jq_str '(.rate_limits != null) or (.transcript_path != null)')

if [ "$agent" = "auto" ]; then
    if [ "$has_agy_keys" = "true" ] \
        || printf '%s %s' "$model_id" "$model_display" | grep -Eqi 'gemini|antigravity'; then
        agent="antigravity"
    elif [ "$has_claude_keys" = "true" ] \
        || printf '%s %s' "$model_id" "$model_display" | grep -Eqi 'claude|opus|sonnet|haiku'; then
        agent="claude"
    else
        agent="generic"
    fi
fi

# ===== Model name + embedded effort extraction =====
model_name="$model_display"
if [ -z "$model_name" ]; then
    model_name="$model_id"
fi
if [ -z "$model_name" ]; then
    case "$agent" in
        antigravity) model_name="Antigravity" ;;
        claude) model_name="Claude" ;;
        *) model_name="Agent" ;;
    esac
fi

# "(1M context)" -> "1M" (Claude Code)
model_name=$(printf '%s' "$model_name" | sed 's/ *(\([0-9.]*[kKmM]*\) context)/ \1/')

# Antigravity often embeds effort in display_name, e.g. "Gemini 4 Neon (High)".
# Pull it out as a fallback effort value and strip the duplicate suffix so the
# model name and the dedicated effort segment don't repeat each other.
embedded_effort=""
if [[ "$model_name" =~ ^(.*)[[:space:]]+\(([Ll]ow|[Mm]edium|[Hh]igh|[Xx][Hh]igh|[Mm]ax)\)$ ]]; then
    model_name="${BASH_REMATCH[1]}"
    embedded_effort="${BASH_REMATCH[2]}"
fi

# ===== Effort level =====
claude_config_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
effort_level=$(jq_str '.effort.level // .model.effort // (if (.effort | type) == "string" then .effort else empty end) // empty')
if [ -z "$effort_level" ] && [ -n "$embedded_effort" ]; then
    effort_level="$embedded_effort"
fi
if [ -z "$effort_level" ] && [ "$agent" = "claude" ]; then
    if [ -n "${CLAUDE_CODE_EFFORT_LEVEL:-}" ]; then
        effort_level="$CLAUDE_CODE_EFFORT_LEVEL"
    elif [ -f "$claude_config_dir/settings.json" ]; then
        effort_level=$(jq -r '.effortLevel // empty' "$claude_config_dir/settings.json" 2>/dev/null || true)
    fi
    [ -z "$effort_level" ] && effort_level="medium"
fi
effort_level=$(printf '%s' "$effort_level" | tr '[:upper:]' '[:lower:]')

# ===== Context window =====
size=$(jq_str '.context_window.context_window_size // 0')
size=${size%%.*}
case "$size" in
    ''|*[!0-9]*) size=0 ;;
esac
if [ "$size" -eq 0 ] && [ "$agent" = "claude" ]; then
    size=200000
fi

input_tokens=$(jq_str '.context_window.current_usage.input_tokens // 0')
cache_create=$(jq_str '.context_window.current_usage.cache_creation_input_tokens // 0')
cache_read=$(jq_str '.context_window.current_usage.cache_read_input_tokens // 0')
input_tokens=${input_tokens%%.*}; cache_create=${cache_create%%.*}; cache_read=${cache_read%%.*}
case "$input_tokens" in ''|*[!0-9]*) input_tokens=0 ;; esac
case "$cache_create" in ''|*[!0-9]*) cache_create=0 ;; esac
case "$cache_read" in ''|*[!0-9]*) cache_read=0 ;; esac
usage_sum=$(( input_tokens + cache_create + cache_read ))

used_pct_raw=$(jq_str '.context_window.used_percentage // empty')
current=0
pct_used=0
if [ "$size" -gt 0 ]; then
    if [ -n "$used_pct_raw" ]; then
        pct_used=$(awk -v p="$used_pct_raw" 'BEGIN {printf "%.0f", p + 0}')
        if [ "$agent" = "claude" ] && [ "$usage_sum" -gt 0 ]; then
            current=$usage_sum
        else
            current=$(awk -v p="$used_pct_raw" -v s="$size" 'BEGIN {printf "%.0f", (p + 0) * s / 100}')
            if [ "$current" -eq 0 ] && [ "$usage_sum" -gt 0 ]; then
                current=$usage_sum
            fi
        fi
    else
        current=$usage_sum
        pct_used=$(( current * 100 / size ))
    fi
fi

# ===== CLI version (stdin JSON first, else 1h cached `<cli> --version`) =====
cli_version=$(jq_str '.version // empty')
if [ -z "$cli_version" ] && { [ "$agent" = "claude" ] || [ "$agent" = "antigravity" ]; }; then
    ver_cache_dir="/tmp/agent-statusline"
    ver_cache="$ver_cache_dir/${agent}-cli-version"
    ver_max_age=3600

    if [ -f "$ver_cache" ]; then
        cv_mtime=$(stat -c %Y "$ver_cache" 2>/dev/null || stat -f %m "$ver_cache" 2>/dev/null || echo 0)
        cv_now=$(date +%s)
        if [ $(( cv_now - cv_mtime )) -lt "$ver_max_age" ]; then
            cli_version=$(cat "$ver_cache" 2>/dev/null || true)
        fi
    fi

    if [ -z "$cli_version" ]; then
        case "$agent" in
            claude) cli_version=$(claude --version 2>/dev/null | awk '{print $1}' || true) ;;
            antigravity) cli_version=$(agy --version 2>/dev/null | awk '{print $1}' || true) ;;
        esac
        if [ -n "$cli_version" ]; then
            mkdir -p "$ver_cache_dir" 2>/dev/null || true
            printf '%s' "$cli_version" > "$ver_cache" 2>/dev/null || true
        fi
    fi
fi
cli_version="${cli_version#v}"

# ===== Assemble common segments =====
out="${blue}${i_model}${model_name}${reset}"

if [ -n "$effort_level" ]; then
    out+="${sep}${dim}${i_eff}${reset}"
    case "$effort_level" in
        low)    out+="${faint_c}${effort_level}${reset}" ;;
        medium) out+="${dim_c}med${reset}" ;;
        high)   out+="${fg_c}${effort_level}${reset}" ;;
        xhigh)  out+="${purple}${effort_level}${reset}" ;;
        max)    out+="${red}${effort_level}${reset}" ;;
        *)      out+="${fg_c}${effort_level}${reset}" ;;
    esac
fi

cwd=$(jq_str '.workspace.current_dir // .cwd // empty')
if [ -n "$cwd" ]; then
    display_dir="${cwd##*/}"
    [ -z "$display_dir" ] && display_dir="$cwd"
    git_branch=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null || true)
    out+="${sep}${cyan}${i_dir}${display_dir}${reset}"
    if [ -n "$git_branch" ]; then
        out+="${dim}@${reset}${green}${i_git}${git_branch}${reset}"
        git_stat=$(git -C "$cwd" diff --numstat 2>/dev/null \
            | awk '{a+=$1; d+=$2} END {if (a+d>0) printf "+%d -%d", a, d}' || true)
        if [ -n "$git_stat" ]; then
            out+=" ${dim}(${reset}${green}${git_stat%% *}${reset} ${red}${git_stat##* }${reset}${dim})${reset}"
        fi
    fi
fi

if [ "$size" -gt 0 ]; then
    used_tokens=$(format_tokens "$current")
    total_tokens=$(format_tokens "$size")
    token_color=$(usage_color "$pct_used")
    out+="${sep}${blue}${i_tok}${used_tokens}/${total_tokens}${reset} ${dim}(${reset}${token_color}${pct_used}%${reset}${dim})${reset}"
fi

# ===== Agent-specific usage / quota segments =====
render_claude_usage() {
    get_oauth_token() {
        local token=""
        if [ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then
            printf '%s' "$CLAUDE_CODE_OAUTH_TOKEN"
            return 0
        fi
        if command -v security >/dev/null 2>&1; then
            local keychain_svc="Claude Code-credentials"
            if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then
                local dir_hash
                dir_hash=$(printf '%s' "$CLAUDE_CONFIG_DIR" | shasum -a 256 | cut -c1-8)
                keychain_svc="Claude Code-credentials-${dir_hash}"
            fi
            local blob
            blob=$(security find-generic-password -s "$keychain_svc" -w 2>/dev/null || true)
            if [ -n "$blob" ]; then
                token=$(printf '%s' "$blob" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null || true)
                if [ -n "$token" ] && [ "$token" != "null" ]; then
                    printf '%s' "$token"
                    return 0
                fi
            fi
        fi
        local creds_file="${claude_config_dir}/.credentials.json"
        if [ -f "$creds_file" ]; then
            token=$(jq -r '.claudeAiOauth.accessToken // empty' "$creds_file" 2>/dev/null || true)
            if [ -n "$token" ] && [ "$token" != "null" ]; then
                printf '%s' "$token"
                return 0
            fi
        fi
        if command -v secret-tool >/dev/null 2>&1; then
            local blob
            blob=$(timeout 2 secret-tool lookup service "Claude Code-credentials" 2>/dev/null || true)
            if [ -n "$blob" ]; then
                token=$(printf '%s' "$blob" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null || true)
                if [ -n "$token" ] && [ "$token" != "null" ]; then
                    printf '%s' "$token"
                    return 0
                fi
            fi
        fi
    }

    render_extra_usage() {
        local data="$1"
        [ -z "$data" ] && return 0
        local enabled
        enabled=$(printf '%s' "$data" | jq -r '.extra_usage.is_enabled // false' 2>/dev/null || true)
        [ "$enabled" != "true" ] && return 0

        local pct used limit
        pct=$(printf '%s' "$data" | jq -r '.extra_usage.utilization // 0' 2>/dev/null | awk '{printf "%.0f", $1}')
        used=$(printf '%s' "$data" | jq -r '.extra_usage.used_credits // 0' 2>/dev/null | LC_NUMERIC=C awk '{printf "%.2f", $1/100}')
        limit=$(printf '%s' "$data" | jq -r '.extra_usage.monthly_limit // 0' 2>/dev/null | LC_NUMERIC=C awk '{printf "%.2f", $1/100}')

        if [ -n "$used" ] && [ -n "$limit" ] && [[ "$used" != *'$'* ]] && [[ "$limit" != *'$'* ]]; then
            local color
            color=$(usage_color "${pct:-0}")
            out+="${sep}${white}extra${reset} ${color}\$${used}/\$${limit}${reset}"
        else
            out+="${sep}${white}extra${reset} ${green}enabled${reset}"
        fi
    }

    local builtin_five_hour_pct builtin_five_hour_reset builtin_seven_day_pct builtin_seven_day_reset
    builtin_five_hour_pct=$(jq_str '.rate_limits.five_hour.used_percentage // empty')
    builtin_five_hour_reset=$(jq_str '.rate_limits.five_hour.resets_at // empty')
    builtin_seven_day_pct=$(jq_str '.rate_limits.seven_day.used_percentage // empty')
    builtin_seven_day_reset=$(jq_str '.rate_limits.seven_day.resets_at // empty')

    local use_builtin=false
    if [ -n "$builtin_five_hour_pct" ] || [ -n "$builtin_seven_day_pct" ]; then
        use_builtin=true
    fi

    local dir_hash cache_file cache_max_age=60
    dir_hash=$(printf '%s' "$claude_config_dir" | sha256sum 2>/dev/null \
        || printf '%s' "$claude_config_dir" | shasum -a 256 2>/dev/null || echo "default")
    dir_hash=$(printf '%s' "$dir_hash" | cut -c1-8)
    mkdir -p /tmp/claude 2>/dev/null || true
    cache_file="/tmp/claude/statusline-usage-cache-${dir_hash}.json"

    local needs_refresh=true usage_data=""
    if [ -f "$cache_file" ] && [ -s "$cache_file" ]; then
        local cache_mtime now
        cache_mtime=$(stat -c %Y "$cache_file" 2>/dev/null || stat -f %m "$cache_file" 2>/dev/null || echo 0)
        now=$(date +%s)
        if [ $(( now - cache_mtime )) -lt "$cache_max_age" ]; then
            needs_refresh=false
        fi
        usage_data=$(cat "$cache_file" 2>/dev/null || true)
    fi

    local effective_builtin=false
    if $use_builtin; then
        if { [ -n "$builtin_five_hour_pct" ] && [ "$(printf '%.0f' "$builtin_five_hour_pct" 2>/dev/null || echo 0)" != "0" ]; } \
            || { [ -n "$builtin_seven_day_pct" ] && [ "$(printf '%.0f' "$builtin_seven_day_pct" 2>/dev/null || echo 0)" != "0" ]; }; then
            effective_builtin=true
        fi
        if ! $effective_builtin; then
            if { [ -n "$builtin_five_hour_reset" ] && [ "$builtin_five_hour_reset" != "null" ] && [ "$builtin_five_hour_reset" != "0" ]; } \
                || { [ -n "$builtin_seven_day_reset" ] && [ "$builtin_seven_day_reset" != "null" ] && [ "$builtin_seven_day_reset" != "0" ]; }; then
                effective_builtin=true
            fi
        fi
    fi

    if $needs_refresh; then
        touch "$cache_file" 2>/dev/null || true
        local token response
        token=$(get_oauth_token || true)
        if [ -n "$token" ] && [ "$token" != "null" ]; then
            response=$(curl -s --max-time 10 \
                -H "Accept: application/json" \
                -H "Content-Type: application/json" \
                -H "Authorization: Bearer $token" \
                -H "anthropic-beta: oauth-2025-04-20" \
                -H "User-Agent: claude-code/2.1.34" \
                "https://api.anthropic.com/api/oauth/usage" 2>/dev/null || true)
            if [ -n "$response" ] && printf '%s' "$response" | jq -e '.five_hour' >/dev/null 2>&1; then
                usage_data="$response"
                printf '%s' "$response" > "$cache_file" 2>/dev/null || true
            fi
        fi
        [ -f "$cache_file" ] && [ ! -s "$cache_file" ] && rm -f "$cache_file" 2>/dev/null || true
    fi

    if $effective_builtin; then
        if [ -n "$builtin_five_hour_pct" ]; then
            local fh_pct fh_color fh_reset
            fh_pct=$(printf "%.0f" "$builtin_five_hour_pct")
            fh_color=$(usage_color "$fh_pct")
            out+="${sep}${white}${i_clock}5h${reset} ${fh_color}${fh_pct}%${reset}"
            fh_reset=$(format_epoch_time "$builtin_five_hour_reset" "%H:%M")
            [ -n "$fh_reset" ] && out+=" ${dim}@${fh_reset}${reset}"
        fi
        if [ -n "$builtin_seven_day_pct" ]; then
            local sd_pct sd_color sd_reset
            sd_pct=$(printf "%.0f" "$builtin_seven_day_pct")
            sd_color=$(usage_color "$sd_pct")
            out+="${sep}${white}${i_clock}7d${reset} ${sd_color}${sd_pct}%${reset}"
            sd_reset=$(format_epoch_time "$builtin_seven_day_reset" "%a %b %-d, %H:%M")
            [ -n "$sd_reset" ] && out+=" ${dim}@${sd_reset}${reset}"
        fi

        render_extra_usage "$usage_data"

        local fh_reset_json="null" sd_reset_json="null" extra_json="null" iso=""
        if [ -n "$builtin_five_hour_reset" ] && [ "$builtin_five_hour_reset" != "null" ] && [ "$builtin_five_hour_reset" != "0" ]; then
            iso=$(date -u -d "@$builtin_five_hour_reset" +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null \
                || date -u -r "$builtin_five_hour_reset" +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || true)
            [ -n "$iso" ] && fh_reset_json="\"$iso\""
        fi
        if [ -n "$builtin_seven_day_reset" ] && [ "$builtin_seven_day_reset" != "null" ] && [ "$builtin_seven_day_reset" != "0" ]; then
            iso=$(date -u -d "@$builtin_seven_day_reset" +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null \
                || date -u -r "$builtin_seven_day_reset" +"%Y-%m-%dT%H:%M:%SZ" 2>/dev/null || true)
            [ -n "$iso" ] && sd_reset_json="\"$iso\""
        fi
        if [ -n "$usage_data" ]; then
            extra_json=$(printf '%s' "$usage_data" | jq -c '.extra_usage // null' 2>/dev/null || echo "null")
        fi
        printf '{"five_hour":{"utilization":%s,"resets_at":%s},"seven_day":{"utilization":%s,"resets_at":%s},"extra_usage":%s}' \
            "${builtin_five_hour_pct:-0}" "$fh_reset_json" \
            "${builtin_seven_day_pct:-0}" "$sd_reset_json" \
            "${extra_json:-null}" > "$cache_file" 2>/dev/null || true
    elif [ -n "$usage_data" ] && printf '%s' "$usage_data" | jq -e '.five_hour' >/dev/null 2>&1; then
        local fh_pct fh_reset_iso fh_reset fh_color sd_pct sd_reset_iso sd_reset sd_color
        fh_pct=$(printf '%s' "$usage_data" | jq -r '.five_hour.utilization // 0' | awk '{printf "%.0f", $1}')
        fh_reset_iso=$(printf '%s' "$usage_data" | jq -r '.five_hour.resets_at // empty')
        fh_reset=$(format_reset_time "$fh_reset_iso" "time")
        fh_color=$(usage_color "$fh_pct")
        out+="${sep}${white}${i_clock}5h${reset} ${fh_color}${fh_pct}%${reset}"
        [ -n "$fh_reset" ] && out+=" ${dim}@${fh_reset}${reset}"

        sd_pct=$(printf '%s' "$usage_data" | jq -r '.seven_day.utilization // 0' | awk '{printf "%.0f", $1}')
        sd_reset_iso=$(printf '%s' "$usage_data" | jq -r '.seven_day.resets_at // empty')
        sd_reset=$(format_reset_time "$sd_reset_iso" "datetime")
        sd_color=$(usage_color "$sd_pct")
        out+="${sep}${white}${i_clock}7d${reset} ${sd_color}${sd_pct}%${reset}"
        [ -n "$sd_reset" ] && out+=" ${dim}@${sd_reset}${reset}"

        render_extra_usage "$usage_data"
    else
        out+="${sep}${white}${i_clock}5h${reset} ${dim}-${reset}"
        out+="${sep}${white}${i_clock}7d${reset} ${dim}-${reset}"
    fi
}

render_antigravity_usage() {
    local cost_est
    cost_est=$(jq_str '.cost.estimated // empty')
    if [ -n "$cost_est" ] && awk -v c="$cost_est" 'BEGIN {exit !(c + 0 > 0)}'; then
        local cost_fmt
        cost_fmt=$(LC_NUMERIC=C awk -v c="$cost_est" 'BEGIN {printf "%.2f", c + 0}')
        out+="${sep}${white}\$${cost_fmt}${reset}"
    fi
}

case "$agent" in
    claude) render_claude_usage ;;
    antigravity) render_antigravity_usage ;;
esac

if [ -n "$cli_version" ]; then
    out+="${sep}${orange}${i_ver}v${cli_version}${reset}"
fi

printf '%b' "$out"
exit 0
