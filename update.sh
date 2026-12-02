#!/usr/bin/env bash
# Update what install.sh installs (install.sh itself never upgrades anything).
#
# - Homebrew and Mason update right away: that is where security fixes land (curl, git,
#   openssl, gnupg, nvim, tmux, language servers), from vetted package registries.
# - Plugins cloned straight from GitHub (nvim, zsh, tmux) wait: a new commit is used only
#   once this script has seen it for COOLDOWN_DAYS, so a hijacked repo has time to get
#   caught first. Commit dates can be faked, so the clock starts when we first see it.
#   Run it weekly; the first run only records what it sees.
#
# Afterwards, review and commit dotfiles/nvim/.config/nvim/lazy-lock.json.
set -uo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COOLDOWN_DAYS=${COOLDOWN_DAYS:-7}
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles-update"
LOCK="$DOTFILES/dotfiles/nvim/.config/nvim/lazy-lock.json"
mkdir -p "$STATE"
now=$(date +%s)

warn() { echo "⚠️  $*" >&2; }

# Prints the commit <dir> should move to: the newest tip of <remote ref> first seen at
# least COOLDOWN_DAYS ago. Prints nothing if there is none or it is already checked out.
cooled_tip() { # <state name> <repo dir> <remote ref>
    local dir=$2 log="$STATE/$1" tip sha
    tip=$(git -C "$dir" ls-remote origin "$3" | head -1 | cut -f1)
    [ -n "$tip" ] || { warn "$1: $3 not found on origin"; return; }
    grep -q " $tip\$" "$log" 2>/dev/null || echo "$now $tip" >>"$log"
    sha=$(awk -v cutoff=$((now - COOLDOWN_DAYS * 86400)) '$1 <= cutoff { s = $2 } END { print s }' "$log")
    [ -n "$sha" ] && [ "$sha" != "$(git -C "$dir" rev-parse HEAD)" ] || return
    [ "$(git -C "$dir" rev-parse --is-shallow-repository)" = false ] || git -C "$dir" fetch -q --unshallow
    git -C "$dir" fetch -q origin "$sha" || { warn "$1: cannot fetch $sha"; return; }
    # A tip that doesn't build on what we run means rewritten history: don't follow it.
    git -C "$dir" merge-base --is-ancestor HEAD "$sha" ||
        { warn "$1: $sha does not descend from the current commit, skipped"; return; }
    echo "↑ $1: $(git -C "$dir" rev-list --count "HEAD..$sha") new commit(s)" >&2
    echo "$sha"
}

echo -e "\n🍺 Homebrew\n"
brew update && brew upgrade

echo -e "\n🧰 Mason (language servers and formatters)\n"
nvim --headless -c "MasonToolsUpdateSync" -c "quitall"

echo -e "\n✨ Neovim plugins (cooldown: $COOLDOWN_DAYS days)\n"
nvim --headless "+Lazy! restore" +qa >/dev/null 2>&1 # plugin dirs now match the lockfile
for name in $(jq -r 'keys[]' "$LOCK"); do
    branch=$(jq -r --arg n "$name" '.[$n].branch' "$LOCK")
    old=$(jq -r --arg n "$name" '.[$n].commit' "$LOCK")
    sha=$(cooled_tip "nvim-$name" "$HOME/.local/share/nvim/lazy/$name" "refs/heads/$branch")
    # sed, not jq: keeps lazy's one-line-per-plugin format so the diff stays readable
    [ -z "$sha" ] || sed -i '' "s/$old/$sha/" "$LOCK"
done
nvim --headless "+Lazy! restore" +qa >/dev/null 2>&1

echo -e "\n🐚 zsh and tmux plugins (cooldown: $COOLDOWN_DAYS days)\n"
for dir in ~/.antidote "${ANTIDOTE_HOME:-$HOME/Library/Caches/antidote}"/*/*/*/ ~/.tmux/plugins/*/; do
    [ -d "$dir/.git" ] || continue
    name=$(echo "${dir#"$HOME"/}" | tr -s '/' '_')
    sha=$(cooled_tip "${name%_}" "$dir" HEAD)
    [ -z "$sha" ] || git -C "$dir" merge -q --ff-only "$sha"
done

echo -e "\n✅ Done. Review and commit: git -C $DOTFILES diff -- '*lazy-lock.json'\n"
