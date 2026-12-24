#!/usr/bin/env python3
"""Let the release pick the version: PRs add change fragments, a release job turns them into one version.

A project copies this file next to scoped_check.py (scripts/release.py; it imports that script)
and writes release.json at its root:

    {
      "packages": [
        {
          "name": "my-plugin",                         optional label for messages and the commit
          "changes": "changes",                        folder of fragments, one file per PR
          "changelog": "CHANGELOG.md",
          "heading": "## {version}",                   optional; {version} and {date} (UTC, YYYY-MM-DD)
          "versions": [
            {"file": "manifest.json", "key": "version"},             the first one is the source
            {"file": "package.json", "key": "version"},
            {"file": "package-lock.json", "key": ["packages", "", "version"]},
            {"file": "versions.json", "map": {"file": "manifest.json", "key": "minAppVersion"}}
          ],
          "shipped": ["src/**", "styles.css", "manifest.json"],   changes here need a fragment
          "tag": "{version}"                           optional; omit for no tag
        }
      ]
    }

A fragment is changes/<branch-or-slug>.md:

    ---
    bump: minor
    ---
    - One user-facing line per change.

patch is a tweak or fix, minor a feature, major a break. README.md and dot files in the folder are
not fragments. A key is one name or a list of names and indexes for nested values. A "map" entry
adds "<new version>": "<value of its key>" to a JSON object, as Obsidian's versions.json wants.

Commands:
  check [--base REF]   the PR gate: every fragment is well formed; between the base and HEAD no
                       version field, map entry or changelog version heading changed; a change to a
                       shipped path came with a fragment. The base defaults to $SCOPED_CHECK_BASE
                       (scoped_check.py sets it), then the merge base with the default branch.
  plan                 print what a release would do now, change nothing.
  apply                write the versions, fold the fragments into the changelog under the new
                       heading and delete them. No git.
  publish --branch B --check CMD [--remote origin] [--dry-run]
                       the release job: reset to the remote branch, apply, run CMD (the full check),
                       commit "release: ...", tag, and push the commit and tags atomically. Does
                       nothing when there are no fragments. A rejected push (the branch moved) starts
                       over from the new tip, up to 3 times. Refuses a version whose tag or changelog
                       heading already exists, so a version is never released twice.
Exit status: 0 ok or nothing to do, 1 a check or release failed, 2 a bad config.
Needs Python 3.9+ and git; no packages.
"""
import argparse
import datetime
import json
import os
import re
import subprocess
import sys
from pathlib import Path

sys.dont_write_bytecode = True  # no __pycache__ left in the project's scripts/ folder
sys.path.insert(0, str(Path(__file__).resolve().parent))
import scoped_check as sc  # noqa: E402  (copied next to this file)

CONFIG = "release.json"
BUMPS = ("patch", "minor", "major")
SEMVER = re.compile(r"\d+\.\d+\.\d+")
FRONT = re.compile(r"\A---[ \t]*\r?\n(.*?)\r?\n---[ \t]*(?:\r?\n|\Z)(.*)\Z", re.S)
SCALAR = re.compile(r"-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?|true|false|null")


class ConfigError(Exception):
    pass


class ReleaseError(Exception):
    pass


# --- config -------------------------------------------------------------------------------------

