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
            {"file": "server/server.mjs", "regex": "^export const VERSION = \\"(\\\\d+\\\\.\\\\d+\\\\.\\\\d+)\\";\\\\r?$"},
            {"file": "versions.json", "map": {"file": "manifest.json", "key": "minAppVersion"}}
          ],
          "shipped": ["src/**", "styles.css", "manifest.json"],   changes here need a fragment
          "build": {"command": "npm run build", "outputs": ["main.js", "dist/server.mjs"]},   optional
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

A "regex" entry is a version in a text file (source code, TOML, YAML). The pattern has exactly one
capture group around the x.y.z and matches exactly one place in the file; it runs per line (^ and $
match at line ends, so a CRLF file needs \r? before the $). The release replaces only the group, so
the rest of the file stays byte for byte. Any entry but a map can be the first, the source of truth.

"build" is for outputs that carry the version (a bundle, a server file). After the versions are
written and before the full check, the release runs the command from the repo root (the job installs
dependencies first), then commits the outputs (files or folders; each must exist afterwards, even
when git ignores it) in the release commit. They are derived files: changing them in a PR needs no
fragment, and the gate never counts them as version edits.

Commands:
  check [--base REF]   the PR gate: every fragment is well formed; between the base and HEAD no
                       version field (a text one counts by its captured value), map entry or changelog
                       version heading changed; a change to a shipped path came with a fragment (build
                       outputs aside). The base defaults to $SCOPED_CHECK_BASE
                       (scoped_check.py sets it), then the merge base with the default branch.
  plan                 print what a release would do now, change nothing.
  apply                write the versions, fold the fragments into the changelog under the new
                       heading and delete them. No git.
  publish --branch B --check CMD [--remote origin] [--via-pr] [--dry-run]
                       the release job: reset to the remote branch, apply, build, run CMD (the full
                       check), commit "release: ...", tag, and push the commit and tags atomically. Does
                       nothing when there are no fragments. When the branch moved during the check, the
                       tags stay on the commit that was checked and that commit is merged into the new
                       tip (the tip is the first parent), so no second check runs and what merged
                       meanwhile waits for the next release. Only a merge conflict, or a change to
                       .github/workflows/ (GitHub refuses the tag then), starts over from the new tip,
                       up to 3 times, and so does a tip that rebuilt a build output. A push refused
                       while the branch didn't move stops the release. HEAD is left at the released
                       commit: build from it. Refuses a
                       version whose tag or changelog heading already exists, so a version is never
                       released twice.
                       --via-pr lands the release commit through a pull request the job opens and
                       merges itself (GitHub, with $GITHUB_TOKEN and $GITHUB_REPOSITORY), then pushes
                       the tags. A branch that moved meanwhile is handled as above: the PR merges into
                       the new tip unless the two conflict or the tip changed a workflow, and then the
                       PR is closed and the release starts over. The tags follow the merge, so every run first pushes any tag missing for a
                       version the changelog already holds. Use it when something that installs the project only notices a
                       merged PR, not a direct push: the claude.ai account marketplace synced on PR
                       merges but not on the bot's push. The repo must let Actions create pull
                       requests (Settings, Actions, General, Workflow permissions).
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
import time
import urllib.error
import urllib.request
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
        unknown = set(p) - {"name", "changes", "changelog", "heading", "versions", "shipped", "tag", "build"}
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
            elif set(v) == {"file", "regex"}:
                fields.append({"file": v["file"], "regex": compile_version_regex(v["regex"], vw)})
            elif set(v) == {"file", "map"} and isinstance(v["map"], dict) and set(v["map"]) == {"file", "key"}:
                fields.append({"file": v["file"], "map": {"file": v["map"]["file"],
                                                         "key": key_path(v["map"]["key"], vw)}})
            else:
                raise ConfigError(f"{vw} takes file plus key, file plus regex, or file plus map: {{file, key}}")
        if "map" in fields[0]:
            raise ConfigError(f"{where}: the first version entry must be a key or a regex, not a map")
        build = load_build(p.get("build"), where)
        out.append({"name": p.get("name") or p["changes"], "changes": p["changes"].rstrip("/"),
                    "changelog": p["changelog"], "heading": heading, "versions": fields,
                    "shipped": shipped, "tag": tag, "build": build})
    return out


