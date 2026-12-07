#!/usr/bin/env python3
"""Search and read the user's old Cursor chats (migrated to Auggie, plus a Markdown archive).

Usage:
  find_chats.py search <keyword> [<keyword> ...] [--repo NAME] [--since YYYY-MM-DD]
                [--limit N] [--subagents] [--titles-only]
  find_chats.py show <path> [--max-chars N] [--tail] [--from-msg N]
  find_chats.py recent [--repo NAME] [--limit N]

All keywords must match (case-insensitive AND). Read-only: never modifies anything.
"""
import argparse, glob, json, os, re, sys

HOME = os.path.expanduser("~")
LEDGER = f"{HOME}/.augment/cursor-to-auggie/imports.json"
SESSIONS = f"{HOME}/.augment/sessions-v2"
ARCHIVE = f"{HOME}/cursor-chat-archive"


def load_ledger():
    try:
        return json.load(open(LEDGER))["sessions"]
    except Exception:
        return {}


def session_messages(path):
    """Yield (role, text, timestamp) from an Auggie pi-v3 session jsonl."""
    for line in open(path, errors="replace"):
        try:
            j = json.loads(line)
        except Exception:
            continue
        if j.get("type") != "message":
            continue
        m = j.get("message", {})
        content = m.get("content", [])
        if isinstance(content, str):
            text = content
        else:
            text = "\n".join(c.get("text", "") for c in content if isinstance(c, dict) and c.get("type") == "text")
        if text.strip():
            yield m.get("role", "?"), text, j.get("timestamp", "")


def archive_messages(path):
    role, ts, buf = None, "", []
    for line in open(path, errors="replace"):
        m = re.match(r"## (User|Assistant)\s+\((.*)\)", line)
        if m:
            if role and buf:
                yield role.lower(), "".join(buf).strip(), ts
            role, ts, buf = m.group(1), m.group(2), []
        elif role:
            buf.append(line)
    if role and buf:
        yield role.lower(), "".join(buf).strip(), ts


def candidates(args):
    ledger = load_ledger()
    by_path = {v["auggieSessionPath"]: v for v in ledger.values()}
    items = []
    for p in glob.glob(f"{SESSIONS}/*/*.jsonl"):
        meta = by_path.get(p, {})
        name, cwd, first_ts = meta.get("name", ""), meta.get("repoPath", ""), ""
        try:
            with open(p) as f:
                for line in f:
                    j = json.loads(line)
                    if j.get("type") == "session":
                        first_ts = j.get("timestamp", ""); cwd = cwd or j.get("cwd", "")
                    elif j.get("type") == "session_info":
                        name = name or j.get("name", ""); break
        except Exception:
            pass
        items.append(dict(kind="session", path=p, title=name, repo=cwd, date=first_ts[:10]))
    for p in glob.glob(f"{ARCHIVE}/*/*.md"):
        title, ws = os.path.basename(p), os.path.basename(os.path.dirname(p))
        try:
            title = open(p).readline().lstrip("# ").strip()
        except Exception:
            pass
        items.append(dict(kind="archive", path=p, title=title, repo=ws, date=os.path.basename(p)[:10]))
    out = []
    for it in items:
        if not args.subagents and "[subagent]" in it["title"]:
            continue
        if args.repo and args.repo.lower() not in (it["repo"] + it["path"]).lower():
            continue
        if args.since and it["date"] and it["date"] < args.since:
            continue
        out.append(it)
    return out


def snippet(text, kw, width=110):
    i = text.lower().find(kw.lower())
    if i < 0:
        return ""
    s = text[max(0, i - width // 2): i + width // 2].replace("\n", " ")
    return "..." + s + "..."


def cmd_search(args):
    kws = [k.lower() for k in args.keywords]
    results = []
    for it in candidates(args):
        title_l = it["title"].lower()
        title_hits = sum(k in title_l for k in kws)
        if args.titles_only:
            if title_hits == len(kws):
                results.append((10, it, "")); 
            continue
        text_all = [it["title"]]
        msgs = session_messages(it["path"]) if it["kind"] == "session" else archive_messages(it["path"])
        blob = it["title"].lower() + "\n"
        for role, text, _ in msgs:
            blob += text.lower() + "\n"; text_all.append(text)
        if all(k in blob for k in kws):
            score = title_hits * 20 + sum(blob.count(k) for k in kws) ** 0.5
            sn = next((snippet(t, kws[0]) for t in text_all if kws[0] in t.lower() and t is not it["title"]), "")
            results.append((score, it, sn))
    results.sort(key=lambda r: (r[0], r[1]["date"]), reverse=True)
    if not results:
        print("No matches. Try fewer or different keywords, drop --repo, or add --subagents.")
        return
    for score, it, sn in results[: args.limit]:
        print(f"[{it['date'] or 'undated'}] ({it['kind']}) {it['title'][:90]}")
        print(f"    repo/workspace: {it['repo']}")
        print(f"    path: {it['path']}")
        if sn:
            print(f"    match: {sn}")
    print(f"\n{min(len(results), args.limit)} of {len(results)} matches shown.")


def cmd_recent(args):
    items = sorted(candidates(args), key=lambda i: i["date"], reverse=True)[: args.limit]
    for it in items:
        print(f"[{it['date'] or 'undated'}] ({it['kind']}) {it['title'][:90]} | {it['repo']}\n    {it['path']}")


def cmd_show(args):
    p = args.path
    msgs = list(session_messages(p) if p.endswith(".jsonl") else archive_messages(p))
    msgs = msgs[args.from_msg:]
    print(f"# {len(msgs)} messages shown (from index {args.from_msg}) in {p}")
    lines = [f"\n--- {role.upper()} {ts[:19]} ---\n{text}" for role, text, ts in msgs]
    out = "\n".join(lines)
    if args.max_chars and len(out) > args.max_chars:
        out = ("[... earlier messages omitted; use --from-msg to page ...]\n" + out[-args.max_chars:]) if args.tail \
            else out[: args.max_chars] + "\n[... truncated; use --max-chars or --from-msg to read more ...]"
    print(out)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sp = ap.add_subparsers(dest="cmd", required=True)
    s = sp.add_parser("search"); s.add_argument("keywords", nargs="+")
    r = sp.add_parser("recent")
    for x in (s, r):
        x.add_argument("--repo"); x.add_argument("--since"); x.add_argument("--limit", type=int, default=15)
        x.add_argument("--subagents", action="store_true")
    s.add_argument("--titles-only", action="store_true")
    h = sp.add_parser("show"); h.add_argument("path"); h.add_argument("--max-chars", type=int, default=20000)
    h.add_argument("--tail", action="store_true"); h.add_argument("--from-msg", type=int, default=0)
    a = ap.parse_args()
    {"search": cmd_search, "recent": cmd_recent, "show": cmd_show}[a.cmd](a)


if __name__ == "__main__":
    main()