def load_config(path):
    try:
        cfg = json.loads(Path(path).read_text(encoding="utf-8"))
    except FileNotFoundError:
        raise ConfigError(f"{path} not found; see the top of this script for its format")
    except (OSError, ValueError) as e:
        raise ConfigError(f"{path}: {e}")
    pkgs = cfg.get("packages") if isinstance(cfg, dict) else None
    if not isinstance(pkgs, list) or not pkgs or set(cfg) - {"packages"}:
        raise ConfigError(f"{path}: expected {{\"packages\": [...]}} with at least one package")
    out = []
    for n, p in enumerate(pkgs):
        where = f"{path}: packages[{n}]"
        if not isinstance(p, dict):
            raise ConfigError(f"{where} must be an object")
        unknown = set(p) - {"name", "changes", "changelog", "heading", "versions", "shipped", "tag"}
        if unknown:
            raise ConfigError(f"{where}: unknown keys {sorted(unknown)}")
        for key in ("changes", "changelog"):
            if not isinstance(p.get(key), str) or not p[key].strip():
                raise ConfigError(f"{where}: '{key}' (a path) is required")
        heading = p.get("heading", "## {version}")
        if not isinstance(heading, str) or "{version}" not in heading:
            raise ConfigError(f"{where}: heading must contain {{version}}")
        tag = p.get("tag")
        if tag is not None and (not isinstance(tag, str) or "{version}" not in tag):
            raise ConfigError(f"{where}: tag must contain {{version}}")
        shipped = p.get("shipped", [])
        if not isinstance(shipped, list) or not all(isinstance(s, str) and s for s in shipped):
            raise ConfigError(f"{where}: shipped must be a list of path patterns")
        versions = p.get("versions")
        if not isinstance(versions, list) or not versions:
            raise ConfigError(f"{where}: versions must list at least one version field")
        fields = []
        for m, v in enumerate(versions):
            vw = f"{where}.versions[{m}]"
            if not isinstance(v, dict) or not isinstance(v.get("file"), str):
                raise ConfigError(f"{vw} needs a file")
            if set(v) == {"file", "key"}:
                fields.append({"file": v["file"], "key": key_path(v["key"], vw)})
            elif set(v) == {"file", "map"} and isinstance(v["map"], dict) and set(v["map"]) == {"file", "key"}:
                fields.append({"file": v["file"], "map": {"file": v["map"]["file"],
                                                         "key": key_path(v["map"]["key"], vw)}})
            else:
                raise ConfigError(f"{vw} takes file plus key, or file plus map: {{file, key}}")
        if "key" not in fields[0]:
            raise ConfigError(f"{where}: the first version entry must be a key, not a map")
        out.append({"name": p.get("name") or p["changes"], "changes": p["changes"].rstrip("/"),
                    "changelog": p["changelog"], "heading": heading, "versions": fields,
                    "shipped": shipped, "tag": tag})
    return out


def key_path(key, where):
    path = [key] if isinstance(key, str) else key
    if not isinstance(path, list) or not path or not all(isinstance(k, (str, int)) for k in path):
        raise ConfigError(f"{where}: key must be a name or a list of names and indexes")
    return tuple(path)


# --- JSON fields, edited in place so the file's own formatting stays ------------------------------

class _Scan:
    """Walks valid JSON text to find where a string value sits, without reformatting anything."""

    def __init__(self, text):
        self.t, self.i = text, 0

    def ws(self):
        while self.i < len(self.t) and self.t[self.i] in " \t\r\n":
            self.i += 1

    def string(self):
        start, i = self.i, self.i + 1
        while self.t[i] != '"':
            i += 2 if self.t[i] == "\\" else 1
        self.i = i + 1
        return start, self.i

    def value(self, path):
        """Parse one value. path is None (not looking), () (this is it) or the rest of the path."""
        self.ws()
        c, found = self.t[self.i], None
        if c in "{[":
            close, n = ("}" if c == "{" else "]"), 0
            self.i += 1
            self.ws()
            while self.t[self.i] != close:
                if c == "{":
                    ks, ke = self.string()
                    key = json.loads(self.t[ks:ke])
                    self.ws()
                    self.i += 1  # the colon
                else:
                    key, n = n, n + 1
                hit = self.value(path[1:] if path and path[0] == key else None)
                found = found or hit
                self.ws()
                if self.t[self.i] == ",":
                    self.i += 1
                    self.ws()
            self.i += 1
            return found
        if c == '"':
            span = self.string()
            return span if path == () else None
        self.i = SCALAR.match(self.t, self.i).end()
        return None


