#!/usr/bin/env python3
# Scan one repo for images that come from Docker Hub (OU-WI-05).   images_scan.py <repo dir> <repo name> <today> <exceptions file>
# Reads the repo's own .github/workflows/*.yml and *.yaml and its root compose.yaml with PyYAML (line numbers come
# from the YAML nodes). Prints one line per finding:
#   FAIL <file>:<line> <image>   a job's container image (the string form, or image: directly under container:)
#   NOTE <file>:<line> <text>    a job's services: image, a docker:// step, a compose.yaml image from Docker Hub, or
#                                an image given as an expression (${{ ... }}, ${VAR}) that is not checked
#   COVER <id>                   an unexpired OU-WI-05 exception of <exceptions file> covers the repo
# Docker Hub: docker.io, index.docker.io, registry-1.docker.io (any case), or a name with no registry host.
# The exceptions file is Ouroboric's only (a lower level cannot excuse a higher rule, OU-UR-01); it is read the way
# check_standards.py reads it: a scope list holding the repo or "*", and `expires` (YYYY-MM-DD) the last day covered.
# Exit 0, or 2 when a file does not parse (the line says which). Run it with PyYAML 6.0.4 and `python -I`.
import re
import sys
from datetime import date, datetime
from pathlib import Path

import yaml

HUB_HOSTS = ("docker.io", "index.docker.io", "registry-1.docker.io")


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


def judge(rel, node, kind, label, out):
    got = text(node)
    if got is None or not got[0]:
        return
    image, line = got
    if "$" in image:
        out.append(f"NOTE {rel}:{line} {label} is an expression, not checked: {image}")
    elif from_hub(image):
        out.append(f"{kind} {rel}:{line} {image}" if kind == "FAIL" else f"NOTE {rel}:{line} {label} from Docker Hub: {image}")


def workflow(path, rel, out):
    root = yaml.compose(path.read_text(encoding="utf-8"), Loader=yaml.SafeLoader)
    for _, job in items(get(root, "jobs")):
        container = get(job, "container")
        if isinstance(container, yaml.MappingNode):
            judge(rel, get(container, "image"), "FAIL", "job container image", out)
        else:
            judge(rel, container, "FAIL", "job container image", out)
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
    if len(argv) != 5:
        print("usage: images_scan.py <repo dir> <repo name> <today> <exceptions file>", file=sys.stderr)
        return 2
    repo_dir, repo, today, exceptions = Path(argv[1]), argv[2], date.fromisoformat(argv[3]), argv[4]
    out, code = [], 0
    files = sorted(p for p in (repo_dir / ".github" / "workflows").glob("*") if p.is_file() and p.suffix in (".yml", ".yaml"))
    files += [repo_dir / "compose.yaml"] if (repo_dir / "compose.yaml").is_file() else []
    for path in files:
        rel = str(path.relative_to(repo_dir))
        try:
            (compose if path.name == "compose.yaml" and path.parent == repo_dir else workflow)(path, rel, out)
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
