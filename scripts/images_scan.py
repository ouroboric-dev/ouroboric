#!/usr/bin/env python3
# Scan one repo for images that come from Docker Hub (OU-WI-05).   images_scan.py <repo dir> <repo name> <today> <exceptions file>
# Reads the repo's own .github/workflows/*.yml and *.yaml and its root compose.yaml with PyYAML (line numbers come
# from the YAML nodes). Prints one line per finding:
#   FAIL <file>:<line> <image>   a job's container image (the string form, or image: directly under container:) from
#                                Docker Hub; with a mirror list, also one that is not a mirror image at the listed digest
#   NOTE <file>:<line> <text>    a job's services: image, a docker:// step, a compose.yaml image from Docker Hub, or
#                                an image given as an expression (${{ ... }}, ${VAR}) that is not checked
#   COVER <id>                   an unexpired OU-WI-05 exception of <exceptions file> covers the repo
# Docker Hub: docker.io, index.docker.io, registry-1.docker.io (any case), or a name with no registry host.
# The exceptions file is Ouroboric's only (a lower level cannot excuse a higher rule, OU-UR-01); it is read as an
# exception (OU-UR-01) is written: a scope list holding the repo or "*", and `expires` (YYYY-MM-DD) the last day covered.
# The optional mirror list (scripts/ci-images.json) turns on the mirror rule (OU-WI-05): a job image must be a copy on
# ghcr.io/ouroboric-dev/mirror/ at the listed digest. A list that is not there leaves the rule off; one that cannot be read is exit 2.
# Exit 0, or 2 when a file does not parse (the line says which). Run it with PyYAML 6.0.4 and `python -I`.
import json
import re
import sys
from datetime import date, datetime
from pathlib import Path

import yaml

HUB_HOSTS = ("docker.io", "index.docker.io", "registry-1.docker.io")
MIRROR_HOST = "ghcr.io/ouroboric-dev/mirror/"
DIGEST = re.compile(r"sha256:[0-9a-f]{64}")


def load_mirror(path):
    """{mirror image name: digest} from scripts/ci-images.json, or None when the file is not there (the rule is off).
    A list that cannot be read raises ValueError: the check must not pass on a list it could not read."""
    p = Path(path)
    if not p.is_file():
        return None
    try:
        rows = json.loads(p.read_text(encoding="utf-8"))
        return {row["mirror"]: row["digest"] for row in rows}
    except (OSError, UnicodeDecodeError, ValueError, KeyError, TypeError) as err:
        raise ValueError(f"mirror list {p.name} could not be read: {err}") from err


def mirror_problem(image, mirror):
    """Why a job image is not a mirror image at the listed digest, or None when it is one."""
    if not image.lower().startswith(MIRROR_HOST):
        return "is not on the mirror (ghcr.io/ouroboric-dev/mirror/), see scripts/ci-images.json"
    name, _, digest = image.partition("@")
    name = name.rsplit(":", 1)[0] if ":" in name.rsplit("/", 1)[-1] else name
    if name not in mirror:
        return f"{name} is not on the list scripts/ci-images.json"
    if not DIGEST.fullmatch(digest):
        return "has no sha256 digest"
    if digest != mirror[name]:
        return f"digest {digest} is not the listed {mirror[name]}"
    return None


def from_hub(image):
    name = image.strip().lower()
    if "/" not in name:
        return True
    host = name.split("/", 1)[0]
    if host in HUB_HOSTS:
        return True
    return not ("." in host or ":" in host or host == "localhost")


def get(node, key):
    """The value node of <key> in a mapping node, or None."""
    if isinstance(node, yaml.MappingNode):
        for k, v in node.value:
            if isinstance(k, yaml.ScalarNode) and k.value == key:
                return v
    return None


def items(node):
    return [(k.value, v) for k, v in node.value if isinstance(k, yaml.ScalarNode)] if isinstance(node, yaml.MappingNode) else []


def text(node):
    """(image text, line) of a scalar node; a folded or literal scalar keeps its text on the next line."""
    if not isinstance(node, yaml.ScalarNode):
        return None
    line = node.start_mark.line + 1 + (1 if node.style in (">", "|") else 0)
    return node.value.strip().replace("\r", ""), line