def json_value(text, path):
    data = json.loads(text)
    for k in path:
        data = data[k]
    return data


def get_field(text, path, where):
    try:
        value = json_value(text, path)
    except ValueError as e:
        raise ReleaseError(f"{where}: not valid JSON ({e})")
    except (KeyError, IndexError, TypeError):
        raise ReleaseError(f"{where}: has no {'.'.join(map(str, path))}")
    if not isinstance(value, str):
        raise ReleaseError(f"{where}: {'.'.join(map(str, path))} is not a string")
    return value


def set_field(text, path, new, where):
    get_field(text, path, where)
    start, end = _Scan(text).value(tuple(path))
    return text[:start] + json.dumps(new) + text[end:]


def add_map_entry(text, key, value, where):
    try:
        data = json.loads(text)
    except ValueError as e:
        raise ReleaseError(f"{where}: not valid JSON ({e})")
    if not isinstance(data, dict):
        raise ReleaseError(f"{where}: expected a JSON object")
    if key in data:
        raise ReleaseError(f"{where}: already lists {key}; that version was released")
    entry = f"{json.dumps(key)}: {json.dumps(value)}"
    close = text.rstrip().rfind("}")
    if not data:
        return "{\n  " + entry + "\n}" + text[close + 1:]
    m = re.search(r'^([ \t]+)"', text, re.M)
    indent = m.group(1) if m else "  "
    last = len(text[:close].rstrip())
    return text[:last] + ",\n" + indent + entry + text[last:]


# --- fragments and changelog ----------------------------------------------------------------------

def fragment_files(root, pkg):
    folder = root / pkg["changes"]
    if not folder.is_dir():
        return []
    return sorted(p for p in folder.iterdir()
                  if p.is_file() and p.name != "README.md" and not p.name.startswith("."))


def read_fragment(path, rel):
    if path.suffix != ".md":
        raise ReleaseError(f"{rel}: fragments are .md files")
    m = FRONT.match(path.read_text(encoding="utf-8"))
    if not m:
        raise ReleaseError(f"{rel}: must start with front matter: a '---' line, 'bump: patch|minor|major', "
                           "a '---' line, then the changelog lines")
    fields = {}
    for line in m.group(1).splitlines():
        if not line.strip():
            continue
        k, sep, v = line.partition(":")
        if not sep:
            raise ReleaseError(f"{rel}: front matter line {line!r} is not 'key: value'")
        fields[k.strip()] = v.strip().strip("\"'")
    if set(fields) != {"bump"}:
        raise ReleaseError(f"{rel}: front matter takes only 'bump' (found {sorted(fields) or 'nothing'})")
    if fields["bump"] not in BUMPS:
        raise ReleaseError(f"{rel}: bump is {fields['bump']!r}; use patch, minor or major")
    body = m.group(2).strip()
    if not body:
        raise ReleaseError(f"{rel}: has no changelog lines under the front matter")
    return fields["bump"], body


def heading_re(pkg):
    prefix = pkg["heading"].split("{version}")[0]
    return re.compile("^" + re.escape(prefix) + r"(\d+\.\d+\.\d+)(?![\w.])", re.M)


def same_level_re(pkg):
    """Any heading at the level of the version headings ("## " for "## {version}")."""
    prefix = pkg["heading"].split("{version}")[0]
    level = re.match(r"#+[ \t]", prefix)
    if not level:
        return re.compile(r"(?!)")  # a heading format that isn't a Markdown heading: never matches
    return re.compile("^" + re.escape(level.group(0)) + r"\S.*", re.M)


def headings(text, pkg):
    return set(heading_re(pkg).findall(text))


def bumped(version, kind):
    major, minor, patch = map(int, version.split("."))
    if kind == "major":
        return f"{major + 1}.0.0"
    if kind == "minor":
        return f"{major}.{minor + 1}.0"
    return f"{major}.{minor}.{patch + 1}"


