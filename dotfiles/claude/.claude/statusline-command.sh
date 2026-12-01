#!/bin/bash
# Claude Code statusLine
# Reads the session JSON payload from stdin and renders a single-line,
# color-coded status: model | cwd | git branch+status | cost | tokens used |
# context remaining | session duration.
# Uses Nerd Font glyphs, so a Nerd Font must be active in the terminal.

input=$(cat)

# Keep the tmux window name in sync with /rename (session_name is only in this payload).
printf '%s' "$input" | bash ~/.claude/claude-tmux-title.sh refresh >/dev/null 2>&1 &

RESET='\033[0m'
MODEL_COLOR='\033[2;96m'
DIR_COLOR='\033[2;36m'
GIT_COLOR='\033[2;35m'
CLEAN_COLOR='\033[2;32m'
DIRTY_COLOR='\033[2;33m'
COST_COLOR='\033[2;90m'
LIMIT_OK_COLOR='\033[2;32m'
LIMIT_WARN_COLOR='\033[2;33m'
LIMIT_CRIT_COLOR='\033[2;31m'
TOKEN_COLOR='\033[2;34m'
TIME_COLOR='\033[2;37m'
SEP='\033[2;90m |\033[0m '

# Nerd Font glyphs -- used only where they disambiguate faster than text
# would: git branch (universal convention), the dirty marker, and the 5h/7d
# rate-limit pair (two bare percentages side by side are otherwise ambiguous).
ICON_GIT=$''     # nf-dev-git_branch
ICON_DIRTY=$''   # nf-fa-warning (uncommitted changes)
ICON_5H=$''      # nf-fa-clock_o (5h rate limit window)
ICON_7D=$''      # nf-fa-calendar (7d rate limit window)

get() { echo "$input" | jq -r "$1 // empty" 2>/dev/null; }

model=$(get '.model.display_name')

cwd=$(get '.workspace.current_dir // .cwd')
[ -z "$cwd" ] && cwd="$PWD"
display_dir="${cwd/#$HOME/~}"

# Truncate the start of a too-long path, keeping the tail (most relevant part).
DIR_MAX_LEN=40
if [ "${#display_dir}" -gt "$DIR_MAX_LEN" ]; then
  keep=$((DIR_MAX_LEN - 1))
  display_dir="…${display_dir: -$keep}"
fi

cost=$(get '.cost.total_cost_usd')
duration_ms=$(get '.cost.total_duration_ms')
used_pct=$(get '.context_window.used_percentage')
remaining_pct=$(get '.context_window.remaining_percentage')
used_tokens=$(get '.context_window.total_input_tokens')
ctx_size=$(get '.context_window.context_window_size')

five_hour_pct=$(get '.rate_limits.five_hour.used_percentage')
seven_day_pct=$(get '.rate_limits.seven_day.used_percentage')
five_hour_resets_at=$(get '.rate_limits.five_hour.resets_at')
seven_day_resets_at=$(get '.rate_limits.seven_day.resets_at')

