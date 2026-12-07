#!/usr/bin/env python3
"""Make migrated Cursor chats appear in the Auggie IDE sidebar.

Based on Kinshuk Bansal's guide "Getting Migrated Cursor Chats Into the Auggie IDE Sidebar":
https://harness.atlassian.net/wiki/spaces/~712020a323d9d3846c4f4a8f9f72d69d052f14/pages/24501289410/Getting+Migrated+Cursor+Chats+Into+the+Auggie+IDE+Sidebar

The IDE does not read ~/.augment/sessions-v2/<project>/<id>.jsonl. It scans
  ~/Library/Application Support/Auggie/auggie/sessions-v2/<id>.jsonl   (flat, no subfolders)
only at startup, and only lists "external" chats whose NEWEST message is < 30 days old.

What this script does (all additive, rerunnable):
  1. Backs up the IDE sessions-v2 folder once (sessions-v2.pre-cursor.bak).
  2. Copies every imported chat file flat into the IDE folder (skips existing).
  3. With --refresh-old: for IDE copies of imported chats whose newest user/assistant
     message is older than --max-age-days (25), sets ONLY that one message's timestamp to
     "now" so the IDE will list it. Message content and all other timestamps are untouched.
     Originals under ~/.augment/sessions-v2 are never modified.
  4. Ensures chat.agentSessions.showExternal is not set to the restrictive last7Days.

Then fully QUIT the IDE (Auggie -> Quit Auggie) and reopen. Run again before 30 days pass
if you used --refresh-old.
"""
import argparse
import json
import os
import shutil
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

HOME = Path.home()
SRC = HOME / ".augment" / "sessions-v2"
APP = HOME / "Library" / "Application Support" / "Auggie"
IDE = APP / "auggie"
ROLES = {"user", "assistant", "promptCommandInvocation", "ruleReference"}


def ts_ms(entry):
    m = entry.get("message") or {}
    if isinstance(m.get("timestamp"), (int, float)):
        return float(m["timestamp"])
    try:
        return datetime.fromisoformat(entry["timestamp"].replace("Z", "+00:00")).timestamp() * 1000
    except Exception:
        return 0.0


def iso(ms):
    return datetime.fromtimestamp(ms / 1000, tz=timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def ide_running():
    return os.system("pgrep -f 'MacOS/Auggie$' >/dev/null 2>&1") == 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--refresh-old", action="store_true",
                    help="bump newest message timestamp of chats older than --max-age-days (see doc)")
    ap.add_argument("--max-age-days", type=int, default=25)
    a = ap.parse_args()

    if not SRC.is_dir():
        sys.exit(f"No imported chats at {SRC}. Run the migrator 'chats' step first.")
    if not IDE.parent.is_dir():
        sys.exit(f"Auggie IDE data not found at {APP}. Install/launch the IDE once first.")
    if ide_running() and not a.dry_run:
        sys.exit("The Auggie IDE is running. Quit it fully (Auggie -> Quit Auggie), then rerun.")

    dst = IDE / "sessions-v2"
    imported = {}
    for d in SRC.iterdir():
        if d.is_dir():
            for f in d.glob("*.jsonl"):
                imported.setdefault(f.name, f)

    bak = IDE / "sessions-v2.pre-cursor.bak"
    if not a.dry_run:
        if dst.exists() and not bak.exists():
            shutil.copytree(dst, bak)
        dst.mkdir(parents=True, exist_ok=True)
        os.chmod(dst, 0o700)

    copied = skipped = 0
    for name, f in imported.items():
        out = dst / name
        if out.exists():
            skipped += 1
            continue
        copied += 1
        if not a.dry_run:
            shutil.copyfile(f, out)
            os.chmod(out, 0o600)
    print(f"imported chats: {len(imported)} | copied: {copied} | already in IDE folder: {skipped}")

    refreshed = fresh = broken = 0
    cutoff = (time.time() - a.max_age_days * 86400) * 1000
    base = time.time() * 1000 - 5 * 60000
    i = 0
    if a.refresh_old:
        for name in imported:
            p = dst / name
            if not p.exists() and a.dry_run:
                p = imported[name]
            try:
                lines = [json.loads(x) for x in p.read_text().splitlines() if x.strip()]
            except Exception:
                broken += 1
                continue
            k, newest = -1, 0.0
            for j, e in enumerate(lines):
                if e.get("type") == "message" and (e.get("message") or {}).get("role") in ROLES:
                    k = j
                    newest = max(newest, ts_ms(e))
            if k < 0:
                continue
            if newest >= cutoff:
                fresh += 1
                continue
            refreshed += 1
            if not a.dry_run:
                t = base + i * 200
                i += 1
                lines[k]["timestamp"] = iso(t)
                if isinstance(lines[k]["message"].get("timestamp"), (int, float)):
                    lines[k]["message"]["timestamp"] = t
                p.write_text("\n".join(json.dumps(x, ensure_ascii=False) for x in lines) + "\n")
        print(f"older than {a.max_age_days}d refreshed: {refreshed} | already recent: {fresh} | unreadable: {broken}")
    else:
        print("(--refresh-old not given: chats whose newest message is >30 days old will stay hidden)")

    sp = APP / "User" / "settings.json"
    try:
        cur = json.loads(sp.read_text()) if sp.exists() else {}
    except Exception:
        print(f"WARN: could not parse {sp}; set chat.agentSessions.showExternal to \"last30Days\" in the IDE filter (funnel icon).")
        cur = None
    if cur is not None:
        if cur.get("chat.agentSessions.showExternal") in (None, "last7Days"):
            if cur.get("chat.agentSessions.showExternal") == "last7Days":
                print("showExternal was last7Days -> setting last30Days")
                if not a.dry_run:
                    cur["chat.agentSessions.showExternal"] = "last30Days"
                    sp.write_text(json.dumps(cur, indent=2) + "\n")
            else:
                print("showExternal not set (default is last30Days): nothing to change")
        else:
            print("showExternal =", cur["chat.agentSessions.showExternal"])

    print("\nNEXT: fully quit the IDE (Auggie -> Quit Auggie; right-click Dock icon -> Quit if a dot remains), reopen,")
    print("then check:  grep 'discovery for provider' \"" + str(APP) + "/logs/$(ls -t \"" + str(APP) + "/logs\" | head -1)/agenthost.log\"")
    if a.dry_run:
        print("(dry run: nothing written)")


if __name__ == "__main__":
    main()
