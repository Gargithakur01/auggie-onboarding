#!/usr/bin/env python3
"""Save Cursor chats the migration tool could not import as readable Markdown files.

Why: `cursor-to-auggie chats` only imports chats it can place in a repo. Chats from multi-root
(.code-workspace) windows, orphaned chats and a few others are skipped. This script reads Cursor's
database READ-ONLY and writes every chat that has messages but is not in the tool's import ledger
to ~/cursor-chat-archive/<workspace>/<date>-<title>-<id8>.md  (folder is chmod 700).

Run AFTER `chats --all --include-subagents --include-archived` has been applied.

  export_unimported_chats.py --dry-run     # count only
  export_unimported_chats.py               # write the archive
  export_unimported_chats.py --out DIR     # custom output folder
"""
import argparse, collections, json, os, re, sqlite3, sys

HOME = os.path.expanduser("~")
CANDIDATES = [
    f"{HOME}/Library/Application Support/Cursor/User/globalStorage/state.vscdb",  # macOS
    f"{HOME}/.config/Cursor/User/globalStorage/state.vscdb",                      # Linux
]


def find_db():
    for p in CANDIDATES:
        if os.path.exists(p):
            return p
    sys.exit("Cursor database not found. Looked in:\n  " + "\n  ".join(CANDIDATES))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=f"{HOME}/cursor-chat-archive")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()

    ledger_path = f"{HOME}/.augment/cursor-to-auggie/imports.json"
    imported = set()
    if os.path.exists(ledger_path):
        imported = set(json.load(open(ledger_path)).get("sessions", {}))
    else:
        print("WARNING: import ledger not found; every chat with messages will be exported.")

    db = find_db()
    # immutable=1: never writes, never takes a lock, safe even while Cursor is open.
    c = sqlite3.connect(f"file:{db}?mode=ro&immutable=1", uri=True)
    with_msgs = {r[0] for r in c.execute(
        "select distinct substr(key,10,36) from cursorDiskKV where key like 'bubbleId:%'")}
    missing = sorted(with_msgs - imported)
    print(f"Cursor chats with messages: {len(with_msgs)} | already imported: {len(with_msgs & imported)} "
          f"| to export: {len(missing)}")
    if a.dry_run:
        return

    base = os.path.join(os.path.dirname(db), "..", "..", "workspaceStorage")
    ws = {}
    if os.path.isdir(base):
        for w in os.listdir(base):
            f = os.path.join(base, w, "workspace.json")
            if os.path.exists(f):
                try:
                    j = json.load(open(f)); ws[w] = j.get("folder") or j.get("workspace") or ""
                except Exception:
                    pass
    hdr = {r[0]: r for r in c.execute("select composerId, workspaceId, createdAt, value from composerHeaders")}
    os.makedirs(a.out, exist_ok=True); os.chmod(a.out, 0o700)
    slug = lambda s: re.sub(r"[^A-Za-z0-9]+", "-", s).strip("-")[:50] or "untitled"
    stats = collections.Counter(); empty = 0
    for i in missing:
        row = c.execute("select value from cursorDiskKV where key=?", (f"composerData:{i}",)).fetchone()
        order = []
        if row:
            try: order = [b["bubbleId"] for b in json.loads(row[0]).get("fullConversationHeadersOnly", [])]
            except Exception: pass
        bub = {}
        for _, v in c.execute("select key,value from cursorDiskKV where key like ?", (f"bubbleId:{i}:%",)):
            try: j = json.loads(v); bub[j["bubbleId"]] = j
            except Exception: pass
        seq = [bub[b] for b in order if b in bub] or sorted(bub.values(), key=lambda j: j.get("createdAt", ""))
        msgs = [(j.get("type"), (j.get("text") or "").strip(), j.get("createdAt", "")) for j in seq]
        msgs = [m for m in msgs if m[1]]
        if not msgs:
            empty += 1; continue
        h = hdr.get(i); wsid = h[1] if h else None; name = ""
        if h:
            try: name = json.loads(h[3]).get("name", "")
            except Exception: pass
        name = name or msgs[0][1][:60].replace("\n", " ")
        folder = ws.get(wsid, "")
        label = slug(os.path.basename(folder.replace("%20", " ")).replace(".code-workspace", "")) if folder \
            else ("orphan" if not h else "unknown-workspace")
        if label in ("workspace-json", "workspace"): label = "multi-root-" + str(wsid)[:6]
        d = os.path.join(a.out, label); os.makedirs(d, exist_ok=True)
        date = (msgs[0][2] or "")[:10] or "undated"
        with open(os.path.join(d, f"{date}-{slug(name)}-{i[:8]}.md"), "w") as f:
            f.write(f"# {name}\n\n- Cursor chat id: {i}\n- Workspace: {folder or 'unknown'}\n- Messages: {len(msgs)}\n\n")
            for t, tx, ts in msgs:
                f.write(f"## {'User' if str(t) == '1' else 'Assistant'}  ({ts})\n\n{tx}\n\n")
        stats[label] += 1
    os.system(f"chmod -R go-rwx '{a.out}'")
    print(f"Exported: {sum(stats.values())} | had no text (nothing to save): {empty} | folder: {a.out}")
    print("Top groups:", stats.most_common(8))


if __name__ == "__main__":
    main()