def entry_text(pkg, version, frags, today):
    order = sorted(frags, key=lambda f: (-BUMPS.index(f[0]), f[2]))
    body = ""
    for _, text, _ in order:
        if body:
            body += "\n" if text.startswith(("- ", "* ")) else "\n\n"
        body += text
    head = pkg["heading"].replace("{version}", version).replace("{date}", today)
    return f"{head}\n{body}\n\n"


# --- the release ------------------------------------------------------------------------------------

def tag_exists(root, name):
    return sc.git(root, "rev-parse", "--verify", "--quiet", f"refs/tags/{name}") is not None


def prepare(root, pkgs, today):
    """Work out every release and the new text of every file it touches; write nothing."""
    writes, deletes, released = {}, [], []

    def current(rel):
        if rel in writes:
            return writes[rel]
        try:
            return (root / rel).read_text(encoding="utf-8")
        except FileNotFoundError:
            raise ReleaseError(f"{rel}: not found (named in {CONFIG})")

    for pkg in pkgs:
        files = fragment_files(root, pkg)
        if not files:
            continue
        frags = [(*read_fragment(f, f.relative_to(root).as_posix()), f.name) for f in files]
        keyed = [v for v in pkg["versions"] if "key" in v]
        old = get_field(current(keyed[0]["file"]), keyed[0]["key"], keyed[0]["file"])
        if not SEMVER.fullmatch(old):
            raise ReleaseError(f"{keyed[0]['file']}: version {old!r} is not x.y.z")
        for v in keyed[1:]:
            other = get_field(current(v["file"]), v["key"], v["file"])
            if other != old:
                raise ReleaseError(f"{v['file']}: version {other} disagrees with {keyed[0]['file']} ({old})")
        kind = max((f[0] for f in frags), key=BUMPS.index)
        new = bumped(old, kind)
        tag = pkg["tag"].replace("{version}", new) if pkg["tag"] else None
        log = current(pkg["changelog"])
        if new in headings(log, pkg):
            raise ReleaseError(f"{pkg['changelog']}: already has a heading for {new}; it was released")
        if tag and tag_exists(root, tag):
            raise ReleaseError(f"tag {tag} already exists; {pkg['name']} {new} was released")
        for v in pkg["versions"]:
            if "key" in v:
                writes[v["file"]] = set_field(current(v["file"]), v["key"], new, v["file"])
            else:
                value = get_field(current(v["map"]["file"]), v["map"]["key"], v["map"]["file"])
                writes[v["file"]] = add_map_entry(current(v["file"]), new, value, v["file"])
        entry = entry_text(pkg, new, frags, today)
        # above the newest version entry; in a changelog with none yet, above its first entry at
        # the heading's level (older entries headed by dates or titles), else at the end
        m = heading_re(pkg).search(log) or same_level_re(pkg).search(log)
        if m:
            log = log[:m.start()] + entry + log[m.start():]
        else:
            log = log.rstrip("\n") + ("\n\n" if log.strip() else "") + entry.rstrip("\n") + "\n"
        writes[pkg["changelog"]] = log
        deletes += [f.relative_to(root).as_posix() for f in files]
        released.append({"name": pkg["name"], "old": old, "new": new, "bump": kind, "tag": tag,
                         "fragments": [f[2] for f in frags]})
    return released, writes, deletes


def apply(root, pkgs, today, write=True):
    released, writes, deletes = prepare(root, pkgs, today)
    if write:
        for rel, text in writes.items():
            with open(root / rel, "w", encoding="utf-8", newline="") as fh:
                fh.write(text)
        for rel in deletes:
            (root / rel).unlink()
    return released, sorted(set(writes) | set(deletes))


def describe(released):
    return ", ".join(f"{r['name']} {r['new']}" for r in released)


def today_utc():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")


def git_ok(root, *args):
    r = subprocess.run(["git", *args], cwd=root, capture_output=True, text=True, env=sc.clean_env())
    if r.returncode:
        raise ReleaseError(f"git {' '.join(args)} failed: {(r.stderr or r.stdout).strip()}")
    return r.stdout


