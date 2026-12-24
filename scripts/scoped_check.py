#!/usr/bin/env python3
"""Run a project's checks for what a branch changed, locally or in CI, from one config.

A project copies this file to scripts/scoped_check.py and writes checks.json at its root:

    {
      "full":    ["npm test"],                      required: the whole check
      "always":  ["npm run lint"],                  optional: cheap checks every scoped run adds
      "skip":    ["docs/**", "*.md"],               optional: paths no check reads
      "full_on": ["package.json", "src/core/**"],   optional: paths that always need the whole check
      "groups":  [{"paths": ["server/**"], "run": ["node --test test/server.test.mjs"]}]
    }

What runs, for the files changed between the merge base and HEAD:
  nothing changed, or only skip paths   -> nothing (exit 0)
  any full_on path, checks.json or this
  script (even inside skip paths), or a
  path no group claims                  -> full
  otherwise                             -> always + the run lines of every matched group
A failure to find the base also runs full, so a scoped run never checks less than it should.

Patterns use / and match the whole path from the repo root: * stays inside one folder, ** spans
folders, ? is one character. A pattern with no / matches the file name in any folder (*.md).
Commands run through the shell from the repo root (cmd.exe on Windows), so keep them portable.
When the base is known, commands see it as $SCOPED_CHECK_BASE (release.py check reads it).
{python} in a command is replaced with the Python running this script, since the name differs by
machine (python3 on Linux and macOS, python or py on Windows).

Usage: python scripts/scoped_check.py [--base REF] [--worktree] [--full] [--plan]
       python scripts/scoped_check.py --pre-push   (from .githooks/pre-push; reads git's ref lines)
Exit status: 0 when every command passed or nothing needed checking, 1 when a command failed,
2 for a bad config. Needs Python 3.9+ and git; no packages.
"""
import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

CONFIG = "checks.json"
SELF = "scripts/scoped_check.py"
ZERO = re.compile(r"^0+$")
# Variables that tie git to one repo. Git can set them for hooks; left in place, a test that runs git
# in a scratch repo would act on this one. Config variables (proxies, credentials) stay.
REPO_VARS = {"GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_OBJECT_DIRECTORY", "GIT_COMMON_DIR",
             "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_PREFIX", "GIT_IMPLICIT_WORK_TREE",
             "GIT_SHALLOW_FILE", "GIT_GRAFT_FILE"}


def clean_env():
    return {k: v for k, v in os.environ.items() if k not in REPO_VARS}


class ConfigError(Exception):
    pass


def git(root, *args):
    """Run git in root; return stdout, or None when git fails."""
    r = subprocess.run(["git", *args], cwd=root, capture_output=True, text=True, env=clean_env())
    return r.stdout if r.returncode == 0 else None


def glob_regex(pattern):
    """Translate a path pattern (*, **, ?) into a compiled regex for whole-path matches."""
    if "/" not in pattern.rstrip("/"):
        pattern = "**/" + pattern
    if pattern.endswith("/"):
        pattern += "**"
    out, i = [], 0
    while i < len(pattern):
        c = pattern[i]
        if pattern.startswith("**/", i):
            out.append("(?:.*/)?")
            i += 3
        elif pattern.startswith("**", i):
            out.append(".*")
            i += 2
        elif c == "*":
            out.append("[^/]*")
            i += 1
        elif c == "?":
            out.append("[^/]")
            i += 1
        else:
            out.append(re.escape(c))
            i += 1
    return re.compile("".join(out) + r"\Z")


def matches(path, patterns):
    return any(glob_regex(p).match(path) for p in patterns)


