#!/bin/bash
# Names the tmux window/pane running Claude Code "<status icon> <session name>".
#
# Usage: claude-tmux-title.sh <working|waiting|idle|start|refresh|end|subagent-start|subagent-stop>
#        (JSON payload on stdin)
#
# Wired up from two places:
#   - Claude Code hooks (~/.claude/settings.json) set the status icon.
#   - The statusLine script calls `refresh`: it is the only payload that carries
#     `session_name` (the /rename value), so it keeps the name cache current.
#
# Label priority: /rename name > auto-generated title from the transcript
# (undocumented JSONL format, best effort) > cwd basename.
# Must never print to stdout: UserPromptSubmit hook stdout is injected into the
# model's context.

[ -n "$TMUX_PANE" ] || exit 0
command -v tmux >/dev/null && command -v jq >/dev/null || exit 0

ICON_WORKING="⚙"
ICON_WAITING="?"
ICON_IDLE="✓"
# Ledger badge glyphs (Nerd Font Mono has them; plain Unicode ☐ ⎇ is not in the font).
ICON_TODO=$'\xef\x81\x86'  # nf-fa-check_square_o U+F046
ICON_PR=$'\xef\x90\x87'    # nf-oct-git_pull_request U+F407
MAX_LABEL=28

event=${1:-refresh}
input=$(cat)

dir="${XDG_STATE_HOME:-$HOME/.local/state}/claude-tmux"
mkdir -p "$dir"
key="$dir/${TMUX_PANE#%}"

# \x1f is not IFS whitespace, so empty fields don't collapse.
IFS=$'\x1f' read -r session_name cwd transcript session_id agent_id < <(
    jq -r '[.session_name // "", .cwd // .workspace.current_dir // "", .transcript_path // "", .session_id // "", .agent_id // ""] | join("\u001f")' \
        <<<"$input" 2>/dev/null
)
[ -z "$cwd" ] && cwd=$PWD

if [ "$event" = "end" ]; then
    # Restore the name the window had before we took it over. #{pane_current_command}
    # is no use here: SessionEnd fires while Claude is still the foreground process,
    # and its process name is its version string (e.g. "2.1.287").
    orig=$(cat "$key.orig" 2>/dev/null)
    tmux rename-window -t "$TMUX_PANE" -- "${orig:-$(basename "${SHELL:-zsh}")}" 2>/dev/null
    tmux select-pane -t "$TMUX_PANE" -T "" 2>/dev/null
    for opt in state icon label title badge attn; do
        tmux set-option -wu -t "$TMUX_PANE" "@claude_$opt" 2>/dev/null
    done
    rm -f "$key".*
    exit 0
fi

# A new session in a reused pane must not inherit the previous session's cache.
[ "$event" = "start" ] && rm -f "$key".name "$key".auto "$key".last "$key".agents

case $event in
working | waiting | idle) echo "$event" >"$key.state" ;;
start) echo idle >"$key.state" ;;
esac

# `Stop` fires when the main turn ends even if sub-agents are still running, so track
# them separately and keep showing "working" until the last one stops. Entries are
# "<epoch> <agent_id>"; ones older than AGENT_TTL are ignored so a SubagentStop that
# never fires can't pin the icon forever.
AGENT_TTL=7200
case $event in
subagent-start) echo "$(date +%s) ${agent_id:-anon}" >>"$key.agents" ;;
subagent-stop)
    {
        if [ -n "$agent_id" ]; then
            grep -vF " $agent_id" "$key.agents"
        else
            tail -n +2 "$key.agents"
        fi
    } >"$key.agents.tmp" 2>/dev/null
    mv -f "$key.agents.tmp" "$key.agents"
    ;;
esac
active=$(awk -v cutoff=$(($(date +%s) - AGENT_TTL)) '$1 >= cutoff' "$key.agents" 2>/dev/null | wc -l | tr -d ' ')

