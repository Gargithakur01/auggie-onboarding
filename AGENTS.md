# Agent instructions: Cursor -> Auggie onboarding

This repo onboards a Harness engineer from Cursor to Auggie (IDE + CLI) and moves their old Cursor chats, MCP servers, hooks and repo config. It works from any AI tool (Auggie, Claude Code, Codex, Copilot, Gemini, ...) because everything is plain files and shell scripts.

## If the user asks to onboard, migrate from Cursor, set up Auggie, or keep old Cursor chats

1. Read `SKILL.md` in this folder fully. It is the source of truth; this file is only the entry point.
2. Ask the user ONE question first: "Do you have administrator access on this Mac?" (needed to install the IDE into /Applications) and confirm the Harness VPN is on. If admin is missing, stop and tell them to request temporary admin from IT, then rerun.
3. Run `./onboard.sh --dry-run --yes` and show the user the summary.
4. After the user agrees, run `./onboard.sh --yes` (you have no interactive terminal, so without `--yes` every confirmation auto-declines).
5. If you are running INSIDE the Auggie IDE, the script detects it and will NOT quit the IDE (that would end your session). Relay its `[todo]` line: the user must run `./onboard.sh --skip-install --skip-chats --skip-user --skip-repos --yes` from Terminal.app to register chats in the sidebar.
6. Read the `[todo]` list at the end of the output to the user, then verify with SKILL.md sections 2.5 and 2.6 and report the final checklist.
7. If the script stops, follow the manual steps in `SKILL.md` for that phase, one step at a time.

## Hard rules

- Never push branches, never force anything, never use `--no-verify`.
- Never print secrets (`~/.augment/mcp.env`, `~/.augment/session.json`, tokens in settings). Names only.
- Never delete Cursor data (`~/Library/Application Support/Cursor`, `~/.cursor`).
- Never run with `sudo` or as root. Never `sudo curl | bash`.
- Do not edit user repos beyond what `onboard.sh`/the migrator does (new local branch `chore/migrate-cursor-to-auggie`). Check `git status` counts before and after.
- Ask before anything the scripts do not already cover.

Humans are only needed for: admin rights, signing in to Auggie once, quitting the IDE (when not running inside it), regenerating expired MCP tokens, and reviewing repo migration branches.
