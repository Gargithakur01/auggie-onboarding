#!/usr/bin/env python3
"""Move literal secrets out of an Auggie settings.json into a private env file.

The migration tool copies MCP server env values from ~/.cursor/mcp.json into
~/.augment/settings.json verbatim, including API keys and tokens. This replaces every env value whose
NAME contains KEY, TOKEN, SECRET or PASSWORD with a ${VAR} reference and writes the real values to
~/.augment/mcp.env (chmod 600), which your shell sources. Identical values share one variable.
Values are never printed.

  secrets_to_env.py --dry-run
  secrets_to_env.py                          # applies, keeps settings.json.pre-secrets.bak
  secrets_to_env.py --settings PATH --env-file PATH --no-zshrc

IMPORTANT for repo-level .augment/settings.json that is committed to git: run this BEFORE committing,
and commit only the ${VAR} version.
"""
import argparse, json, os, re, shlex, shutil, sys

HOME = os.path.expanduser("~")
PAT = re.compile(r"(KEY|TOKEN|SECRET|PASSWORD)", re.I)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--settings", default=f"{HOME}/.augment/settings.json")
    ap.add_argument("--env-file", default=f"{HOME}/.augment/mcp.env")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--no-zshrc", action="store_true")
    a = ap.parse_args()

    d = json.load(open(a.settings))
    existing = {}
    if os.path.exists(a.env_file):
        for l in open(a.env_file):
            m = re.match(r"export (\w+)=(.*)", l)
            if m:
                try: existing[m.group(1)] = shlex.split(m.group(2))[0]
                except Exception: pass
    by_value = {v: k for k, v in existing.items()}
    new_lines, replaced = [], 0
    for name, s in d.get("mcpServers", {}).items():
        env = s.get("env") or {}
        for k, v in list(env.items()):
            if not PAT.search(k) or not isinstance(v, str) or not v or v.startswith("${"):
                continue
            if v in by_value:
                var = by_value[v]
            else:
                var = re.sub(r"[^A-Z0-9]", "_", f"{name}_{k}".upper())
                while var in existing and existing[var] != v:
                    var += "_2"
                existing[var] = v; by_value[v] = var
                new_lines.append(f"export {var}={shlex.quote(v)}")
            env[k] = "${" + var + "}"; replaced += 1
    print(f"{replaced} secret value(s) found; {len(new_lines)} new variable(s): "
          f"{[l.split('=')[0][7:] for l in new_lines]}")
    if a.dry_run or not replaced:
        print("(dry run / nothing to do: no files changed)" if a.dry_run else "Nothing to change.")
        return
    shutil.copy2(a.settings, a.settings + ".pre-secrets.bak"); os.chmod(a.settings + ".pre-secrets.bak", 0o600)
    json.dump(d, open(a.settings, "w"), indent=2); os.chmod(a.settings, 0o600)
    first = not os.path.exists(a.env_file)
    with open(a.env_file, "a") as f:
        if first: f.write("# secrets referenced by settings.json (chmod 600). Do not commit.\n")
        f.write("\n".join(new_lines) + ("\n" if new_lines else ""))
    os.chmod(a.env_file, 0o600)
    if not a.no_zshrc:
        rc = f"{HOME}/.zshrc"; txt = open(rc).read() if os.path.exists(rc) else ""
        if a.env_file not in txt and "mcp.env" not in txt:
            with open(rc, "a") as f:
                f.write(f'\n# Auggie MCP secrets\n[ -f "{a.env_file}" ] && source "{a.env_file}"\n')
            print("Added a 'source' line to ~/.zshrc")
    print(f"Done. Backup: {a.settings}.pre-secrets.bak. Open a NEW terminal, then launch the IDE with `auggie-ide <repo>` "
          "so it inherits the variables.")


if __name__ == "__main__":
    main()
