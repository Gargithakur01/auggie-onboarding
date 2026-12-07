---
name: cursor-chat-history
description: Find and continue the user's old Cursor conversations (migrated to Auggie, plus a Markdown archive). Use when the user refers to an earlier chat, "what we discussed before", a past ticket or investigation done in Cursor, or asks to pick up where an old conversation left off.
---

# Cursor chat history

The user used Cursor before moving to Auggie. Their old chats were saved in three places. Use this skill to find the right one, read it, and continue the work with that context.

## Where the chats are (all read-only to you)

| What | Location | Notes |
|---|---|---|
| Migrated sessions | `~/.augment/sessions-v2/<repo-folder>/<id>.jsonl` | Pi v3 session files. Folder name is the repo path with `/` turned into `-`. About 440 sessions across harness-core, drone-git, drone-buildx, kaniko, runner, platformUI, template-library and others. |
| Index of migrated chats | `~/.augment/cursor-to-auggie/imports.json` | Maps each Cursor chat id to its repo, title and session file (`cursorChatId`, `repoPath`, `name`, `auggieSessionPath`). |
| Markdown archive | `~/cursor-chat-archive/<workspace>/<date>-<title>-<id8>.md` | About 150 chats the migration tool could not place in a repo (multi-root workspaces and orphans), for example `multi-root-*`, `orphan`, `unknown-workspace`. Readable as plain text. |
| Canvases | `~/cursor-canvases/<repo>/<name>/index.html` | Old Cursor canvases converted to standalone HTML, with the original `canvas.tsx` beside each. |

Titles ending in `[subagent]` are delegated sub-conversations. They are hidden from search by default.

## How to use it

Use the helper script. It searches titles and message text across both the sessions and the archive.

```sh
S=~/.augment/skills/cursor-chat-history/find_chats.py

python3 $S search <keyword> [<keyword> ...]            # all keywords must match
python3 $S search kaniko cert --repo drone-kaniko      # narrow by repo or workspace name
python3 $S search buildkit gcp --since 2026-06-01      # narrow by date
python3 $S search CI-26300 --titles-only               # fast, titles only
python3 $S recent --repo harness-core --limit 20       # newest chats
python3 $S show <path> --max-chars 20000               # read a chat (first part)
python3 $S show <path> --tail --max-chars 15000        # read the end of a long chat
python3 $S show <path> --from-msg 40 --max-chars 15000 # page through a long chat
```

### Workflow

1. **Search.** Pull keywords from what the user said: ticket ids (CI-12345), service or repo names, error strings, tool names. Start with 1 to 3 keywords. If nothing matches, use fewer or different ones, drop `--repo`, and try `--subagents`.
2. **Show candidates.** List the best 3 to 5 with date, title and repo. If more than one fits, ask the user which one. Don't guess between several plausible chats.
3. **Read the chosen chat.** Start with the beginning (the goal and background), then read the end (where it stopped, conclusions and open items). For long chats, page with `--from-msg` instead of loading everything.
4. **Summarise before acting.** Tell the user in a few lines what that chat was about, what was decided or done, and what was left open. Wait for confirmation if there is any doubt.
5. **Continue the work** from that context. Treat the old chat as background, not as truth: code, branches and files may have changed since. Verify against the current repo before relying on file paths, line numbers, or commands from the old conversation.

## Rules

- Read-only. Never edit, move, or delete anything under `~/.augment/sessions-v2`, `~/.augment/cursor-to-auggie`, `~/cursor-chat-archive` or `~/cursor-canvases`.
- Old chats can contain tokens, keys and other secrets pasted in the conversation. Never repeat them in your answers, in commands, or in files you write.
- Don't paste whole transcripts into the conversation. Quote only the lines that matter.
- Don't search the Cursor database directly (`~/Library/Application Support/Cursor/User/globalStorage/state.vscdb`, about 12 GB). Everything useful has already been exported to the places above.
- Cursor's own transcript files (`~/.cursor/projects/<project>/agent-transcripts/*.jsonl`) may also exist. Use them only if the chat isn't found in the places above.

## Examples

- "Continue the Kaniko image vulnerability chat": `search kaniko vulnerability`, pick the match, `show` its start and end, summarise, ask what to do next.
- "What did we conclude about the git clone file_paths bug?": `search git clone file_paths --titles-only`, then `show <path> --tail`.
- "Find that PagerDuty alert investigation from the runner repo": `search pagerduty --repo runner`.

## Troubleshooting

- **No results:** the chat may have been empty in Cursor (about 35 chats had no saved messages) or filed under a different repo. Retry without `--repo`, with fewer keywords, or `recent`.
- **Slow search:** use `--titles-only` first, or add `--repo` / `--since`.
- **Garbled or empty output from `show`:** the file may be an archive Markdown file or a session with only tool output. Try its sibling files in the same folder.