def publish(root, remote, branch, check, dry_run=False, attempts=3):
    if (sc.git(root, "status", "--porcelain", "--untracked-files=no") or "").strip():
        raise ReleaseError("the working tree has uncommitted changes; publish resets it, so run it in a "
                           "clean checkout (the release job)")
    tracking = f"refs/remotes/{remote}/{branch}"
    for attempt in range(1, attempts + 1):
        git_ok(root, "fetch", "--quiet", "--tags", remote, f"+refs/heads/{branch}:{tracking}")
        git_ok(root, "checkout", "--quiet", "-B", branch, tracking)
        git_ok(root, "reset", "--quiet", "--hard", tracking)
        released, touched = apply(root, load_config(root / CONFIG), today_utc())
        if not released:
            print("release: no change fragments; nothing to release")
            return 0
        print(f"release: {describe(released)}")
        for r in released:
            print(f"  {r['name']}: {r['old']} -> {r['new']} ({r['bump']}; {', '.join(r['fragments'])})")
        cmd = sc.expand(check)
        print(f"\n$ {cmd}", flush=True)
        if subprocess.run(cmd, shell=True, cwd=root, env=sc.clean_env()).returncode:
            git_ok(root, "reset", "--quiet", "--hard", tracking)
            print("release: the check failed; nothing was committed or pushed", file=sys.stderr)
            return 1
        subject = f"release: {describe(released)}"
        body = "\n".join(f"{r['name']} {r['old']} -> {r['new']}: {', '.join(r['fragments'])}" for r in released)
        git_ok(root, "add", "-A", "--", *touched)
        git_ok(root, "commit", "--quiet", "-m", subject, "-m", body)
        tags = [r["tag"] for r in released if r["tag"]]
        for t in tags:
            git_ok(root, "tag", "-a", t, "-m", f"{subject.split(': ', 1)[1]}")
        refs = [f"HEAD:refs/heads/{branch}"] + [f"refs/tags/{t}" for t in tags]
        if dry_run:
            print(f"release: dry run; would push {' '.join(refs)} to {remote}")
            return 0
        r = subprocess.run(["git", "push", "--atomic", remote, *refs], cwd=root,
                           capture_output=True, text=True, env=sc.clean_env())
        if r.returncode == 0:
            print(f"release: pushed {subject}" + (f" and tags {' '.join(tags)}" if tags else ""))
            return 0
        for t in tags:
            sc.git(root, "tag", "-d", t)
        print(f"release: push rejected (attempt {attempt} of {attempts}): {r.stderr.strip()}", file=sys.stderr)
    print("release: gave up; the branch kept moving or the push is refused", file=sys.stderr)
    return 1


# --- the PR gate --------------------------------------------------------------------------------------

def show(root, rev, rel):
    return sc.git(root, "show", f"{rev}:{rel}")


def check(root, pkgs, base):
    errors = []
    for pkg in pkgs:
        for f in fragment_files(root, pkg):
            try:
                read_fragment(f, f.relative_to(root).as_posix())
            except ReleaseError as e:
                errors.append(str(e))
    files = sc.changed_files(root, base) if base else None
    if files is None:
        note = "no base to compare with" if not base else f"base {base[:10]} is unusable"
        print(f"release check: {note}; checked fragment format only")
    else:
        head_files = set((sc.git(root, "ls-tree", "-r", "--name-only", "HEAD") or "").splitlines())
        for pkg in pkgs:
            errors += version_edits(root, pkg, base, files)
            shipped = [f for f in files if sc.matches(f, pkg["shipped"])]
            frags = [f for f in files if f.startswith(pkg["changes"] + "/") and f in head_files
                     and Path(f).name != "README.md" and not Path(f).name.startswith(".")]
            if shipped and not frags:
                errors.append(f"{shipped[0]} ships in {pkg['name']}, but the branch adds no fragment: add "
                              f"{pkg['changes']}/<branch-or-slug>.md with 'bump: patch|minor|major' front "
                              "matter and the user-facing lines (the release picks the version)")
    for e in errors:
        print(f"release check: {e}", file=sys.stderr)
    if errors:
        return 1
    print("release check: passed")
    return 0


