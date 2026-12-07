---
name: cursor-to-auggie-onboarding
description: "End-to-end onboarding from Cursor to Auggie at Harness. Phase 1 installs and verifies the Auggie IDE and CLI. Phase 2 migrates Cursor chats, MCP servers and hooks, repo rules, skills, agents and commands, and recovers anything the official tool misses. Use when the user wants to move from Cursor to Auggie, or says migrate Cursor, set up Auggie, or keep old Cursor chats."
---

# Cursor -> Auggie onboarding (complete guide)

This file is self-contained. It can be executed by **Auggie** or by **any other AI coding tool** (Claude Code, Codex, etc.), or followed by a human. You do not need Cursor to be running. Cursor's data is only read from disk.

Package layout (this folder):

```
SKILL.md                       <- this guide
scripts/setup_auggie.sh        Phase 1: checks + installs Auggie IDE, adds `auggie` shell function
scripts/run_migrator.sh        wraps the official @harness-pipe/cursor-to-auggie tool (picks right Node)
scripts/export_unimported_chats.py   saves chats the tool could not import as Markdown
scripts/secrets_to_env.py      moves plaintext MCP secrets out of settings.json into ~/.augment/mcp.env
scripts/sync_chats_to_ide.py   makes imported chats appear in the IDE sidebar
scripts/validate_skills.py     checks/fixes SKILL.md frontmatter that Auggie would reject
scripts/find_in_stashes.sh     finds files that exist only inside git stashes
bundled/cursor-chat-history/   skill that lets Auggie search/continue old Cursor chats
```

## Reference links (where each source is used below)

| What | Link | Used in |
|---|---|---|
| Migration tool: `@harness-pipe/cursor-to-auggie` (README pasted from the internal package; install via the registry below) | Registry: https://harness0.harness.io/pkg/l7B_kbSEQD2wjrM7PShm5w/pipe-npm-registry/npm/ (VPN required) | Phase 2 (all migrator steps) |
| Auggie IDE installer (beta announcement from the R&D Town Hall) | https://harness0.harness.io/pkg/l7B_kbSEQD2wjrM7PShm5w/vibe-packages/files/auggie/latest/install.sh | Phase 1.2 |
| Getting Migrated Cursor Chats Into the Auggie IDE Sidebar (Kinshuk Bansal, Confluence) | https://harness.atlassian.net/wiki/spaces/~712020a323d9d3846c4f4a8f9f72d69d052f14/pages/24501289410/Getting+Migrated+Cursor+Chats+Into+the+Auggie+IDE+Sidebar | Phase 2.1 (sidebar) and `scripts/sync_chats_to_ide.py` |
| Atlassian MCP v1 -> v2 upgrade guide | https://support.atlassian.com/atlassian-ai-gateway/docs/how-to-upgrade-from-atlassian-rovo-mcp-v1-to-atlassian-rovo-mcp-v2/ (new endpoint `https://mcp.atlassian.com/v2/mcp`) | Phase 2.2 step 2 |
| Slack `#feedback-auggie-ide` | Ask here for install problems, the IDE sidebar and `--user-install` | Phase 1 troubleshooting, 2.1 |
| Slack channel shared during this setup | https://grid-harness.enterprise.slack.com/archives/C0CJ2S97MHP | Team discussion/announcements for the migration (name not verified; needs Slack access) |

Below, `$PKG` means the folder containing this file (wherever the user cloned or copied it). Set it once per terminal: `export PKG="$(pwd)"` while inside that folder.

## Rules for the executor (AI or human)

1. **Ask before** installing software, writing into `~/.augment`, and creating git branches. Show what you are about to do first.
2. **Never push** any branch, never force anything, never use `--no-verify`. Migration branches stay local until the user says otherwise.
3. **Never print secret values** (tokens, API keys, `~/.augment/mcp.env`, `~/.augment/session.json`). Show names only. If a command might print a token, do not run it.
4. **Never delete Cursor data** (`~/Library/Application Support/Cursor`, `~/.cursor`). The user may need it later.
5. **One repo at a time.** Before and after each repo migration run `git status --short | wc -l` and confirm the user's working tree is unchanged.
6. Every migrator run is reversible: `$PKG/scripts/run_migrator.sh undo <runId>`. Record runIds.
7. Prefer `--dry-run` first for anything that writes, and show the user the summary.
8. Do not use `sudo` with `curl | bash`. If admin rights are needed, see Phase 1 troubleshooting.