# --- git branch + dirty/ahead-behind status (degrades gracefully outside a repo) ---
git_str=""
if git -C "$cwd" --no-optional-locks rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  branch=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null)
  [ -z "$branch" ] && branch=$(git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
  if [ -n "$branch" ]; then
    if [ -n "$(git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null)" ]; then
      dirty_color="$DIRTY_COLOR"
      dirty_mark="*"
    else
      dirty_color="$CLEAN_COLOR"
      dirty_mark=""
    fi
    ahead=$(git -C "$cwd" --no-optional-locks rev-list --count '@{u}..HEAD' 2>/dev/null)
    behind=$(git -C "$cwd" --no-optional-locks rev-list --count 'HEAD..@{u}' 2>/dev/null)
    ab=""
    [ -n "$ahead" ] && [ "$ahead" -gt 0 ] 2>/dev/null && ab="${ab}\xe2\x86\x91${ahead}"
    [ -n "$behind" ] && [ "$behind" -gt 0 ] 2>/dev/null && ab="${ab}\xe2\x86\x93${behind}"
    [ -n "$dirty_mark" ] && dirty_mark=" ${ICON_DIRTY}"
    git_str=$(printf "${GIT_COLOR}${ICON_GIT} %s${dirty_color}%s%s${RESET}" "$branch" "$dirty_mark" "$ab")
  fi
fi

# --- subscription usage limits (5h session window / 7-day window) ---
limit_color() {
  # $1 = percentage (float string)
  awk -v p="$1" -v ok="$LIMIT_OK_COLOR" -v warn="$LIMIT_WARN_COLOR" -v crit="$LIMIT_CRIT_COLOR" \
    'BEGIN{ if (p+0 >= 90) print crit; else if (p+0 >= 70) print warn; else print ok }'
}

# Format seconds-until-epoch as an "HHhMMm" countdown; empty if past/invalid.
time_left() {
  # $1 = resets_at (unix epoch seconds)
  local resets_at="$1" now diff h m
  [ -z "$resets_at" ] && return
  now=$(date +%s)
  diff=$((resets_at - now))
  [ "$diff" -le 0 ] 2>/dev/null && return
  h=$((diff / 3600))
  m=$(((diff % 3600) / 60))
  printf "%dh%02dm" "$h" "$m"
}

limits_str=""
if [ -n "$five_hour_pct" ] || [ -n "$seven_day_pct" ]; then
  if [ -n "$five_hour_pct" ]; then
    c=$(limit_color "$five_hour_pct")
    left=$(time_left "$five_hour_resets_at")
    if [ -n "$left" ]; then
      limits_str="${limits_str}$(printf "${c}${ICON_5H} %.0f%% (%s)${RESET}" "$five_hour_pct" "$left")"
    else
      limits_str="${limits_str}$(printf "${c}${ICON_5H} %.0f%%${RESET}" "$five_hour_pct")"
    fi
  fi
  if [ -n "$seven_day_pct" ]; then
    c=$(limit_color "$seven_day_pct")
    [ -n "$limits_str" ] && limits_str="${limits_str} "
    left=$(time_left "$seven_day_resets_at")
    if [ -n "$left" ]; then
      limits_str="${limits_str}$(printf "${c}${ICON_7D} %.0f%% (%s)${RESET}" "$seven_day_pct" "$left")"
    else
      limits_str="${limits_str}$(printf "${c}${ICON_7D} %.0f%%${RESET}" "$seven_day_pct")"
    fi
  fi
fi

# --- cost (secondary indicator) ---
cost_str=""
if [ -n "$cost" ]; then
  cost_str=$(printf "${COST_COLOR}\$%.2f${RESET}" "$cost")
fi

# --- tokens used (prefer explicit used_percentage; fall back to raw input tokens) ---
tok_str=""
if [ -n "$used_tokens" ]; then
  if [ "$used_tokens" -ge 1000 ] 2>/dev/null; then
    tok_disp=$(awk -v t="$used_tokens" 'BEGIN{printf "%.1fk", t/1000}')
  else
    tok_disp="$used_tokens"
  fi
  if [ -n "$used_pct" ]; then
    tok_str=$(printf "${TOKEN_COLOR}%s tok (%.0f%%)${RESET}" "$tok_disp" "$used_pct")
  else
    tok_str=$(printf "${TOKEN_COLOR}%s tok${RESET}" "$tok_disp")
  fi
fi

# --- context remaining ---
ctx_str=""
if [ -n "$remaining_pct" ]; then
  ctx_str=$(printf "${TOKEN_COLOR}%.0f%% ctx left${RESET}" "$remaining_pct")
fi

# --- session duration ---
dur_str=""
if [ -n "$duration_ms" ]; then
  total_sec=$((duration_ms / 1000))
  h=$((total_sec / 3600))
  m=$(((total_sec % 3600) / 60))
  s=$((total_sec % 60))
  if [ "$h" -gt 0 ]; then
    dur_str=$(printf "${TIME_COLOR}%dh%dm${RESET}" "$h" "$m")
  elif [ "$m" -gt 0 ]; then
    dur_str=$(printf "${TIME_COLOR}%dm%ds${RESET}" "$m" "$s")
  else
    dur_str=$(printf "${TIME_COLOR}%ds${RESET}" "$s")
  fi
fi

# --- model ---
model_str=""
if [ -n "$model" ]; then
  model_str=$(printf "${MODEL_COLOR}%s${RESET}" "$model")
fi

# --- assemble ---
out=""
for part in "$model_str" "${DIR_COLOR}${display_dir}${RESET}" "$git_str" "$limits_str" "$tok_str" "$ctx_str" "$dur_str" "$cost_str"; do
  [ -z "$part" ] && continue
  if [ -z "$out" ]; then
    out="$part"
  else
    out="${out}$(printf "$SEP")${part}"
  fi
done

printf "%b\n" "$out"