def compile_version_regex(pattern, where):
    if not isinstance(pattern, str) or not pattern:
        raise ConfigError(f"{where}: regex must be a pattern string")
    try:
        rx = re.compile(pattern, re.M)
    except re.error as e:
        raise ConfigError(f"{where}: regex does not compile ({e})")
    if rx.groups != 1:
        raise ConfigError(f"{where}: regex needs exactly one capture group, around the x.y.z "
                          f"(it has {rx.groups})")
    return rx


def load_build(build, where):
    if build is None:
        return None
    if not isinstance(build, dict) or set(build) != {"command", "outputs"}:
        raise ConfigError(f"{where}: build takes command and outputs")
    cmd, outs = build["command"], build["outputs"]
    if not isinstance(cmd, str) or not cmd.strip():
        raise ConfigError(f"{where}: build.command must be a command line")
    if not isinstance(outs, list) or not outs or not all(isinstance(o, str) and o for o in outs):
        raise ConfigError(f"{where}: build.outputs must list at least one file or folder the build writes")
    clean = []
    for o in outs:
        parts = Path(o.replace("\\", "/")).parts
        if Path(o).is_absolute() or ".." in parts or o.startswith("/"):
            raise ConfigError(f"{where}: build output {o!r} must be a path inside the repo")
        clean.append("/".join(x for x in parts if x != "."))
    return {"command": cmd, "outputs": clean}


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


# --- text fields: one capture group in a file, replaced in place ----------------------------------------

def text_matches(text, rx, where):
    found = list(rx.finditer(text))
    if len(found) != 1:
        raise ReleaseError(f"{where}: the version pattern matches {len(found)} places; it must match "
                           "exactly one (check the pattern in release.json)")
    return found[0]


def read_version(v, text):
    """The version a field holds now."""
    if "regex" in v:
        return text_matches(text, v["regex"], v["file"]).group(1)
    return get_field(text, v["key"], v["file"])


def write_version(v, text, new):
    if "regex" in v:
        m = text_matches(text, v["regex"], v["file"])
        return text[:m.start(1)] + new + text[m.end(1):]
    return set_field(text, v["key"], new, v["file"])


def peek_version(v, text):
    """The version for the PR gate: None when the file doesn't hold one (the project's own tests judge that)."""
    try:
        if "regex" in v:
            found = list(v["regex"].finditer(text))
            return found[0].group(1) if len(found) == 1 else None
        return json_value(text, v["key"])
    except (ValueError, KeyError, IndexError, TypeError):
        return None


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
            with open(root / rel, encoding="utf-8", newline="") as fh:  # keep CRLF files as they are
                return fh.read()
        except FileNotFoundError:
            raise ReleaseError(f"{rel}: not found (named in {CONFIG})")

    for pkg in pkgs:
        files = fragment_files(root, pkg)
        if not files:
            continue
        frags = [(*read_fragment(f, f.relative_to(root).as_posix()), f.name) for f in files]
        keyed = [v for v in pkg["versions"] if "map" not in v]
        old = read_version(keyed[0], current(keyed[0]["file"]))
        if not SEMVER.fullmatch(old):
            raise ReleaseError(f"{keyed[0]['file']}: version {old!r} is not x.y.z")
        for v in keyed[1:]:
            other = read_version(v, current(v["file"]))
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
            if "map" not in v:
                writes[v["file"]] = write_version(v, current(v["file"]), new)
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
                         "fragments": [f[2] for f in frags], "build": pkg["build"]})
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