def version_edits(root, pkg, base, files):
    errors, hint = [], ("PRs never edit versions; the release writes them. If this came from merging the "
                        "default branch, fetch it first so the merge base is current.")
    for v in pkg["versions"]:
        if v["file"] not in files:
            continue
        old, new = show(root, base, v["file"]), show(root, "HEAD", v["file"])
        if old is None or new is None:
            continue
        try:
            if "key" in v:
                changed = json_value(old, v["key"]) != json_value(new, v["key"])
            else:
                changed = bool(set(json.loads(new)) - set(json.loads(old)))
        except (ValueError, KeyError, IndexError, TypeError):
            changed = False  # a broken or reshaped file is the project's own tests' job
        if changed:
            errors.append(f"{v['file']}: the version changed. {hint}")
    if pkg["changelog"] in files:
        old, new = show(root, base, pkg["changelog"]), show(root, "HEAD", pkg["changelog"])
        if old is not None and new is not None:
            if headings(old, pkg) != headings(new, pkg):
                errors.append(f"{pkg['changelog']}: a version heading changed. Changelog lines go in a "
                              f"{pkg['changes']}/ fragment; the release writes the heading. {hint}")
            else:  # an entry headed some other way (a date, a title) would stay above every later release
                level = same_level_re(pkg)
                was = {m.group(0) for m in level.finditer(old)}
                added = [m.group(0) for m in level.finditer(new) if m.group(0) not in was]
                if added:
                    errors.append(f"{pkg['changelog']}: adds the heading {added[0]!r}. Changelog lines go in a "
                                  f"{pkg['changes']}/ fragment; the release writes the heading.")
    return errors


# --- command line -------------------------------------------------------------------------------------

def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("check", help="the PR gate")
    c.add_argument("--base", help="compare with this ref (default: $SCOPED_CHECK_BASE, then the merge base)")
    sub.add_parser("plan", help="print what a release would do now")
    sub.add_parser("apply", help="write the release into the working tree (no git)")
    p = sub.add_parser("publish", help="the release job")
    p.add_argument("--branch", required=True, help="the default branch to release from and push to")
    p.add_argument("--check", required=True, help="the full check to run before committing")
    p.add_argument("--remote", default="origin")
    p.add_argument("--dry-run", action="store_true", help="commit and tag locally, push nothing")
    args = ap.parse_args(argv)

    top = sc.git(Path.cwd(), "rev-parse", "--show-toplevel")
    if not top:
        print("release: not inside a git repo", file=sys.stderr)
        return 2
    root = Path(top.strip())
    try:
        pkgs = load_config(root / CONFIG)
        if args.cmd == "check":
            base = args.base or os.environ.get("SCOPED_CHECK_BASE") or sc.default_base(root)
            if base:
                resolved = sc.git(root, "rev-parse", "--verify", "--quiet", base + "^{commit}")
                base = resolved.strip() if resolved else base
            return check(root, pkgs, base)
        if args.cmd == "publish":
            return publish(root, args.remote, args.branch, args.check, args.dry_run)
        released, _ = apply(root, pkgs, today_utc(), write=args.cmd == "apply")
        if not released:
            print("release: no change fragments; nothing to release")
        for r in released:
            print(f"{r['name']}: {r['old']} -> {r['new']} ({r['bump']}; {', '.join(r['fragments'])})"
                  + (f", tag {r['tag']}" if r["tag"] else ""))
        return 0
    except ConfigError as e:
        print(f"release: {e}", file=sys.stderr)
        return 2
    except ReleaseError as e:
        print(f"release: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