def load_config(path):
    try:
        cfg = json.loads(Path(path).read_text(encoding="utf-8"))
    except FileNotFoundError:
        raise ConfigError(f"{path} not found; see the top of this script for its format")
    except (OSError, ValueError) as e:
        raise ConfigError(f"{path}: {e}")
    if not isinstance(cfg, dict):
        raise ConfigError(f"{path}: expected a JSON object")

    def str_list(key, value, where):
        if not isinstance(value, list) or not all(isinstance(s, str) and s.strip() for s in value):
            raise ConfigError(f"{path}: {where} must be a list of non-empty strings")
        return value

    if "full" not in cfg:
        raise ConfigError(f"{path}: 'full' (the whole check) is required")
    unknown = set(cfg) - {"full", "always", "skip", "full_on", "groups"}
    if unknown:
        raise ConfigError(f"{path}: unknown keys {sorted(unknown)}")
    out = {k: str_list(k, cfg.get(k, []), k) for k in ("full", "always", "skip", "full_on")}
    if not out["full"]:
        raise ConfigError(f"{path}: 'full' must name at least one command")
    groups = cfg.get("groups", [])
    if not isinstance(groups, list):
        raise ConfigError(f"{path}: groups must be a list")
    out["groups"] = []
    for n, g in enumerate(groups):
        if not isinstance(g, dict) or set(g) - {"name", "paths", "run"}:
            raise ConfigError(f"{path}: groups[{n}] takes only name, paths and run")
        paths = str_list("paths", g.get("paths"), f"groups[{n}].paths")
        run = str_list("run", g.get("run"), f"groups[{n}].run")
        if not paths or not run:
            raise ConfigError(f"{path}: groups[{n}] needs at least one path and one command")
        out["groups"].append({"name": g.get("name") or paths[0], "paths": paths, "run": run})
    return out


def default_base(root):
    """The newest merge base of HEAD and the default branch (remote or local copy), or None.

    A clone can hold a stale origin/master next to a current master (or the reverse); the newest
    merge base is where the branch last met the default branch, so older ones would count commits
    the default branch made (its own version bumps among them) as the branch's.
    """
    candidates = []
    head = git(root, "symbolic-ref", "--quiet", "refs/remotes/origin/HEAD")
    if head:
        candidates.append(head.strip())
    candidates += ["refs/remotes/origin/main", "refs/remotes/origin/master",
                   "refs/heads/main", "refs/heads/master"]
    bases = []
    for ref in candidates:
        if git(root, "rev-parse", "--verify", "--quiet", ref) is None:
            continue
        base = git(root, "merge-base", "HEAD", ref)
        if base and base.strip() not in bases:
            bases.append(base.strip())
    for b in bases:
        if all(git(root, "merge-base", "--is-ancestor", other, b) is not None for other in bases):
            return b
    return bases[0] if bases else None


def changed_files(root, base, worktree=False):
    """Paths changed from base to HEAD (both sides of a rename), or None when base is unusable."""
    args = ["diff", "--name-only", "--no-renames", base]
    if not worktree:
        args.append("HEAD")
    out = git(root, *args)
    if out is None:
        return None
    files = set(out.splitlines())
    if worktree:
        files |= set((git(root, "ls-files", "--others", "--exclude-standard") or "").splitlines())
    return sorted(f for f in files if f)


def plan(cfg, files):
    """Decide what to run. Returns (kind, commands, reason); kind is none, full or scoped."""
    if files is None:
        return "full", cfg["full"], "no base to compare with"
    # Forced paths win over skip, so a broad skip glob can never hide a config or lockfile change.
    forced = [f for f in files if f in (CONFIG, SELF) or matches(f, cfg["full_on"])]
    if forced:
        return "full", cfg["full"], f"{forced[0]} needs the whole check"
    checked = [f for f in files if not matches(f, cfg["skip"])]
    if not checked:
        return "none", [], ("nothing changed" if not files else
                            f"{len(files)} changed file(s), all in skip paths")
    picked, unclaimed = [], []
    for f in checked:
        hit = [g for g in cfg["groups"] if matches(f, g["paths"])]
        if not hit:
            unclaimed.append(f)
        picked += [g for g in hit if g not in picked]
    if unclaimed:
        return "full", cfg["full"], f"{unclaimed[0]} is in no group"
    commands = []
    for cmd in cfg["always"] + [c for g in picked for c in g["run"]]:
        if cmd not in commands:
            commands.append(cmd)
    names = ", ".join(g["name"] for g in picked)
    return "scoped", commands, f"{len(checked)} changed file(s) in: {names}"


