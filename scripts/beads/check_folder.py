#!/usr/bin/env python3
"""Say whether a sync of the tracker may run on a data folder.   python3 -I check_folder.py DATA OWNER/NAME

It reads only, starts nothing and follows no link below DATA. Exit 0: it may. Exit 1: it may not, and the one line on
standard output names the file, the key and what a person does. A sync runs with a folder that is as git and bd write
it: no git repository of its own, no link below .beads, every config of the git cache as git writes it, settings and
metadata on the lists here, and one remote, the repository of the settings. What is not on a list is refused.
"""

import json
import os
import re
import stat
import sys
import unicodedata

CACHE = "git-remote-cache"
# Files of .beads that bd reads settings from, and that a sync does not run with.
NOT_READ = (".env", "redirect", "config.local.yaml", "config.json")
# The settings of config.yaml that a sync runs with, dotted; a value is a plain word or words.
PLAIN = (
    "issue-prefix actor agent.profile create.require-description hierarchy.max-depth output.title-length list.limit "
    "validation.on-create validation.on-close validation.on-sync dolt.auto-commit import.auto "
    "prime.max-memories prime.max-memory-chars prime.disabled memories.budget-chars"
).split()
# A sync takes these only when they are off.
OFF = "export.auto export.git-add backup.enabled backup.git-push dolt.auto-push".split()
SECTIONS = {key.split(".")[0] for key in [*PLAIN, *OFF, "sync.remote"] if "." in key}
NAME = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_.-]*")


class Refused(Exception):
    pass


def printable(text):
    return "".join("?" if unicodedata.category(c).startswith("C") else c for c in text)[:300]


def gone(rel):
    return Refused(f"{printable(rel)} was gone while the folder was read; a person runs the command again")


def parse(rel, text):
    """JSON with each key once: Go merges two objects of one key, and Python keeps the last."""

    def once(pairs):
        if len({key for key, _ in pairs}) != len(pairs):
            raise Refused(f"{printable(rel)} has a key twice; a person removes one")
        return dict(pairs)

    return json.loads(text, object_pairs_hook=once)


def exact(rel, entry, known):
    """Go reads a key in any case into a field, and Python reads the exact one only."""
    for key in entry if isinstance(entry, dict) else ():
        for field in known:
            if key != field and key.casefold() == field:
                raise Refused(
                    f"{printable(rel)} has the key {printable(key)}, which differs from {field} only in its case; "
                    "a person removes it"
                )