# Name registry (undocumented, may change): the only place a background session's name
# lives, since its payloads carry no session_name. Entries with nameSource "derived" are
# auto-generated "<folder>-xx" names, so they are skipped.
if [ -n "$session_id" ]; then
    reg=$(grep -lF "$session_id" "$HOME"/.claude/sessions/*.json 2>/dev/null | head -1)
    [ -n "$reg" ] && reg_name=$(jq -r 'select(.nameSource != "derived") | .name // empty' "$reg" 2>/dev/null)
fi
[ -n "$reg_name" ] && session_name=$reg_name

# statusLine (`refresh`) is authoritative for the name; hook payloads may omit it.
if [ -n "$session_name" ]; then
    echo "$session_name" >"$key.name"
elif [ "$event" = "refresh" ]; then
    rm -f "$key.name"
fi

# Transcript lookup only on hook events: `refresh` runs on every statusline redraw.
if [ "$event" != "refresh" ] && [ -f "$transcript" ]; then
    auto=$(grep -a '"type":"ai-title"' "$transcript" | tail -1 | jq -r '.aiTitle // empty' 2>/dev/null)
    [ -n "$auto" ] && echo "$auto" >"$key.auto"
fi

label=$(cat "$key.name" 2>/dev/null)
[ -z "$label" ] && label=$(cat "$key.auto" 2>/dev/null)
[ -z "$label" ] && label=$(basename "$cwd")
[ "${#label}" -gt "$MAX_LABEL" ] && label="${label:0:$((MAX_LABEL - 1))}…"

state=$(cat "$key.state" 2>/dev/null)
[ "${state:-idle}" = idle ] && [ "${active:-0}" -gt 0 ] && state=working
case $state in
working) icon=$ICON_WORKING ;;
waiting) icon=$ICON_WAITING ;;
*) icon=$ICON_IDLE state=idle ;;

esac
title="$icon $label"

# When a turn ends, speak what ~/.claude/bin/announce stored (or a generic line) after a
# delay, so Louis hears it only if he hasn't come back; only the silent banner while a
# microphone is in use (a call) or the output is muted. Not while sub-agents run: the turn
# isn't really over.
ANNOUNCE_DELAY=${ANNOUNCE_DELAY:-20}
if [ "$event" = idle ]; then
    msg=$(cat "$key.say" 2>/dev/null)
    rm -f "$key.say"
    if [ "${active:-0}" -eq 0 ] && command -v say >/dev/null; then
        turn="$$.$(date +%s)"
        echo "$turn" >"$key.turn"
        (
            sleep "$ANNOUNCE_DELAY"
            [ "$(cat "$key.turn" 2>/dev/null)" = "$turn" ] || exit 0
            [ "$(cat "$key.state" 2>/dev/null)" = working ] && exit 0
            msg=${msg:-"$label is waiting for you"}
            # Banner always, so Notification Center keeps a history of what was said. With
            # terminal-notifier (when allowed) a click brings up iTerm2 on this pane; osascript can't.
            t=$(command -v tmux)
            terminal-notifier -title "$label" -message "$msg" -activate com.googlecode.iterm2 \
                -execute "$t switch-client -t '$TMUX_PANE' \\; select-window -t '$TMUX_PANE' \\; select-pane -t '$TMUX_PANE'" ||
                osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title (item 2 of argv)' -e 'end run' "$msg" "$label"
            if ! "$HOME/.claude/bin/mic-in-use" && [ "$(osascript -e 'output muted of (get volume settings)')" != true ]; then
                # One voice at a time across sessions, with a pause to switch context.
                lockf -k "$dir/say.lock" sh -c 'say "$1"; sleep 2' _ "$msg"
            fi
        ) </dev/null >/dev/null 2>&1 &
    fi
fi

# Optional ledger summary `todo=<n> prs=<m>`, written by a ledger mod (nothing here needs
# it): my open todos, and my PRs that need me. The tab shows it after the label, in the
# @st_attn colour while a PR needs me.
todo=0 prs=0
for kv in $(cat "$key.ledger" 2>/dev/null); do
    case $kv in todo=*) todo=${kv#todo=} ;; prs=*) prs=${kv#prs=} ;; esac
done
badge="" attn=0
[ "$todo" -gt 0 ] 2>/dev/null && badge="$ICON_TODO$todo"
[ "$prs" -gt 0 ] 2>/dev/null && badge="${badge:+$badge }$ICON_PR$prs" attn=1

# Skip tmux calls when nothing changed (statusLine fires constantly).
[ "$title|$badge|$attn" = "$(cat "$key.last" 2>/dev/null)" ] && exit 0
echo "$title|$badge|$attn" >"$key.last"

# Remember the pre-Claude window name for `end`, unless the current name is already
# one we set (e.g. the cache was cleared by `start` mid-session).
if [ ! -f "$key.orig" ]; then
    current=$(tmux display-message -p -t "$TMUX_PANE" '#{window_name}|#{@claude_title}' 2>/dev/null)
    [ "${current%%|*}" != "${current#*|}" ] && echo "${current%%|*}" >"$key.orig"
fi

# @claude_* let the tmux tab format colour the icon (see .tmux.conf). They are set in
# the same call as the rename; the format only trusts them while @claude_title still
# equals the window name, so a manual rename falls back to the plain name.
tmux set-option -w -t "$TMUX_PANE" @claude_state "$state" \; \
    set-option -w -t "$TMUX_PANE" @claude_icon "$icon" \; \
    set-option -w -t "$TMUX_PANE" @claude_label "$label" \; \
    set-option -w -t "$TMUX_PANE" @claude_badge "$badge" \; \
    set-option -w -t "$TMUX_PANE" @claude_attn "$attn" \; \
    set-option -w -t "$TMUX_PANE" @claude_title "$title" \; \
    rename-window -t "$TMUX_PANE" -- "$title" \; \
    select-pane -t "$TMUX_PANE" -T "$title" 2>/dev/null
exit 0