**Prerequisites (confirm each with the user before Phase 1):**

- **Administrator access on the Mac, requested BEFORE installing.** The IDE installs to `/Applications`, which needs the user to be in the macOS `admin` group; on managed Macs they usually are not. Tell the user to request **temporary admin rights from IT** (or have an admin elevate them), then open a **new terminal** and confirm `id` shows `80(admin)`. Never run the installer with `sudo`. Admin is only needed for the install step.
- macOS, **Harness VPN connected** (the registry and installer are internal), git, Node >= 22.13 (only for the migrator; the scripts find it via nvm or Homebrew; if missing: `brew install node@22` or `nvm install 22`).

---

# FASTEST PATH: automated run

From this folder, `./onboard.sh --dry-run` (preview) then `./onboard.sh` (or `--yes` to skip questions) performs Phase 1 and Phase 2 below end to end, including repo auto-detection, secrets cleanup, skill validation, quitting/relaunching the IDE and registering chats in the sidebar. As an executor, **prefer running `onboard.sh` and then verifying with 2.5/2.6** instead of running each step by hand; fall back to the manual steps if it stops. You have no interactive terminal, so pass `--yes` for the real run (after the user agrees to the dry-run summary), otherwise every confirmation auto-declines. If you are running inside the Auggie IDE, `onboard.sh` detects it and does not quit the IDE; tell the user to run `./onboard.sh --skip-install --skip-chats --skip-user --skip-repos --yes` from Terminal.app afterwards. It only needs the user for: admin rights, IDE sign-in, quitting the IDE, expired tokens, reviewing repo branches. Read its `[todo]` summary to the user.

---

# PHASE 1: Install and verify Auggie

## 1.1 Pre-flight (read-only)

First ask: "Do you have administrator access on this Mac?" If not, stop and have them request it (see Prerequisites) before running anything below.

```bash
bash "$PKG/scripts/setup_auggie.sh" --check-only
```

Checks: macOS, VPN reachability, free disk (fails under 3 GiB, warns under 8 GiB), Node, existing install, `/Applications` writability. Fix every `[FAIL]` before continuing. If the Mac is above ~95% full, tell the user to free space first (restart, empty trash, `docker system prune` without `-a`, clear caches) because the installer and later migration both write several GiB.

## 1.2 Install

```bash
bash "$PKG/scripts/setup_auggie.sh"
```

It downloads the official `install.sh` (link in the table above) to a temp file and runs it as the normal user (never as root). It then adds an `auggie()` function to `~/.zshrc` that resolves the CLI bundled inside the app (the installer links `auggie-ide` and `harness-cosmos` into `/opt/homebrew/bin` but **not** an `auggie` CLI; the CLI lives at `~/Library/Application Support/Auggie/auggie/terminal-bin/<hash>/auggie`).

Open a **new terminal**, then verify:

```bash
type auggie && auggie --version
auggie-ide --help >/dev/null && echo IDE-linked
```

Support: Slack `#feedback-auggie-ide`.

## 1.3 Sign in

Launch from a terminal so the IDE inherits environment variables (needed for MCP secrets later):

```bash
auggie-ide ~/path/to/any/repo
```

Sign in with Harness SSO in the IDE. For the CLI run `auggie` once and complete login.

## 1.4 Smoke test

In the IDE chat (or `auggie`), ask: "Say hello and list the files in this repo root." If it answers, Phase 1 is done.

## Phase 1 troubleshooting

| Symptom | Cause / fix |
|---|---|
| `ditto: /Applications/Auggie.app: Permission denied` | User is not in the macOS `admin` group. Get temporary admin from IT (or an admin elevates you), then rerun `setup_auggie.sh` as a **normal user** (no sudo). Elevation only needs to cover the `/Applications` write. Fallback: `setup_auggie.sh --user-install` tries `~/Applications`. This path is **unverified**; if it fails, ask `#feedback-auggie-ide`. |
| curl timeouts / 401 / DNS | VPN not connected. |
| `auggie: command not found` | New terminal not opened, or `~/.zshrc` block missing: rerun `setup_auggie.sh`. |
| Node older than 22.13 | Only matters for the migrator. `nvm install 22`. |
| "No space left" | See 1.1. |

---

# PHASE 2: Migrate everything from Cursor

Order matters. Chats go first because they are the thing that is hardest to recover; config afterwards.

## 2.0 Inspect (read-only)

```bash
bash "$PKG/scripts/run_migrator.sh" inspect --all
```