def judge(rel, node, kind, label, out, mirror=None):
    got = text(node)
    if got is None or not got[0]:
        return
    image, line = got
    if "$" in image:
        out.append(f"NOTE {rel}:{line} {label} is an expression, not checked: {image}")
    elif from_hub(image):
        out.append(f"{kind} {rel}:{line} {image}" if kind == "FAIL" else f"NOTE {rel}:{line} {label} from Docker Hub: {image}")
    elif kind == "FAIL" and mirror is not None and (why := mirror_problem(image, mirror)):
        out.append(f"FAIL {rel}:{line} {image} {why}")


def workflow(path, rel, out, mirror=None):
    root = yaml.compose(path.read_text(encoding="utf-8"), Loader=yaml.SafeLoader)
    for _, job in items(get(root, "jobs")):
        container = get(job, "container")
        if isinstance(container, yaml.MappingNode):
            judge(rel, get(container, "image"), "FAIL", "job container image", out, mirror)
        else:
            judge(rel, container, "FAIL", "job container image", out, mirror)
        for _, svc in items(get(job, "services")):
            judge(rel, get(svc, "image"), "NOTE", "service image", out)
        steps = get(job, "steps")
        for step in steps.value if isinstance(steps, yaml.SequenceNode) else []:
            uses = text(get(step, "uses"))
            if uses and uses[0].startswith("docker://"):
                image = uses[0][len("docker://"):]
                if "$" not in image and from_hub(image):
                    out.append(f"NOTE {rel}:{uses[1]} step image {image} comes from Docker Hub")


def compose(path, rel, out):
    root = yaml.compose(path.read_text(encoding="utf-8"), Loader=yaml.SafeLoader)
    for _, svc in items(get(root, "services")):
        judge(rel, get(svc, "image"), "NOTE", "compose image", out)


def day(v):
    if isinstance(v, date) and not isinstance(v, datetime):
        return v
    if isinstance(v, str) and re.fullmatch(r"\d{4}-\d{2}-\d{2}", v):
        try:
            return date.fromisoformat(v)
        except ValueError:
            return None
    return None


def covering(path, repo, today):
    try:
        data = yaml.safe_load(Path(path).read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, yaml.YAMLError):
        return None
    for rec in data if isinstance(data, list) else []:
        if not isinstance(rec, dict) or rec.get("rule") != "OU-WI-05":
            continue
        scope, end = rec.get("scope"), day(rec.get("expires"))
        if isinstance(scope, list) and (repo in scope or "*" in scope) and end is not None and today <= end:
            return rec.get("id")
    return None


def main(argv):
    if len(argv) not in (5, 6):
        print("usage: images_scan.py <repo dir> <repo name> <today> <exceptions file> [mirror list]", file=sys.stderr)
        return 2
    repo_dir, repo, today, exceptions = Path(argv[1]), argv[2], date.fromisoformat(argv[3]), argv[4]
    out, code = [], 0
    try:
        mirror = load_mirror(argv[5]) if len(argv) == 6 else None
    except ValueError as err:
        print(f"ERROR {err}")
        return 2
    files = sorted(p for p in (repo_dir / ".github" / "workflows").glob("*") if p.is_file() and p.suffix in (".yml", ".yaml"))
    files += [repo_dir / "compose.yaml"] if (repo_dir / "compose.yaml").is_file() else []
    for path in files:
        rel = str(path.relative_to(repo_dir))
        try:
            if path.name == "compose.yaml" and path.parent == repo_dir:
                compose(path, rel, out)
            else:
                workflow(path, rel, out, mirror)
        except (yaml.YAMLError, UnicodeDecodeError, OSError) as err:
            out.append(f"ERROR {rel} could not be read: {(str(err).splitlines() or [type(err).__name__])[0]}")
            code = 2
    ex = covering(exceptions, repo, today) if exceptions else None
    if ex:
        out.append(f"COVER {ex}")
    print("\n".join(out))
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv))
