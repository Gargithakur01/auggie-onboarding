#!/usr/bin/env bash
# Find files (including UNTRACKED ones) that exist only inside `git stash` entries.
# Useful for skills, agents or docs you wrote and never committed. Read-only: never applies a stash.
#
#   find_in_stashes.sh <repo> <path-regex>
#   find_in_stashes.sh <path-to-repo> 'skills/.*SKILL.md'
#
# To extract one stash's untracked files WITHOUT applying it (<n> = stash number):
#   cd <repo> && git archive 'stash@{<n>}^3' <path> | tar -x -C /tmp/
set -uo pipefail
repo="${1:?usage: find_in_stashes.sh <repo> <path-regex>}"; pat="${2:?path regex}"
cd "$repo" || exit 1
n=$(git stash list | wc -l | tr -d ' ')
echo "$repo: $n stashes (this can take a minute on large repos)"
for ((i=0; i<n; i++)); do
  msg=$(git stash list --format='%gs' | sed -n "$((i+1))p" | cut -c1-70)
  date=$(git log -1 --format=%cd --date=short "stash@{$i}")
  tracked=$(git diff --name-only "stash@{$i}^1" "stash@{$i}" 2>/dev/null | grep -E "$pat")
  untracked=$(git ls-tree -r --name-only "stash@{$i}^3" 2>/dev/null | grep -E "$pat")
  if [ -n "$tracked$untracked" ]; then
    echo; echo "stash@{$i} | $date | $msg"
    [ -n "$tracked" ] && echo "$tracked" | sed 's/^/   tracked:   /'
    [ -n "$untracked" ] && echo "$untracked" | sed 's/^/   untracked: /'
  fi
done
