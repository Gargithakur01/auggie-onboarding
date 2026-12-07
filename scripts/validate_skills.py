#!/usr/bin/env python3
"""Validate (and optionally fix) SKILL.md frontmatter so Auggie actually loads the skills.

Problems this catches (all seen during the real migration):
  * frontmatter missing `name`                      -> skill silently not listed
  * frontmatter missing `description`
  * no frontmatter at all
  * unquoted value containing ': ' (YAML parse error), e.g.  description: Default is runtime: shell ...

Only top-level skills are checked (<skills-dir>/<skill>/SKILL.md). Nested SKILL.md files are
sub-documents of their parent skill and are ignored.

  validate_skills.py [DIR ...]          # report only. Default DIRs: ~/.augment/skills and ./.augment/skills
  validate_skills.py --fix [DIR ...]    # fix in place (adds name, quotes values, derives description)
"""
import argparse, glob, os, re, sys

HOME = os.path.expanduser("~")


def split(t):
    if not t.startswith("---\n"):
        return None, t
    end = t.find("\n---", 4)
    if end < 0:
        return None, t
    return t[4:end].split("\n"), t[end:]


def needs_quote(v):
    return bool(v) and v[0] not in "\"'>|[{" and re.search(r":(\s|$)", v) is not None


def check(path, fix):
    skill = os.path.basename(os.path.dirname(path))
    t = open(path).read()
    fm, rest = split(t)
    issues = []
    if fm is None:
        issues.append("no frontmatter")
        body = t
        desc = next((l.strip() for l in body.split("\n") if l.strip() and not l.startswith("#")), skill)
        fm = [f"name: {skill}", "description: " + desc[:300]]
        rest = "\n---\n" + body
        fixed = True
    else:
        fixed = False
    keys = {}
    for i, l in enumerate(fm):
        m = re.match(r"(\w[\w-]*):\s*(.*)$", l)
        if m: keys[m.group(1)] = i
    if "name" not in keys:
        issues.append("missing name"); fm.insert(0, f"name: {skill}"); fixed = True
        keys = {k: v + 1 for k, v in keys.items()}; keys["name"] = 0
    if "description" not in keys:
        issues.append("missing description")
        body = rest.split("\n---", 1)[-1] if rest else ""
        d = next((l.strip() for l in body.split("\n") if l.strip() and not l.startswith(("#", "---"))), skill)
        fm.append("description: " + d[:300]); keys["description"] = len(fm) - 1; fixed = True
    for k in ("name", "description", "trigger"):
        if k in keys:
            m = re.match(rf"{k}:\s*(.*)$", fm[keys[k]])
            v = m.group(1)
            if needs_quote(v):
                issues.append(f"unquoted ': ' in {k} (YAML parse error)")
                fm[keys[k]] = f'{k}: "' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'; fixed = True
    if issues and fix and fixed:
        open(path, "w").write("---\n" + "\n".join(fm) + rest)
    return issues


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dirs", nargs="*"); ap.add_argument("--fix", action="store_true")
    a = ap.parse_args()
    dirs = a.dirs or [f"{HOME}/.augment/skills", os.path.join(os.getcwd(), ".augment/skills")]
    total = bad = 0
    for d in dirs:
        for p in sorted(glob.glob(os.path.join(d, "*", "SKILL.md"))):
            total += 1
            iss = check(p, a.fix)
            if iss:
                bad += 1
                print(f"{'FIXED ' if a.fix else 'PROBLEM'} {p}: {'; '.join(iss)}")
    print(f"{total} skills checked, {bad} with problems" + (" (fixed)" if a.fix and bad else ""))
    sys.exit(1 if bad and not a.fix else 0)


if __name__ == "__main__":
    main()
