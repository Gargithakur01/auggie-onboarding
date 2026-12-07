#!/usr/bin/env bash
# Phase 1: install Auggie IDE (macOS) and make the bundled `auggie` CLI usable.
# Idempotent. Read-only with --check-only.
#
#   setup_auggie.sh --check-only     # report problems, change nothing
#   setup_auggie.sh                  # install to /Applications (needs admin group)
#   setup_auggie.sh --user-install   # no admin rights: install to ~/Applications (see note)
#
# Never run this script with sudo.
set -uo pipefail

INSTALL_URL="https://harness0.harness.io/pkg/l7B_kbSEQD2wjrM7PShm5w/vibe-packages/files/auggie/latest/install.sh"
CHECK_ONLY=0; USER_INSTALL=0
for a in "$@"; do case "$a" in
  --check-only) CHECK_ONLY=1;; --user-install) USER_INSTALL=1;;
  -h|--help) sed -n '2,10p' "$0"; exit 0;;
  *) echo "unknown flag: $a"; exit 2;; esac; done

ok(){ printf '  [ok]   %s\n' "$*"; }; warn(){ printf '  [WARN] %s\n' "$*"; }; bad(){ printf '  [FAIL] %s\n' "$*"; FAILED=1; }
FAILED=0
[ "$(id -u)" = 0 ] && { echo "Do not run as root/sudo: the app would be installed with root-owned files."; exit 1; }

echo "== 1. Environment"
[ "$(uname -s)" = Darwin ] && ok "macOS $(sw_vers -productVersion 2>/dev/null)" || bad "This installer is macOS only (Auggie IDE macOS app)."
code=$(curl -s -m 8 -o /dev/null -w '%{http_code}' https://harness0.harness.io 2>/dev/null || echo 000)
[ "$code" != 000 ] && ok "harness0.harness.io reachable (HTTP $code)" || bad "harness0.harness.io unreachable: connect to the company VPN first."
free_gb=$(df -k /System/Volumes/Data 2>/dev/null | awk 'NR==2{printf "%d", $4/1048576}')
[ -z "$free_gb" ] && free_gb=$(df -k / | awk 'NR==2{printf "%d", $4/1048576}')
if [ "${free_gb:-0}" -lt 3 ]; then bad "Only ${free_gb} GiB free; need at least 3 GiB (download is ~270 MB, unpack needs more). Free space first (restart, Docker prune, caches)."
elif [ "${free_gb:-0}" -lt 8 ]; then warn "${free_gb} GiB free: enough to install, but low for day-to-day use."
else ok "${free_gb} GiB free"; fi

node_ok=""
for n in "$(command -v node 2>/dev/null)" $HOME/.nvm/versions/node/*/bin/node /opt/homebrew/bin/node /usr/local/bin/node; do
  [ -x "$n" ] || continue
  if "$n" -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||(a==22&&b>=13)?0:1)' 2>/dev/null; then node_ok="$n"; break; fi
done
[ -n "$node_ok" ] && ok "Node >= 22.13 found: $node_ok ($("$node_ok" -v)) (needed for the migration tool, not for Auggie)" \
  || warn "No Node >= 22.13 found. Needed for Phase 2. Install with: nvm install 22   (or brew install node@22)"

echo "== 2. Auggie IDE"
APP=""; for p in /Applications/Auggie.app "$HOME/Applications/Auggie.app"; do [ -d "$p" ] && APP="$p" && break; done
if [ -n "$APP" ]; then ok "already installed: $APP"; else
  if [ -w /Applications ]; then ok "/Applications is writable"
  else
    warn "/Applications is not writable for $(id -un): not in the 'admin' group (typical on managed Macs)."
    [ "$USER_INSTALL" = 1 ] || warn "Options: (a) get TEMPORARY admin rights, open a NEW terminal, check 'id' lists 80(admin), rerun this script without sudo; or (b) rerun with --user-install."
  fi
fi

if [ "$CHECK_ONLY" = 1 ]; then echo; [ "$FAILED" = 0 ] && echo "Checks passed." || echo "Fix the FAIL items above, then rerun."; exit "$FAILED"; fi
[ "$FAILED" = 0 ] || { echo "Fix the FAIL items above first."; exit 1; }

if [ -z "$APP" ]; then
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  echo "== 3. Installing"
  curl -fsSL "$INSTALL_URL" -o "$tmp/install.sh" || { echo "Could not download installer (VPN?)."; exit 1; }
  echo "  installer saved to $tmp/install.sh ($(wc -l <"$tmp/install.sh") lines). Review it if you wish before continuing."
  if [ ! -w /Applications ]; then
    [ "$USER_INSTALL" = 1 ] || { echo "No write access to /Applications; see options above."; exit 1; }
    # UNVERIFIED: assumes the installer hard-codes /Applications. Check the output below.
    mkdir -p "$HOME/Applications"
    sed "s#/Applications#$HOME/Applications#g" "$tmp/install.sh" > "$tmp/install_user.sh"
    bash "$tmp/install_user.sh"
  else
    bash "$tmp/install.sh"
  fi
  for p in /Applications/Auggie.app "$HOME/Applications/Auggie.app"; do [ -d "$p" ] && APP="$p" && break; done
  [ -n "$APP" ] && ok "installed: $APP" || { bad "Auggie.app not found after install; read the installer output above."; exit 1; }
fi

echo "== 4. CLI"
bin=$(ls -d "$HOME/Library/Application Support/Auggie/auggie/terminal-bin/"*/auggie 2>/dev/null | tail -1)
if [ -z "$bin" ]; then
  warn "The bundled CLI is created the first time the IDE runs. Open Auggie once (right-click > Open if macOS blocks it), sign in, then rerun this script."
else
  ok "CLI binary: $bin  ($("$bin" --version 2>/dev/null | head -1))"
  rc="$HOME/.zshrc"; touch "$rc"
  if ! grep -q '# >>> auggie cli >>>' "$rc"; then
    cat >> "$rc" <<'EOF'

# >>> auggie cli >>>
# Bundled with Auggie IDE; the hash folder name can change on update.
auggie() {
  local b
  b=$(ls -d "$HOME/Library/Application Support/Auggie/auggie/terminal-bin/"*/auggie 2>/dev/null | tail -1)
  [ -n "$b" ] || { echo "auggie binary not found; open Auggie IDE once" >&2; return 1; }
  "$b" "$@"
}
# <<< auggie cli <<<
EOF
    ok "added 'auggie' function to $rc (open a new terminal to use it)"
  else ok "'auggie' function already in $rc"; fi
fi

cat <<'EOF'

== Next
  1. Open Auggie from Spotlight and sign in (SSO). On first launch macOS may need right-click > Open.
  2. For MCP servers to see your env vars later, launch the IDE from a terminal:  auggie-ide <repo>
  3. Phase 1 is done when:  auggie --version  works in a NEW terminal and the IDE chat answers "hello".
  4. Continue with Phase 2 in SKILL.md.
Never share ~/.augment/session.json: it holds your access token.
EOF