def pushed_head(root, lines):
    """For --pre-push, from git's '<local ref> <local sha> <remote ref> <remote sha>' lines.

    Returns ("check", None) to test the working tree, ("skip", reason) when the push sends no
    commits, or ("block", reason) when it sends one the working tree can't stand in for.
    A branch must point at HEAD; a tag may point at HEAD or any commit before it (--follow-tags).
    """
    head = (git(root, "rev-parse", "HEAD") or "").strip()
    sent = 0
    for line in lines:
        parts = line.split()
        if len(parts) != 4 or ZERO.match(parts[1]):
            continue  # a delete
        commit = git(root, "rev-parse", "--verify", "--quiet", parts[1] + "^{commit}")
        if not commit:
            continue  # a tag on a tree or blob: nothing to test
        commit, sent = commit.strip(), sent + 1
        if commit == head:
            continue
        if parts[0].startswith("refs/tags/") and git(
                root, "merge-base", "--is-ancestor", commit, "HEAD") is not None:
            continue
        return "block", (f"{parts[0]} points at {commit[:10]}, which isn't checked out, so the working "
                         "tree can't test it; check it out and push from there")
    if not sent:
        return "skip", "nothing to check (a branch delete or an empty push)"
    return "check", None


def expand(cmd):
    exe = sys.executable
    return cmd.replace("{python}", f'"{exe}"' if " " in exe else exe)


def run(root, commands, base=None):
    env = clean_env()
    if base:
        env["SCOPED_CHECK_BASE"] = base  # so a command can check the same diff (release.py check)
    failed = []
    for cmd in map(expand, commands):
        print(f"\n$ {cmd}", flush=True)
        if subprocess.run(cmd, shell=True, cwd=root, env=env).returncode != 0:
            failed.append(cmd)
    return failed


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--base", help="compare with this ref (default: merge base with the default branch)")
    ap.add_argument("--worktree", action="store_true", help="include uncommitted and untracked files")
    ap.add_argument("--full", action="store_true", help="run the whole check whatever changed")
    ap.add_argument("--plan", action="store_true", help="print what would run, run nothing")
    ap.add_argument("--pre-push", action="store_true", help="called from the pre-push hook")
    args = ap.parse_args(argv)

    top = git(Path.cwd(), "rev-parse", "--show-toplevel")
    if not top:
        print("scoped check: not inside a git repo", file=sys.stderr)
        return 2
    root = Path(top.strip())
    try:
        cfg = load_config(root / CONFIG)
    except ConfigError as e:
        print(f"scoped check: {e}", file=sys.stderr)
        return 2

    if args.pre_push:
        action, reason = pushed_head(root, sys.stdin.read().splitlines())
        if action == "skip":
            print(f"scoped check: {reason}; skipped")
            return 0
        if action == "block":
            print(f"scoped check: {reason} (git push --no-verify skips the check)", file=sys.stderr)
            return 1
        if (git(root, "status", "--porcelain", "--untracked-files=no") or "").strip():
            print("scoped check: note, uncommitted changes are in the tree being tested")

    base = args.base
    if base:
        resolved = git(root, "rev-parse", "--verify", "--quiet", base + "^{commit}")
        base = resolved.strip() if resolved else None
    else:
        base = default_base(root)
    if args.full:
        kind, commands, reason = "full", cfg["full"], "--full"
    else:
        files = changed_files(root, base, args.worktree) if base else None
        kind, commands, reason = plan(cfg, files)

    print(f"scoped check: {kind} ({reason})")
    for cmd in commands:
        print(f"  {expand(cmd)}")
    if args.plan or not commands:
        return 0
    failed = run(root, commands, base)
    if failed:
        print(f"\nscoped check: {len(failed)} of {len(commands)} failed: " + "; ".join(failed))
        if args.pre_push:
            print("Fix it and push again (git push --no-verify skips the check, for a push that must go now).")
        return 1
    print(f"\nscoped check: passed ({len(commands)} command(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main())
