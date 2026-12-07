#!/usr/bin/env bash
# Run the cursor-to-auggie migration tool with a Node >= 22.13 and the Harness registry,
# without changing global npm config or the default Node version.
#
#   run_migrator.sh inspect --all
#   run_migrator.sh chats --all --include-subagents --include-archived --dry-run
#   run_migrator.sh repo /path/to/repo --dry-run
#   run_migrator.sh user --dry-run
#   run_migrator.sh undo --list
#
# Requires the company VPN. All arguments are passed through unchanged.
set -uo pipefail
REGISTRY="https://harness0.harness.io/pkg/l7B_kbSEQD2wjrM7PShm5w/pipe-npm-registry/npm/"

pick=""
for n in "$(command -v node 2>/dev/null)" $(ls -d "$HOME"/.nvm/versions/node/*/bin/node 2>/dev/null | sort -V -r) /opt/homebrew/opt/node@22/bin/node /opt/homebrew/bin/node /usr/local/bin/node; do
  [ -x "$n" ] || continue
  "$n" -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||(a==22&&b>=13)?0:1)' 2>/dev/null && { pick="$n"; break; }
done
[ -n "$pick" ] || { echo "Need Node >= 22.13 (try: nvm install 22). Not found." >&2; exit 2; }
export PATH="$(dirname "$pick"):$PATH"
cd /tmp || exit 1   # the tool takes repo paths explicitly; avoid picking up a random cwd
npx -y "--@harness-pipe:registry=$REGISTRY" @harness-pipe/cursor-to-auggie "$@" 2>&1 \
  | grep -v -e 'ExperimentalWarning' -e 'trace-warnings' -e '^npm notice'
exit "${PIPESTATUS[0]}"
