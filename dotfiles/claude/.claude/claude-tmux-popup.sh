#!/bin/bash
# Pick a Claude Code window from every tmux session and jump to it. Windows that need
# you come first: waiting on input, then a PR needing you, then idle, then working.
#
# Reads the @claude_* window options set by claude-tmux-title.sh (the ledger badge
# included), so it needs nothing else. Bound to prefix-L in .tmux.conf.
# `--list` prints the sorted rows instead of opening fzf (for testing).

[ -n "$TMUX" ] || exit 0
tab=$'\t'

# A window counts only while its name is still the title we set (see .tmux.conf).
rows=$(tmux list-windows -a -F "#{?#{&&:#{@claude_state},#{==:#{window_name},#{@claude_title}}},1,0}${tab}#{session_name}${tab}#{window_id}${tab}#{window_index}${tab}#{@claude_state}${tab}#{@claude_attn}${tab}#{@claude_icon}${tab}#{@claude_label}${tab}#{@claude_badge}" |
    awk -F'\t' -v OFS='\t' '
        $1 != 1 { next }
        {
            rank = $5 == "waiting" ? 0 : ($6 == 1 ? 1 : ($5 == "idle" ? 2 : 3))
            icon = $5 == "waiting" ? "\033[31m" : ($5 == "working" ? "\033[33m" : "\033[32m")
            badge = $9 == "" ? "" : ($6 == 1 ? "  \033[34m" $9 : "  \033[2m" $9)
            print rank, $2, $3, "[" $2 ":" $4 "] " icon $7 "\033[0m " $8 badge "\033[0m"
        }' | sort -s -n -k1,1 | cut -f2-)

if [ "$1" = "--list" ]; then
    printf '%s\n' "$rows"
    exit 0
fi
if [ -z "$rows" ]; then
    echo "No Claude windows"
    sleep 1
    exit 0
fi
command -v fzf >/dev/null || { echo "fzf is not installed"; sleep 2; exit 1; }

# --no-preview: a global FZF_DEFAULT_OPTS preview would run on these rows.
pick=$(printf '%s\n' "$rows" | fzf --ansi --reverse --no-preview --delimiter="$tab" --with-nth=3 --prompt='claude> ') || exit 0
IFS=$'\t' read -r session window _ <<<"$pick"
tmux switch-client -t "$session" \; select-window -t "$window"
