# Cursor -> Auggie onboarding kit

Everything one person needs to move from Cursor to Auggie at Harness: install the Auggie IDE, migrate old Cursor chats (and see them in the IDE sidebar), MCP servers, hooks, and per-repo rules/skills/agents/commands, with safety checks and undo.

It is written so that **an AI tool can run it for you** (Auggie, Claude Code, Codex, anything that can read a file and run shell commands). Cursor is not needed.

## Quick start

**Before you start (do this first):**

- **Request administrator access on your Mac.** The Auggie IDE installs into `/Applications`, which needs your macOS user to be in the `admin` group. On a managed Mac you are often not, and the install fails with `ditto: /Applications/Auggie.app: Permission denied`. Ask IT for **temporary admin rights** (or have an admin elevate you) *before* installing, then open a **new** terminal and check that `id` lists `80(admin)`. You do **not** need `sudo`, and you should not run the installer with `sudo`. Admin is only needed for the install step and can be removed afterwards.
- Connect to the **Harness VPN** (the installer and npm registry are internal).
- Have at least ~8 GiB free disk.

Then:

1. Clone this repo anywhere you like and `cd` into it:
   ```bash
   git clone https://github.com/Gargithakur01/auggie-onboarding.git
   cd auggie-onboarding
   ```
2. Run the steps below from that folder (all paths are relative to it).
3. Open any AI coding tool in that folder and say:

   > Follow `SKILL.md` in this folder to onboard me from Cursor to Auggie. Ask before changing anything.

   Or do it by hand, in this order:

   ```bash
   # Phase 1: install Auggie
   bash scripts/setup_auggie.sh --check-only
   bash scripts/setup_auggie.sh

   # Phase 2: migrate (see SKILL.md for every flag and the reasoning)
   bash scripts/run_migrator.sh inspect --all
   bash scripts/run_migrator.sh chats --all --include-subagents --include-archived --dry-run
   python3 scripts/export_unimported_chats.py --dry-run
   # quit the Auggie IDE fully, then:
   python3 scripts/sync_chats_to_ide.py --dry-run --refresh-old
   ```

`SKILL.md` is the source of truth. This README only orients you.

## What's inside

| File | Purpose |
|---|---|
| `SKILL.md` | The complete guide: executor rules, Phase 1 (install), Phase 2 (migrate), verification, checklist, undo |
| `scripts/setup_auggie.sh` | Pre-flight checks (VPN, disk, Node, permissions), installs the IDE, adds an `auggie` shell function. `--check-only` is read-only |
| `scripts/run_migrator.sh` | Runs the official `@harness-pipe/cursor-to-auggie` tool with a suitable Node and the Harness registry, without touching your npm config |
| `scripts/export_unimported_chats.py` | Saves chats the tool can't import (multi-root workspaces, orphans) as Markdown in `~/cursor-chat-archive` |
| `scripts/sync_chats_to_ide.py` | Copies imported chats where the IDE reads them so they appear in the sidebar, including chats older than 30 days |
| `scripts/secrets_to_env.py` | Moves plaintext MCP tokens out of `~/.augment/settings.json` into `~/.augment/mcp.env` (mode 600) |
| `scripts/validate_skills.py` | Finds and fixes `SKILL.md` frontmatter that Auggie would silently reject |
| `scripts/find_in_stashes.sh` | Locates skills/rules that exist only inside git stashes |
| `bundled/cursor-chat-history/` | A skill that lets Auggie search and continue your old Cursor chats |

## Safety

- Nothing is pushed, force-pushed, or deleted. Cursor's own data is only read.
- Every script that writes has `--dry-run` (except the installer, which has `--check-only`).
- Repo migrations create a local branch `chore/migrate-cursor-to-auggie`; each run is reversible with `bash scripts/run_migrator.sh undo <runId>`.
- IDE sync backs up the IDE folder first (`sessions-v2.pre-cursor.bak`) and never modifies your originals in `~/.augment/sessions-v2`.
- Secrets are never printed. Treat `~/.augment/mcp.env` and `~/cursor-chat-archive` as sensitive.

## Known limits

- **30-day sidebar window.** The IDE lists imported chats only if their newest message is under 30 days old. `sync_chats_to_ide.py --refresh-old` bumps one timestamp per old chat (content unchanged). Rerun it with the IDE quit before 30 days pass; otherwise chats drop out of the sidebar (they are not deleted, and the same command restores them). The sidebar then shows the sync date as "last updated".
- The IDE only scans for these chats at startup: **fully quit** (Auggie -> Quit Auggie) and reopen after syncing.
- Path-scoped Cursor rules (`globs:`) become always-on rules, because Auggie rules have no globs.
- Expired tokens in MCP servers (Slack, Harness PATs) are credential issues, not migration bugs; regenerate them.
- Admin rights are required for the standard install. `setup_auggie.sh --user-install` (install to `~/Applications` without admin) is unverified, so request admin first.
- macOS only so far.

## Links and sources

- Auggie IDE installer: https://harness0.harness.io/pkg/l7B_kbSEQD2wjrM7PShm5w/vibe-packages/files/auggie/latest/install.sh
- Migration tool registry (scope `@harness-pipe`, VPN): https://harness0.harness.io/pkg/l7B_kbSEQD2wjrM7PShm5w/pipe-npm-registry/npm/
- Confluence: [Getting Migrated Cursor Chats Into the Auggie IDE Sidebar](https://harness.atlassian.net/wiki/spaces/~712020a323d9d3846c4f4a8f9f72d69d052f14/pages/24501289410/Getting+Migrated+Cursor+Chats+Into+the+Auggie+IDE+Sidebar) (Kinshuk Bansal) - basis for `sync_chats_to_ide.py`
- Atlassian MCP v1 -> v2: https://support.atlassian.com/atlassian-ai-gateway/docs/how-to-upgrade-from-atlassian-rovo-mcp-v1-to-atlassian-rovo-mcp-v2/
- Slack: `#feedback-auggie-ide` for install/IDE issues; migration channel: https://grid-harness.enterprise.slack.com/archives/C0CJ2S97MHP

## Maintaining this kit

Put it in a git repo so fixes reach everyone. When the IDE or `cursor-to-auggie` versions change, re-test `sync_chats_to_ide.py` first; it depends on the IDE's undocumented session folder and 30-day rule. Tested with `cursor-to-auggie` 0.1.1 and Auggie IDE with bundled CLI 1.3.0-prerelease.