class GitHub:
    """The few GitHub REST calls --via-pr needs. Stdlib only; the token comes from the release job."""

    def __init__(self, token, repo, api="https://api.github.com", wait=2.0):
        self.token, self.repo, self.api, self.wait = token, repo, api.rstrip("/"), wait

    @classmethod
    def from_env(cls):
        token, repo = os.environ.get("GITHUB_TOKEN"), os.environ.get("GITHUB_REPOSITORY")
        if not token or not repo:
            raise ReleaseError("--via-pr needs GITHUB_TOKEN and GITHUB_REPOSITORY (set them in the release job)")
        return cls(token, repo, os.environ.get("GITHUB_API_URL", "https://api.github.com"))

    def call(self, method, path, body=None):
        req = urllib.request.Request(
            f"{self.api}/repos/{self.repo}{path}", method=method,
            data=json.dumps(body).encode() if body is not None else None,
            headers={"Authorization": f"Bearer {self.token}", "Accept": "application/vnd.github+json",
                     "X-GitHub-Api-Version": "2022-11-28", "Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                text = r.read().decode()
                return r.status, json.loads(text) if text else {}
        except urllib.error.HTTPError as e:
            text = e.read().decode(errors="replace")
            try:
                return e.code, json.loads(text)
            except ValueError:
                return e.code, {"message": text}

    def land(self, head, base, title, body, sha, base_ok):
        """Open a PR from head into base and merge it at sha, while base_ok(the base's current sha) holds.

        base_ok says whether the checked commit may still be merged into where base points now (it moved
        during the check, or not). True when merged; the PR is closed if not, so the caller can start over.
        """
        code, pr = self.call("POST", "/pulls", {"title": title, "head": head, "base": base, "body": body})
        if code != 201:
            msg = pr.get("message", "")
            if "not permitted to create" in msg or code == 403:
                msg += " (turn on Settings, Actions, General, 'Allow GitHub Actions to create and approve pull requests')"
            raise ReleaseError(f"opening the release PR failed ({code}): {msg} {pr.get('errors', '')}".strip())
        number = pr["number"]
        print(f"release: opened PR #{number}")
        for _ in range(5):  # GitHub works out mergeability after the PR opens
            code, ref = self.call("GET", f"/git/ref/heads/{base}")
            if code != 200 or not base_ok(ref.get("object", {}).get("sha")):
                print(f"release: closing PR #{number}", file=sys.stderr)
                self.call("PATCH", f"/pulls/{number}", {"state": "closed"})
                return False
            code, out = self.call("PUT", f"/pulls/{number}/merge",
                                  {"merge_method": "merge", "sha": sha, "commit_title": f"{title} (#{number})"})
            if code == 200 and out.get("merged"):
                print(f"release: merged PR #{number}")
                return True
            if code == 405 and "not allowed" in out.get("message", ""):
                self.call("PATCH", f"/pulls/{number}", {"state": "closed"})
                raise ReleaseError(f"GitHub refused the merge: {out['message']} (--via-pr needs merge commits "
                                   "allowed in Settings, General, Pull Requests)")
            if code != 405:
                break
            time.sleep(self.wait)
        print(f"release: merging PR #{number} failed ({code}): {out.get('message', '')}", file=sys.stderr)
        self.call("PATCH", f"/pulls/{number}", {"state": "closed"})
        return False

    def delete_branch(self, name):
        self.call("DELETE", f"/git/refs/heads/{name}")


LANDED, CONFLICT = "landed", "conflict"


def merge_tree(root, tip, release, outputs=()):
    """Whether the checked release commit can be merged into tip unchanged: (tree, None) or (None, why).

    outputs: the released packages' build outputs. A tip that rebuilt one would leave a text merge of two
    builds on the branch, a file nothing built, so that starts over too."""
    if sc.git(root, "diff", "--quiet", release, tip, "--", ".github/workflows") is None:
        # GitHub refuses a workflow token's push of a tag whose workflow files differ from the branch's
        return None, "changed a workflow file, so GitHub would refuse this release's tag"
    if outputs and sc.git(root, "diff", "--quiet", f"{release}^1", tip, "--", *outputs) is None:
        return None, "rebuilt a file this release builds"
    m = subprocess.run(["git", "merge-tree", "--write-tree", "--name-only", "--no-messages", tip, release], cwd=root,
                       capture_output=True, text=True, env=sc.clean_env())
    if m.returncode == 1:
        paths = [line for line in m.stdout.splitlines()[1:] if line.strip()]
        return None, "changed what this release changed:\n" + "\n".join(paths)
    if m.returncode:  # git before 2.38 has no --write-tree: start over, as releases always did
        return None, f"could not be merged here (git merge-tree: {(m.stderr or m.stdout).strip()})"
    return m.stdout.split()[0], None


def may_merge(root, remote, branch, release, checked_base, tip, outputs=()):
    """For --via-pr: True when the release commit may be merged into the branch's tip as it is now."""
    if tip == checked_base:
        return True
    if not tip:
        return False
    git_ok(root, "fetch", "--quiet", "--no-tags", remote, f"+refs/heads/{branch}:refs/remotes/{remote}/{branch}")
    _, why = merge_tree(root, tip, release, outputs)
    if why:
        print(f"release: {branch} {why}", file=sys.stderr)
        return False
    print(f"release: {branch} moved to {tip[:10]} during the check; merging the checked commit into it")
    return True


def remote_tags(root, remote, tags):
    """The commits these tags name on the remote, {tag: sha}, for those it has."""
    if not tags:
        return {}
    out = git_ok(root, "ls-remote", "--tags", remote, *[f"refs/tags/{t}{end}" for t in tags for end in ("", "^{}")])
    found = {}
    for line in out.splitlines():
        sha, ref = line.split("\t")
        name = ref[len("refs/tags/"):]
        if name.endswith("^{}"):  # the commit an annotated tag names, listed after the tag object
            found[name[:-3]] = sha
        else:
            found.setdefault(name, sha)
    return found


def land(root, remote, branch, tags, subject, outputs=(), tries=10, stuck_tries=3, pause=5):
    """Push the release commit at HEAD and its tags in one atomic push: all of it lands, or none.

    If the branch moved, the push is a merge of HEAD into the new tip instead, made without touching
    the working tree. The tags always name HEAD, the commit that was checked. LANDED, or CONFLICT
    when the release has to start over from the new tip. A push refused while the branch didn't move
    (protection, a hook) raises after stuck_tries: starting over would only be refused again."""
    release, tracking = git_ok(root, "rev-parse", "HEAD").strip(), f"refs/remotes/{remote}/{branch}"
    commit, stuck = release, 0
    for _ in range(tries):
        r = subprocess.run(["git", "push", "--atomic", remote, f"{commit}:refs/heads/{branch}",
                            *[f"refs/tags/{t}" for t in tags]], cwd=root, capture_output=True, text=True,
                           env=sc.clean_env())
        if r.returncode == 0:
            return LANDED
        why = r.stderr.strip()
        git_ok(root, "fetch", "--quiet", "--no-tags", remote, f"+refs/heads/{branch}:{tracking}")
        tip = git_ok(root, "rev-parse", tracking).strip()
        there = remote_tags(root, remote, tags)
        if sc.git(root, "merge-base", "--is-ancestor", release, tip) is not None and \
                all(there.get(t) == release for t in tags):
            return LANDED  # the push landed and only its answer was lost
        if there:
            raise ReleaseError(f"{', '.join(sorted(there))} was released by something else meanwhile; nothing was pushed")
        if sc.git(root, "merge-base", "--is-ancestor", tip, commit) is not None:
            stuck += 1  # the branch didn't move, so the push failed for some other reason
            if stuck >= stuck_tries:
                raise ReleaseError(f"the push is refused: {why}")
            time.sleep(pause)
            continue
        tree, conflict = merge_tree(root, tip, release, outputs)
        if conflict:
            print(f"release: {branch} {conflict}", file=sys.stderr)
            return CONFLICT
        commit = git_ok(root, "commit-tree", tree, "-p", tip, "-p", release,
                        "-m", f"Merge {subject.replace(': ', ' ', 1)} into {branch}",
                        "-m", f"{branch} moved during the release's check; {release[:10]} is what was checked and tagged.").strip()
        print(f"release: {branch} moved to {tip[:10]} during the check; merging the checked commit into it")
    raise ReleaseError(f"{branch} moved before each of {tries} pushes; nothing was pushed")


def missing_tags(root, pkgs):
    """Tags for each package's current version that should exist and don't: the version is released
    (its changelog heading is there) but a run died between landing the release and pushing the tag.
    Each comes with the commit that set that version in its source file, which must be a release commit."""
    out = []
    for pkg in pkgs:
        if not pkg["tag"]:
            continue
        src = next(v for v in pkg["versions"] if "map" not in v)
        try:
            version = read_version(src, (root / src["file"]).read_text(encoding="utf-8"))
            log = (root / pkg["changelog"]).read_text(encoding="utf-8")
        except (OSError, ReleaseError):
            continue
        tag = pkg["tag"].replace("{version}", version)
        if version not in headings(log, pkg) or tag_exists(root, tag):
            continue
        # The commit that changed how often the version string appears: the one that set it, not a later
        # edit to another field of the same file.
        found = (sc.git(root, "log", "-1", "--format=%H %s", f"-S{json.dumps(version) if 'key' in src else version}", "--", src["file"]) or "").strip()
        commit, _, subject = found.partition(" ")
        # Only a version this flow released: a version set by hand before the move keeps its old tags.
        if commit and subject.startswith("release: "):
            out.append((tag, commit))
    return out


def run_build(root, release):
    """Run a released package's build and make sure every output exists. True when it did."""
    build = release["build"]
    print(f"\n$ {build['command']}   (builds {release['name']} {release['new']})", flush=True)
    if subprocess.run(build["command"], shell=True, cwd=root, env=sc.clean_env()).returncode:
        return False
    missing = [o for o in build["outputs"] if not (root / o).exists()]
    if missing:
        print(f"release: the build did not write {', '.join(missing)}", file=sys.stderr)
    return not missing


def publish(root, remote, branch, check, dry_run=False, attempts=3, github=None):
    """github: a GitHub (or a stand-in with land and delete_branch) to land the release as a merged PR."""
    if (sc.git(root, "status", "--porcelain", "--untracked-files=no") or "").strip():
        raise ReleaseError("the working tree has uncommitted changes; publish resets it, so run it in a "
                           "clean checkout (the release job)")
    tracking = f"refs/remotes/{remote}/{branch}"
    for attempt in range(1, attempts + 1):
        git_ok(root, "fetch", "--quiet", "--tags", remote, f"+refs/heads/{branch}:{tracking}")
        git_ok(root, "checkout", "--quiet", "-B", branch, tracking)
        git_ok(root, "reset", "--quiet", "--hard", tracking)
        pkgs = load_config(root / CONFIG)
        for tag, commit in missing_tags(root, pkgs):
            if dry_run:
                print(f"release: dry run; would push missing tag {tag} at {commit[:10]}")
                continue
            git_ok(root, "tag", "-a", tag, commit, "-m", f"{tag} (pushed late; the release run stopped before it)")
            git_ok(root, "push", "--quiet", remote, f"refs/tags/{tag}")
            print(f"release: pushed missing tag {tag} at {commit[:10]}")
        released, touched = apply(root, pkgs, today_utc())
        if not released:
            print("release: no change fragments; nothing to release")
            return 0
        print(f"release: {describe(released)}")
        for r in released:
            print(f"  {r['name']}: {r['old']} -> {r['new']} ({r['bump']}; {', '.join(r['fragments'])})")
        outputs = []
        for r in released:
            if r["build"] and not run_build(root, r):
                git_ok(root, "reset", "--quiet", "--hard", tracking)
                print(f"release: the {r['name']} build failed; nothing was committed or pushed", file=sys.stderr)
                return 1
            outputs += r["build"]["outputs"] if r["build"] else []
        cmd = sc.expand(check)
        print(f"\n$ {cmd}", flush=True)
        if subprocess.run(cmd, shell=True, cwd=root, env=sc.clean_env()).returncode:
            git_ok(root, "reset", "--quiet", "--hard", tracking)
            print("release: the check failed; nothing was committed or pushed", file=sys.stderr)
            return 1
        subject = f"release: {describe(released)}"
        body = "\n".join(f"{r['name']} {r['old']} -> {r['new']}: {', '.join(r['fragments'])}" for r in released)
        git_ok(root, "add", "-A", "--", *touched)
        if outputs:  # -f: an output may sit in a git-ignored folder (dist/) and still ship
            git_ok(root, "add", "-A", "-f", "--", *outputs)
        git_ok(root, "commit", "--quiet", "-m", subject, "-m", body)
        tags = [r["tag"] for r in released if r["tag"]]
        for t in tags:
            git_ok(root, "tag", "-a", t, "-m", f"{subject.split(': ', 1)[1]}")
        tag_refs = [f"refs/tags/{t}" for t in tags]
        if github is None:
            refs = [f"HEAD:refs/heads/{branch}"] + tag_refs
        else:
            head = "release/" + "-".join(f"{r['name']}-{r['new']}" for r in released)
            refs = [f"+HEAD:refs/heads/{head}"]
        if dry_run:
            print(f"release: dry run; would push {' '.join(refs)} to {remote}"
                  + (f", land it as a PR into {branch}, then push {' '.join(tag_refs)}" if github else ""))
            for t in tags:  # a kept tag would make the next real run refuse this version as released
                sc.git(root, "tag", "-d", t)
            print("release: dry run; the release commit is left at HEAD to look at, the tags were not kept")
            return 0
        if github is None:
            try:
                landed = land(root, remote, branch, tags, subject, outputs)
            except ReleaseError:
                for t in tags:  # a tag kept here would make a rerun in this checkout refuse the version
                    sc.git(root, "tag", "-d", t)
                raise
            if landed == LANDED:
                print(f"release: pushed {subject}" + (f" and tags {' '.join(tags)}" if tags else ""))
                return 0
            why = "the branch changed the same lines or a workflow"
        else:
            sha = git_ok(root, "rev-parse", "HEAD").strip()
            base_sha = git_ok(root, "rev-parse", tracking).strip()
            git_ok(root, "push", "--quiet", remote, *refs)
            try:
                merged = github.land(head, branch, subject, body + "\n\nOpened and merged by the release job.",
                                     sha, lambda tip: may_merge(root, remote, branch, sha, base_sha, tip, outputs))
            finally:
                github.delete_branch(head)
            if merged:
                if tag_refs:
                    git_ok(root, "push", "--quiet", remote, *tag_refs)
                print(f"release: landed {subject}" + (f" and pushed tags {' '.join(tags)}" if tags else ""))
                return 0
            why = "the release PR didn't merge"
        for t in tags:
            sc.git(root, "tag", "-d", t)
        print(f"release: not landed, starting over from the new tip (attempt {attempt} of {attempts}): {why}",
              file=sys.stderr)
    print("release: gave up; the branch kept changing the same lines or a workflow, or the PR kept failing to merge",
          file=sys.stderr)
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
            built = (pkg["build"] or {}).get("outputs", [])
            shipped = [f for f in files if sc.matches(f, pkg["shipped"])
                       and not any(f == o or f.startswith(o.rstrip("/") + "/") for o in built)]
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
        if "map" in v:
            try:
                changed = bool(set(json.loads(new)) - set(json.loads(old)))
            except (ValueError, TypeError):
                changed = False  # a broken or reshaped file is the project's own tests' job
        else:
            was, now = peek_version(v, old), peek_version(v, new)
            # a text line edited out of its pattern counts too; a broken or reshaped JSON file is the
            # project's own tests' job
            changed = was is not None and was != now and (now is not None or "regex" in v)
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
    p.add_argument("--dry-run", action="store_true", help="commit locally to look at, keep no tags, push nothing")
    p.add_argument("--via-pr", action="store_true", help="land the release through a PR the job merges (GitHub)")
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
            github = GitHub.from_env() if args.via_pr and not args.dry_run else None
            if args.via_pr and args.dry_run:
                github = GitHub("", "")  # never called in a dry run; it only changes what is printed
            return publish(root, args.remote, args.branch, args.check, args.dry_run, github=github)
        released, _ = apply(root, pkgs, today_utc(), write=args.cmd == "apply")
        if not released:
            print("release: no change fragments; nothing to release")
        for r in released:
            print(f"{r['name']}: {r['old']} -> {r['new']} ({r['bump']}; {', '.join(r['fragments'])})"
                  + (f", tag {r['tag']}" if r["tag"] else "")
                  + (f", then builds with `{r['build']['command']}`" if r["build"] else ""))
        return 0
    except ConfigError as e:
        print(f"release: {e}", file=sys.stderr)
        return 2
    except ReleaseError as e:
        print(f"release: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
