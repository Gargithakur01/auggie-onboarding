#!/usr/bin/env bash
# One-command Cursor -> Auggie onboarding.  Run from the cloned repo folder:
#
#   ./onboard.sh              # interactive: asks once at each risky step
#   ./onboard.sh --yes        # unattended: answers "yes" to every confirmation
#   ./onboard.sh --dry-run    # shows what would happen, writes nothing (safe first run)
#
# Humans are only needed for: (1) getting macOS admin rights before the IDE install,
# (2) signing in to Auggie, (3) agreeing to quit the IDE so chats can be registered,
# (4) regenerating any expired MCP tokens afterwards.
#
# Everything is rerunnable: finished steps are detected and skipped. Nothing is ever pushed
# or deleted; Cursor data is read-only. Log: ~/.augment/onboarding-<timestamp>.log
#
# Options:
#   --yes, -y            do not ask for confirmation
#   --dry-run            no writes anywhere (installer and IDE quit are skipped)
#   --skip-install       skip Phase 1 (Auggie already installed)
#   --skip-chats | --skip-user | --skip-repos | --skip-ide   skip a part of Phase 2
#   --repos "p1 p2"      migrate only these repo paths (default: auto-detect via the migrator)
#   --allow-dirty        migrate repos even if their working tree has uncommitted changes
#   --no-launch          do not relaunch the IDE at the end
#   --no-zshrc-secrets   do not add the mcp.env source line to ~/.zshrc
# macOS bash 3.2 compatible.

set -u
PKG="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$PKG/scripts"
YES=0; DRY=0; SKIP_INSTALL=0; SKIP_CHATS=0; SKIP_USER=0; SKIP_REPOS=0; SKIP_IDE=0
ALLOW_DIRTY=0; NO_LAUNCH=0; REPOS=""; NO_ZSHRC=0
while [ $# -gt 0 ]; do
  case "$1" in
    --yes|-y) YES=1;; --dry-run) DRY=1;; --skip-install) SKIP_INSTALL=1;;
    --skip-chats) SKIP_CHATS=1;; --skip-user) SKIP_USER=1;; --skip-repos) SKIP_REPOS=1;;
    --skip-ide) SKIP_IDE=1;; --allow-dirty) ALLOW_DIRTY=1;; --no-launch) NO_LAUNCH=1;;
    --no-zshrc-secrets) NO_ZSHRC=1;; --repos) shift; REPOS="${1:-}";;
    -h|--help) sed -n '2,24p' "$0"; exit 0;;
    *) echo "Unknown option: $1 (see --help)"; exit 2;;
  esac; shift
done

[ "$(id -u)" = 0 ] && { echo "Do not run as root/sudo. Run as your normal user."; exit 1; }
[ "$(uname)" = Darwin ] || { echo "macOS only for now."; exit 1; }
mkdir -p "$HOME/.augment"
LOG="$HOME/.augment/onboarding-$(date +%Y%m%d-%H%M%S).log"; : > "$LOG"; chmod 600 "$LOG"
exec > >(tee -a "$LOG") 2>&1

DONE=(); TODO=(); WARN=()
say()  { printf '\n\033[1m== %s\033[0m\n' "$*"; }
info() { printf '   %s\n' "$*"; }
good() { local m="$*"; [ "$DRY" = 1 ] && m="(dry-run, not applied) $m"; printf '   [ok]   %s\n' "$m"; DONE+=("$m"); }
warn() { printf '   [warn] %s\n' "$*"; WARN+=("$*"); }
todo() { printf '   [todo] %s\n' "$*"; TODO+=("$*"); }
die()  { printf '\n[stop] %s\n' "$*"; summary; exit 1; }
run()  { if [ "$DRY" = 1 ]; then info "(dry-run) $*"; else "$@"; fi; }

confirm() {  # confirm "question"  -> 0 = yes
  [ "$YES" = 1 ] && { info "$1 -> yes (--yes)"; return 0; }
  [ -t 0 ] || { info "$1 -> no (not a terminal; rerun with --yes to auto-approve)"; return 1; }
  local a; read -r -p "   $1 [y/N] " a; case "$a" in y|Y|yes|YES) return 0;; *) return 1;; esac
}