This lists Cursor chats per workspace, repos with `.cursor/` config, and user-level config (MCP servers, hooks). It writes nothing. Show the user the counts. Exit codes of every migrator command: `0` ok, `1` error, `2` bad usage, `3` finished but some items need **manual review**.

The wrapper pins the Harness registry via a command-line flag (`--@harness-pipe:registry=https://harness0.harness.io/pkg/l7B_kbSEQD2wjrM7PShm5w/pipe-npm-registry/npm/`) and does not touch the user's global npm config. If npx cannot reach it, VPN is off.

## 2.1 Chats

```bash
bash "$PKG/scripts/run_migrator.sh" chats --all --include-subagents --include-archived --dry-run
```

Review the summary (imported / skipped and why), then apply by removing `--dry-run`. What this does:

- Converts each Cursor chat to an Auggie session at `~/.augment/sessions-v2/<encoded-repo-path>/<id>.jsonl` (pi v3 JSONL).
- Records a ledger at `~/.augment/cursor-to-auggie/imports.json` mapping Cursor chat id -> Auggie session id/path.
- Re-running is safe (already-imported chats are skipped via `sourceHash`).

**What the tool does NOT import** (so nothing is lost):

- Chats from multi-root (`.code-workspace`) windows, orphaned chats with no workspace, and chats with no messages.

Export all of those (and anything else not in the ledger) to readable Markdown:

```bash
python3 "$PKG/scripts/export_unimported_chats.py" --dry-run     # shows counts
python3 "$PKG/scripts/export_unimported_chats.py"               # writes ~/cursor-chat-archive/<workspace>/<date>-<title>-<id8>.md
```

The output folder is chmod 700 because chats can contain pasted secrets.

Also keep any Cursor "canvases" if the user used them (`~/.cursor/projects/*/canvases`); copy them somewhere durable, as Auggie has no equivalent viewer.

### Install the chat-search skill (so Auggie can find and continue old chats)

```bash
mkdir -p ~/.augment/skills && cp -R "$PKG/bundled/cursor-chat-history" ~/.augment/skills/
```

It provides `search`, `recent` and `show` over the imported sessions, the ledger and the Markdown archive. It is read-only.

### Make the chats show in the IDE sidebar

Newer migrator versions (0.1.3+) include `ide`: with the IDE quit, `bash "$PKG/scripts/run_migrator.sh" ide --yes` does the same as the script below (copy flat, refresh >25-day-old chats, set `showExternal`). `onboard.sh` uses it and falls back to `sync_chats_to_ide.py` on older versions.