def read(data, rel, limit):
    """The text of a regular file below the data folder, or None when it is not there."""
    try:
        fd = os.open(os.path.join(data, rel), os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except FileNotFoundError:
        return None
    except OSError:
        fd = -1
    if fd >= 0:
        try:
            if stat.S_ISREG(os.fstat(fd).st_mode):
                raw = os.read(fd, limit + 1)
                if len(raw) <= limit:
                    return raw.decode("utf-8")
        except UnicodeDecodeError:
            pass
        finally:
            os.close(fd)
    raise Refused(f"{printable(rel)} is not a text file that can be read; a person puts a readable file in its place")


def git_config(data, rel, repo, cache):
    """Every line of a config of the cache is one that git writes for the repository."""
    allowed = {
        "[core]": ("\trepositoryformatversion = 0", "\tfilemode = true", "\tfilemode = false", "\tbare = true"),
        '[remote "origin"]': (
            f"\turl = ssh://git@github.com/{repo}.git",
            "\tfetch = +refs/heads/*:refs/remotes/origin/*",
        ),
    }
    try:
        text = read(data, rel, 4096)
    except Refused:
        text = ""
    if text is None:
        raise gone(rel)
    lines = text.removesuffix("\n").split("\n")
    section = ""
    for line in lines:
        if line in allowed:
            section = line
        elif line not in allowed.get(section, ()):
            key = line.split("=")[0].strip() or "an empty line"
            raise Refused(cache_reason(rel, cache, f" (at {printable(key)})"))


def cache_reason(rel, cache, at=""):
    return (
        f"{printable(rel)} is not as git writes it{at}; a person removes the folder {printable(cache)} "
        "in the data folder, and bd makes it again"
    )


def walk(data, repo):
    """Links below .beads, and every entry of each git cache."""

    def failed(error):
        rel = os.path.relpath(error.filename, data)
        # Another user of the database removes folders while this reads.
        if isinstance(error, FileNotFoundError):
            if rel in (".", ".beads"):
                raise gone(rel)
            return
        raise Refused(f"{printable(rel)} cannot be searched; a person makes it readable")

    for folder, dirs, files in os.walk(data, onerror=failed):
        for name in sorted(dirs + files):
            path = os.path.join(folder, name)
            rel = os.path.relpath(path, data)
            parts = rel.split(os.sep)
            try:
                mode = os.lstat(path).st_mode
            except FileNotFoundError:
                # A file that is gone is passed over, but not one that the answer rests on.
                if rel in (".beads", os.path.join(".beads", "metadata.json")) or (CACHE in parts and name == "config"):
                    raise gone(rel) from None
                continue
            if parts == [".beads", "embeddeddolt", CACHE]:
                raise Refused(f"{rel} is a database with the name of the git cache; a person renames it")
            link, is_dir = stat.S_ISLNK(mode), stat.S_ISDIR(mode)
            if CACHE not in parts:
                if link and parts[0] == ".beads":
                    raise Refused(f"{printable(rel)} is a link; a person puts the file or folder itself in its place")
                continue
            i = parts.index(CACHE)
            cache = os.sep.join(parts[: i + 1])
            inside = parts[i + 1 :]  # the cache's id, repo.git and what lies in it
            if link or (not inside and not is_dir) or CACHE in inside:
                raise Refused(cache_reason(rel, cache))
            if not inside or (len(inside) > 3 and inside[1] == "repo.git" and inside[2] in ("refs", "logs")):
                continue  # a branch may have any name
            if (
                (name == "repo.git" and not is_dir)
                or (not is_dir and parts[-2] in ("remotes", "branches"))
                or name in ("config.worktree", "commondir", "alternates", "http-alternates")
            ):
                raise Refused(cache_reason(rel, cache))
            if name == "config":
                git_config(data, rel, repo, cache)


def settings(data, url):
    rel = ".beads/config.yaml"
    text = read(data, rel, 64 << 10)
    if text is None:
        return
    section = ""
    # A line ends at a newline only: YAML also ends one at a carriage return and at other characters.
    for number, line in enumerate(text.split("\n"), 1):
        where = f"{rel} line {number}"
        if any(c not in "\n\t" and (unicodedata.category(c) in ("Cc", "Zl", "Zp") or c == "\ufeff") for c in line):
            raise Refused(f"{where} holds a control character or a line separator; a person removes it")
        bare = line.strip(" \t")
        if not bare or bare.startswith("#"):
            continue
        nested = line[0] in " \t"
        match = re.fullmatch(r"([A-Za-z0-9_.-]+):(?: +(.*?))? *", bare)
        if not match or (nested and not section):
            raise Refused(f"{where} is no setting that a sync reads; a person removes the line")
        key, value = match[1], match[2] or ""
        if not nested:
            section = ""
            if not value and key in SECTIONS:
                section = key
                continue
        else:
            key = f"{section}.{key}"
        quoted = len(value) > 1 and value[0] == value[-1] and value[0] in "\"'"
        word = value[1:-1] if quoted else value
        if key == "sync.remote":
            if word != url:
                raise Refused(f"{where} sets sync.remote to another address; a person sets it to {url}")
        elif key in OFF:
            if word != "false":
                raise Refused(f"{where} sets {key}; a person sets it to false")
        elif key not in PLAIN or not value or not re.fullmatch(r"[A-Za-z0-9_ .@+-]*", word):
            raise Refused(f"{where} sets {printable(key)}; a person removes the line")


def metadata(data):
    rel = ".beads/metadata.json"
    text = read(data, rel, 64 << 10)
    if text is None:
        raise Refused(f"{rel} is not there; a person moves the folder .beads away and runs: beads.sh setup")
    try:
        keys = parse(rel, text)
    except ValueError:
        keys = None
    if not isinstance(keys, dict):
        raise Refused(f"{rel} is not a JSON object; a person restores the file")
    for key, value in keys.items():
        word = value if isinstance(value, str) else None
        if key in ("database", "dolt_database"):
            want, ok = "a plain name", word == "" or (word is not None and NAME.fullmatch(word))
        elif key == "backend":
            want, ok = '"dolt"', word in ("", "dolt")
        elif key == "dolt_mode":
            want, ok = '"embedded"', word in ("", "embedded")
        elif key in ("project_id", "last_bd_version"):
            want, ok = "a text", word is not None
        elif key in ("stale_closed_issues_days", "deletions_retention_days"):
            want, ok = "a number", type(value) in (int, float)
        else:
            raise Refused(f"{rel} sets {printable(key)}; a person removes the key")
        if not ok:
            raise Refused(f"{rel} sets {key} to a value that a sync does not run with; a person sets it to {want}")


def database_configs(data):
    """A database's own config of Dolt, which can name a host, is empty or not there."""
    base = os.path.join(data, ".beads", "embeddeddolt")
    for folder, _, files in os.walk(base):
        if os.path.basename(folder) != ".dolt" or "config.json" not in files:
            continue
        rel = os.path.relpath(os.path.join(folder, "config.json"), data)
        if CACHE in rel.split(os.sep):
            continue
        text = read(data, rel, 64 << 10)
        if text is None:
            continue
        try:
            keys = parse(rel, text)
        except ValueError:
            keys = None
        if not isinstance(keys, dict):
            raise Refused(f"{printable(rel)} is not a JSON object; a person sets its content to {{}}")
        if keys:
            raise Refused(f"{printable(rel)} sets {printable(sorted(keys)[0])}; a person removes the key")


def remotes(data, url):
    """The database's own list of remotes, when it is there: origin at the repository, and no other."""
    base = os.path.join(data, ".beads", "embeddeddolt")
    try:
        databases = sorted(os.listdir(base))
    except FileNotFoundError:
        return
    for database in databases:
        rel = f".beads/embeddeddolt/{database}/.dolt/repo_state.json"
        if not os.path.isdir(os.path.join(base, database)):
            continue
        text = read(data, rel, 1 << 20)
        if text is None:
            continue
        try:
            state = parse(rel, text)
            exact(rel, state, ("head", "remotes", "backups", "branches"))
            # The names of remotes, backups and branches are the person's; only the fields of each have one spelling.
            for part, fields in (
                ("remotes", ("name", "url", "fetch_specs", "params")),
                ("backups", ("name", "url", "fetch_specs", "params")),
                ("branches", ("head", "remote")),
            ):
                for entry in (state.get(part) or {}).values():
                    exact(rel, entry, fields)
            found = {name: remote["url"] for name, remote in state["remotes"].items()}
        except (ValueError, LookupError, TypeError, AttributeError):
            raise Refused(f"{printable(rel)} cannot be read; a person restores the file") from None
        others = sorted(set(found) - {"origin"})
        if others:
            fix = f"a person runs: beads.sh dolt remote remove {printable(others[0])}"
        elif "origin" not in found:
            fix = f"a person runs: beads.sh dolt remote add origin {url}"
        elif found["origin"] != url:
            fix = f"a person runs: beads.sh dolt remote remove origin, then: beads.sh dolt remote add origin {url}"
        else:
            continue
        raise Refused(f"{printable(rel)} does not have exactly the remote origin at {url}; {fix}")


def check(data, repo):
    url = f"git+ssh://git@github.com/{repo}.git"
    for rel in (".git", ".beads/.git", *(f".beads/{name}" for name in NOT_READ)):
        if os.path.lexists(os.path.join(data, rel)):
            raise Refused(f"{rel} is there; a person removes it")
    if os.path.islink(os.path.join(data, ".beads")):
        raise Refused(".beads is a link; a person puts the folder itself in its place")
    walk(data, repo)
    settings(data, url)
    metadata(data)
    database_configs(data)
    remotes(data, url)


def main(argv):
    if len(argv) != 3:
        print("usage: check_folder.py DATA OWNER/NAME", file=sys.stderr)
        return 2
    try:
        check(argv[1], argv[2])
    except Refused as reason:
        print(reason)
        return 1
    except OSError as error:
        rel = os.path.relpath(error.filename, argv[1]) if error.filename else "the data folder"
        print(f"{printable(rel)} cannot be read; a person makes it readable")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