summary() {
  say "Summary"
  local i
  for i in "${DONE[@]+"${DONE[@]}"}"; do printf '   [done] %s\n' "$i"; done
  for i in "${WARN[@]+"${WARN[@]}"}"; do printf '   [warn] %s\n' "$i"; done
  [ ${#TODO[@]} -gt 0 ] && { printf '\n   Needs you:\n'; for i in "${TODO[@]}"; do printf '   - %s\n' "$i"; done; }
  printf '\n   Log: %s\n' "$LOG"
  [ "$DRY" = 1 ] && printf '   (dry run: nothing was changed)\n'
}

migrator() { bash "$S/run_migrator.sh" "$@"; }
ide_running() { pgrep -f 'MacOS/Auggie$' >/dev/null 2>&1; }
# True when this script runs inside an Auggie IDE terminal/agent: quitting the IDE would kill us (and the AI driving us).
inside_ide() {
  local p=$$ c n=0
  while [ -n "$p" ] && [ "$p" -gt 1 ] 2>/dev/null && [ $n -lt 40 ]; do
    c="$(ps -o comm= -p "$p" 2>/dev/null)"   # executable path only, not args
    case "$c" in *Auggie.app/Contents/*) return 0;; esac
    p="$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')"; n=$((n+1))
  done
  return 1
}
IDE_APP=""; for p in /Applications/Auggie.app "$HOME/Applications/Auggie.app"; do [ -d "$p" ] && IDE_APP="$p" && break; done

# ---------------------------------------------------------------- Phase 1
say "Phase 1: Auggie install"
if [ "$SKIP_INSTALL" = 1 ]; then info "skipped (--skip-install)"
elif [ -n "$IDE_APP" ]; then good "Auggie IDE already installed ($IDE_APP)"; bash "$S/setup_auggie.sh" --check-only >/dev/null 2>&1 || warn "pre-flight reported issues; run: bash scripts/setup_auggie.sh --check-only"
else
  bash "$S/setup_auggie.sh" --check-only || {
    todo "Request temporary ADMIN rights from IT (needed to write /Applications), open a NEW terminal, confirm 'id' shows 80(admin), then rerun ./onboard.sh. Also check VPN and free disk."
    die "Pre-flight failed (see above)."; }
  if [ "$DRY" = 1 ]; then info "(dry-run) would install Auggie via setup_auggie.sh"
  elif confirm "Install the Auggie IDE now?"; then
    bash "$S/setup_auggie.sh" || { todo "Install failed. If it was 'Permission denied', get temporary admin rights and rerun ./onboard.sh. Else ask Slack #feedback-auggie-ide."; die "Install failed."; }
    for p in /Applications/Auggie.app "$HOME/Applications/Auggie.app"; do [ -d "$p" ] && IDE_APP="$p" && break; done
    good "Auggie IDE installed"
    todo "Open the IDE once and sign in with Harness SSO (needed once; I cannot do this for you)."
  else die "Install declined."; fi
fi

# ---------------------------------------------------------------- Phase 2
say "Phase 2: pre-checks"
command -v git >/dev/null || die "git not found."
command -v python3 >/dev/null || die "python3 not found (install Xcode command line tools: xcode-select --install)."
if ! migrator --version >/dev/null 2>&1; then
  todo "Cannot run the migration tool. Connect the Harness VPN and make sure Node >= 22.13 exists (nvm install 22), then rerun."
  die "Migrator unavailable."
fi
good "migrator $(migrator --version 2>/dev/null | tail -1) ready"
INSPECT="$(mktemp)"; trap 'rm -f "$INSPECT"' EXIT
migrator inspect --all --json 2>/dev/null > "$INSPECT" || true
python3 - "$INSPECT" <<'EOF' || true
import json,sys
try: d=json.load(open(sys.argv[1]))
except Exception: print("   (inspect returned no data)"); sys.exit()
n=sum(len(r.get("chats",[])) for r in d.get("chatsByRepo",[])); imp=sum(r.get("importableCount",0) for r in d.get("chatsByRepo",[]))
print(f"   Cursor chats found: {n} (importable: {imp}) across {len(d.get('chatsByRepo',[]))} workspaces")
print(f"   Repos with Cursor config: {sum(1 for r in d.get('repos',[]) if r.get('totalFiles'))}")
EOF

# ---- chats
if [ "$SKIP_CHATS" = 1 ]; then info "chats skipped"; else
  say "Chats"
  FLAGS="--all --include-subagents --include-archived --no-ide"
  if [ "$DRY" = 1 ]; then migrator chats $FLAGS --dry-run; else migrator chats $FLAGS --yes; fi
  rc=$?; [ $rc -le 3 ] && good "chats imported (exit $rc; 3 = some need manual review)" || warn "chats step exit $rc"
  say "Chats the tool cannot import -> Markdown archive"
  if [ "$DRY" = 1 ]; then python3 "$S/export_unimported_chats.py" --dry-run; else python3 "$S/export_unimported_chats.py" && good "unimported chats saved under ~/cursor-chat-archive"; fi
  say "Chat search skill"
  if [ "$DRY" = 1 ]; then info "(dry-run) would install cursor-chat-history skill"; else
    mkdir -p "$HOME/.augment/skills"
    if [ -d "$HOME/.augment/skills/cursor-chat-history" ]; then info "already installed"; else cp -R "$PKG/bundled/cursor-chat-history" "$HOME/.augment/skills/" && good "cursor-chat-history skill installed"; fi
  fi
fi

# ---- user config
if [ "$SKIP_USER" = 1 ]; then info "user config skipped"; else
  say "User config (MCP servers, hooks, global rules/skills)"
  if [ "$DRY" = 1 ]; then migrator user --dry-run; else migrator user --yes; fi
  rc=$?; [ $rc -le 3 ] && good "user config migrated (exit $rc)" || warn "user config exit $rc"
  SET="$HOME/.augment/settings.json"
  if [ -f "$SET" ]; then
    say "Secrets out of settings.json"
    ZF=""; [ "$NO_ZSHRC" = 1 ] && ZF="--no-zshrc"
    if [ "$DRY" = 1 ]; then python3 "$S/secrets_to_env.py" --dry-run $ZF; else python3 "$S/secrets_to_env.py" $ZF && good "MCP secrets moved to ~/.augment/mcp.env (mode 600)"; fi
    if grep -q 'mcp.atlassian.com/v1/mcp' "$SET" 2>/dev/null; then
      if [ "$DRY" = 1 ]; then info "(dry-run) would switch Atlassian MCP to /v2/mcp"; else
        cp "$SET" "$SET.pre-atlassian-v2.bak"; sed -i '' 's#mcp.atlassian.com/v1/mcp#mcp.atlassian.com/v2/mcp#g' "$SET" && good "Atlassian MCP endpoint moved to v2"; fi
    fi
    grep -q 'mcp.atlassian.com/v1/sse' "$SET" 2>/dev/null && todo "Atlassian MCP uses the old /v1/sse endpoint; change it to https://mcp.atlassian.com/v2/mcp in ~/.augment/settings.json."
    todo "MCP servers may need fresh tokens if old ones expired (Slack/Harness PATs show 0 tools or invalid_auth). Update ~/.augment/mcp.env, then restart the IDE from a terminal: auggie-ide <repo>."
  fi
fi

# ---- repos
if [ "$SKIP_REPOS" = 1 ]; then info "repos skipped"; else
  say "Repo config (rules, skills, agents, commands)"
  if [ -n "$REPOS" ]; then REPO_LIST="$(printf '%s\n' $REPOS)"
  else REPO_LIST="$(python3 - "$INSPECT" <<'EOF'
import json,sys
try: d=json.load(open(sys.argv[1]))
except Exception: sys.exit()
for r in d.get("repos",[]):
    if r.get("isGitRepo") and r.get("totalFiles"): print(r["repoPath"])
EOF
)"; fi
  if [ -z "$REPO_LIST" ]; then info "no repos with Cursor config detected"; else
    printf '%s\n' "$REPO_LIST" | while IFS= read -r R; do
      [ -d "$R/.git" ] || [ -f "$R/.git" ] || { echo "   [skip] $R (not a git repo)"; continue; }
      B="$(git -C "$R" branch --show-current 2>/dev/null)"
      case "$B" in main|master|develop|production|prod|release/*)
        echo "   [skip] $R is on protected branch '$B'. Switch to a feature branch (git -C \"$R\" switch -c <name>) and rerun."; continue;; esac
      if git -C "$R" rev-parse --verify -q chore/migrate-cursor-to-auggie >/dev/null; then echo "   [skip] $R already has chore/migrate-cursor-to-auggie"; continue; fi
      BEFORE="$(git -C "$R" status --porcelain | wc -l | tr -d ' ')"
      AD=""
      if [ "$BEFORE" != 0 ]; then
        if [ "$ALLOW_DIRTY" = 1 ]; then AD="--allow-dirty"; else echo "   [skip] $R has $BEFORE uncommitted change(s). Rerun with --allow-dirty (only adds new files; yours are untouched) or commit/stash first."; continue; fi
      fi
      echo "   -> $R (branch $B)"
      if [ "$DRY" = 1 ]; then migrator repo "$R" $AD --dry-run | tail -15; else
        migrator repo "$R" $AD --yes | tail -12; rc=${PIPESTATUS[0]}
        AFTER="$(git -C "$R" status --porcelain | wc -l | tr -d ' ')"
        echo "   [ok] $R migrated on branch chore/migrate-cursor-to-auggie (exit $rc); your uncommitted files: before=$BEFORE after=$AFTER"
        [ -d "$R/.augment/skills" ] && python3 "$S/validate_skills.py" --fix "$R/.augment/skills" | tail -3
        git -C "$R" switch "$B" >/dev/null 2>&1 || true
      fi
    done
    good "repo migration pass finished (local branches only; nothing pushed)"
    todo "Review each repo's chore/migrate-cursor-to-auggie branch; items with exit code 3 need manual review. Path-scoped Cursor rules (globs) become always-on rules."
  fi
fi
if [ -d "$HOME/.augment/skills" ]; then
  if [ "$DRY" = 1 ]; then python3 "$S/validate_skills.py" | tail -2; else python3 "$S/validate_skills.py" --fix | tail -2; fi
fi

# ---- IDE sidebar
if [ "$SKIP_IDE" = 1 ] || [ -z "$IDE_APP" ]; then info "IDE sidebar sync skipped (IDE not installed or --skip-ide)"; else
  say "Show chats in the IDE sidebar"
  if [ "$DRY" = 1 ]; then
    migrator ide --dry-run 2>&1 | tail -12
  elif inside_ide; then
    warn "Running inside the Auggie IDE: not quitting it (that would end this session)."
    todo "Open Terminal.app (outside the IDE), cd to this repo and run: ./onboard.sh --skip-install --skip-chats --skip-user --skip-repos --yes   (it quits the IDE, registers your chats in the sidebar and relaunches it). Or quit Auggie yourself and run: bash scripts/run_migrator.sh ide --yes"
  else
    if ide_running; then
      if confirm "The Auggie IDE is running and must be fully quit to register chats. Quit it now?"; then
        osascript -e 'quit app "Auggie"' >/dev/null 2>&1; for i in 1 2 3 4 5 6 7 8 9 10; do ide_running || break; sleep 1; done
        ide_running && { todo "Auggie is still running. Quit it fully (Auggie -> Quit Auggie, Dock right-click -> Quit) and run: bash scripts/run_migrator.sh ide --yes"; SKIP_IDE=1; }
      else todo "Quit Auggie fully, then run: bash scripts/run_migrator.sh ide --yes"; SKIP_IDE=1; fi
    fi
    if [ "$SKIP_IDE" != 1 ]; then
      migrator ide --yes; rc=$?
      if [ $rc -ge 1 ] && [ $rc -ne 3 ]; then
        warn "migrator 'ide' exit $rc; using the bundled fallback sync script"
        python3 "$S/sync_chats_to_ide.py" --refresh-old && good "chats copied into the IDE folder (fallback)"
      else good "chats registered for the IDE (migrator 'ide')"; fi
      todo "Chats listed in the IDE sidebar expire after 30 days of age; rerun './onboard.sh --skip-install --skip-user --skip-repos --skip-chats' (it asks to quit the IDE) before then to refresh them."
      if [ "$NO_LAUNCH" != 1 ] && command -v auggie-ide >/dev/null; then
        info "launching the IDE from this terminal (so it inherits MCP env vars)"; (auggie-ide >/dev/null 2>&1 &)
        sleep 12
        L="$HOME/Library/Application Support/Auggie/logs/$(ls -t "$HOME/Library/Application Support/Auggie/logs" 2>/dev/null | head -1)/agenthost.log"
        [ -f "$L" ] && grep "discovery for provider" "$L" | tail -1 | cut -c1-220 || warn "could not read the IDE log yet; check it later (see SKILL.md 2.1)"
      fi
    fi
  fi
fi

say "Done"
todo "Sign in to the IDE if you have not yet, then try: 'List the skills you have loaded' and 'Use the cursor-chat-history skill to find my chat about <topic>'."
summary
