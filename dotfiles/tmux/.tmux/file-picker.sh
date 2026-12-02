#!/usr/bin/env bash
# prefix-f: pick files under the pane's directory and type their paths into the pane.
# Paths get an @ prefix when Claude Code runs in the pane, shell quoting otherwise.
set -euo pipefail

pane=$(tmux display -p '#{pane_id}')
pid=$(tmux display -p '#{pane_pid}')

files=$(fd -H --follow --type f --exclude .git |
    fzf --multi --reverse --preview 'bat --style=numbers --color=always {}') || exit 0

fmt='%q '
pgrep -P "$pid" -f claude >/dev/null && fmt='@%s '

out=""
while IFS= read -r f; do
    printf -v q "$fmt" "$f"
    out+=$q
done <<<"$files"

# -l: send as text, so a file named like a key (e.g. "Enter") isn't pressed
tmux send-keys -t "$pane" -l "$out"