Source: [Getting Migrated Cursor Chats Into the Auggie IDE Sidebar](https://harness.atlassian.net/wiki/spaces/~712020a323d9d3846c4f4a8f9f72d69d052f14/pages/24501289410/Getting+Migrated+Cursor+Chats+Into+the+Auggie+IDE+Sidebar) by Kinshuk Bansal. `scripts/sync_chats_to_ide.py` automates its Steps 2 to 4 (Step 1 is the per-project re-import below; Steps 5 and 6 are the quit/reopen and log check). Tested by the guide with `@harness-pipe/cursor-to-auggie` 0.1.1 and bundled CLI 1.3.0-prerelease; re-verify if versions differ.

The IDE does not read `~/.augment/sessions-v2/<project>/<id>.jsonl`. It scans `~/Library/Application Support/Auggie/auggie/sessions-v2/<id>.jsonl` (flat, no subfolders) **only at startup**, and lists only external chats whose newest message is **< 30 days old**. Do not write into `agent-host.db` by hand.

1. (Optional, more complete) Re-import per project folder, because `chats --all` assigns chats to parent folders that have no transcript and skips many:
   ```bash
   cd ~/path/to/work-folder
   for d in */; do bash "$PKG/scripts/run_migrator.sh" chats "${d%/}" --with-tools --include-subagents --include-archived --yes; done
   ```
   Already-imported chats are skipped. "No transcript on disk" chats are unrecoverable.
2. **Quit the IDE completely** (Auggie -> Quit Auggie; Dock right-click -> Quit if a dot remains). The script refuses to run while it is open.
3. Sync:
   ```bash
   python3 "$PKG/scripts/sync_chats_to_ide.py" --dry-run --refresh-old
   python3 "$PKG/scripts/sync_chats_to_ide.py" --refresh-old
   ```
   It backs up the IDE folder once (`sessions-v2.pre-cursor.bak`), copies chats flat (never overwrites), leaves originals untouched, and with `--refresh-old` sets **only the newest message's timestamp** of each >25-day-old chat to now (content and other timestamps unchanged). Tell the user: the sidebar will show the sync date as the "last updated" time, and the 30-day clock restarts, so **rerun before 30 days pass** (then restart the IDE). Chats continued in the IDE stay recent on their own. Without `--refresh-old`, only chats with a message in the last 30 days appear.
4. Reopen the IDE (launch with `auggie-ide <repo>`), then verify:
   ```bash
   L="$HOME/Library/Application Support/Auggie/logs/$(ls -t "$HOME/Library/Application Support/Auggie/logs" | head -1)/agenthost.log"
   grep "discovery for provider" "$L"      # expect: N candidate(s) (N external), N registered, ... 0 skipped as older than 30 days
   ```
   Chats then appear in the sidebar (filter funnel -> Created Externally -> Last 30 days if hidden; `chat.agentSessions.showExternal` must not be `last7Days`; the script fixes that if set) and open as normal interactive sessions.

Troubleshooting: no `discovery` line = IDE wasn't fully quit; `0 candidate(s)` = files are in subfolders; `skipped as older than 30 days` = rerun with `--refresh-old` and restart; chats vanished after ~a month = clock expired, rerun. Undo: delete the copied files from the IDE folder or restore `sessions-v2.pre-cursor.bak`.

Still CLI-only for resuming in a terminal: `auggie session list --all`, `auggie --resume`.

## 2.2 User-level config (MCP servers, hooks)

```bash
bash "$PKG/scripts/run_migrator.sh" user --dry-run
bash "$PKG/scripts/run_migrator.sh" user
```

The tool merges into `~/.augment/settings.json` without overwriting what exists. Then:

1. **Move plaintext secrets out of settings.json** (the migrator copies tokens verbatim):
   ```bash
   python3 "$PKG/scripts/secrets_to_env.py" --dry-run
   python3 "$PKG/scripts/secrets_to_env.py"
   ```
   It rewrites values to `${VAR}` references, stores real values in `~/.augment/mcp.env` (mode 600), backs up settings, and adds a `source` line to `~/.zshrc`. Open a **new terminal** and start the IDE with `auggie-ide <repo>` so the variables are inherited. Launching from the Dock will not have them.
2. **Atlassian**: the old `/v1/mcp` endpoint is deprecated (removed 2027-03-01). In `~/.augment/settings.json` set the URL to `https://mcp.atlassian.com/v2/mcp` ([upgrade guide](https://support.atlassian.com/atlassian-ai-gateway/docs/how-to-upgrade-from-atlassian-rovo-mcp-v1-to-atlassian-rovo-mcp-v2/)).
3. **Verify**: `auggie mcp list`, then in the IDE open Customizations and confirm servers show *connected* with a tool count.
   - 0 tools / 401 / `invalid_auth` = the token expired. This is a credential problem, not a migration problem. Ask the user to regenerate it and update `~/.augment/mcp.env`, then restart the IDE from the terminal.
   - A server pointing at `localhost` that hangs = the local service is not running.
4. **Hooks**: the migrator wraps Cursor hooks with `cursor-to-auggie hook-adapter`. That is a no-op unless the tool is installed globally; tell the user and leave it unless they rely on those hooks.

## 2.3 Repo-level config (rules, skills, agents, commands)

First list candidate repos from `inspect --all`. For **each** repo, sequentially:

```bash
cd <repo>
git status --short | wc -l            # note the number
git branch --show-current
bash "$PKG/scripts/run_migrator.sh" repo --dry-run
```

Show the plan. Then apply:

```bash
bash "$PKG/scripts/run_migrator.sh" repo            # or add --allow-dirty (see below)
git status --short | wc -l            # must be unchanged for the user's own files
```

Facts and gotchas:

- It **refuses protected branches** (`main`, `master`, `develop`, `prod`, `release/*`). Start from any feature branch or create one (`git switch -c some-branch`), do not migrate on a protected branch.
- It **refuses a dirty working tree** unless `--allow-dirty`. If the user does not want to disturb their changes, use `--allow-dirty` after confirming the tool only adds new files (it never overwrites existing ones). The dry-run lists exactly which files it adds.
- It creates a local branch `chore/migrate-cursor-to-auggie` from the current branch and commits there. **Do not push.** Ask the user later whether they want a PR (usually `.augment/` should be committed by the team once, not by each person; coordinate in the team channel first).
- Large repos can write a lot of files; make sure disk is OK (see 1.1). If the tool wants to put generated files somewhere you do not want committed, add them to `.git/info/exclude` rather than editing `.gitignore`.
- Exit code 3 = items need **manual review**. Read the printed list. Typical ones:
  - Path-scoped Cursor rules (`globs:`) become always-on Auggie rules because Auggie rules have no `globs:` field. Mention this.
  - Rules or skills that reference Cursor-only tools (e.g. a Cursor `Task` tool or Cursor MCP names) need their wording updated.
  - Cursor `commands/` become Auggie commands; `agents/` become agents (they show up in the `/` menu).
- Record the `runId` per repo for undo.

After all repos:

```bash
python3 "$PKG/scripts/validate_skills.py"            # checks ~/.augment/skills and ./.augment/skills
python3 "$PKG/scripts/validate_skills.py" --fix      # repairs in place
```

Auggie silently drops a skill when its YAML frontmatter is invalid: missing `name`/`description`, or an unquoted `: ` inside the description. Run this in each migrated repo (pass the dir: `validate_skills.py <repo>/.augment/skills`). Fix the files on the migration branch only.

## 2.4 Recover things that only exist in git stashes (optional but often needed)

People often stashed skills/rules that were never committed. To find a file:

```bash
bash "$PKG/scripts/find_in_stashes.sh" <repo> '<regex for the path or name>'
```

It lists tracked and untracked files that live only in stashes (read-only). Extract without applying the stash:

```bash
git archive 'stash@{N}^3' <path> | tar -x -C /tmp/restore     # untracked files live in the 3rd parent
git show 'stash@{N}:<path>'                                   # tracked files
```

Then copy into `~/.augment/skills/<name>/` and run `validate_skills.py --fix`.

## 2.5 Verify (ask the Auggie agent these, in a migrated repo, IDE started via `auggie-ide <repo>`)

1. "List the skills and rules you have loaded for this repo." (expect the repo's migrated ones)
2. "Use the cursor-chat-history skill to find my chat about <a topic you remember>." (expect a match with a path)
3. "List the MCP servers you can call and their tools; call one read-only tool." (expect real results)
4. "Check which environment variables beginning with <your MCP var prefix> are set. Show names only, never values."
5. Type `/` in chat and confirm migrated commands and agents appear.

## 2.6 Final checklist (report to the user)

- [ ] Auggie IDE opens, signed in; `auggie --version` works in a new terminal
- [ ] Chats imported: N (CLI-resumable); Markdown archive: M files; location noted
- [ ] Chats visible in the IDE sidebar (`discovery for provider` log line shows N registered)
- [ ] `cursor-chat-history` skill installed and finds an old chat
- [ ] `~/.augment/settings.json` has no plaintext secrets; `~/.augment/mcp.env` is mode 600
- [ ] MCP servers connected; list of any that need new credentials
- [ ] Each repo: migration branch name, runId, user's `git status` count unchanged, items needing manual review
- [ ] Nothing pushed; Cursor data untouched
- [ ] Known limits explained (30-day sidebar window and rerun reminder, glob loss, expired tokens)

## Undo

```bash
bash "$PKG/scripts/run_migrator.sh" undo --list
bash "$PKG/scripts/run_migrator.sh" undo <runId>
```

To fully remove a local migration branch after undo: `git branch -D chore/migrate-cursor-to-auggie` (ask first).

## Where Cursor stores things (for manual recovery)

- Chats: `~/Library/Application Support/Cursor/User/globalStorage/state.vscdb` (macOS) or `~/.config/Cursor/User/globalStorage/state.vscdb` (Linux), SQLite, table `cursorDiskKV`, keys `composerData:<id>` and `bubbleId:<id>:<n>`. Open **read-only** (`file:...?mode=ro&immutable=1`) and never while writing.
- User MCP: `~/.cursor/mcp.json`; hooks: `~/.cursor/hooks.json`; repo config: `<repo>/.cursor/{rules,skills,agents,commands}`.

## Getting help

- Install or IDE problems, sidebar behavior: Slack `#feedback-auggie-ide`.
- Migration discussion: https://grid-harness.enterprise.slack.com/archives/C0CJ2S97MHP
- Sidebar mechanics and the 30-day rule: the Confluence guide linked in 2.1.
- If this package is wrong or outdated for your machine, fix it and tell the maintainer; versions of the IDE and the migration tool change.
