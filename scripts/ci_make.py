#!/usr/bin/env python3
# List the steps of a repo's workflows that run anything but `make` (OU-WI-03).   ci_make.py <workflows dir>
# A `run:` step passes when, after the comments and blank lines go, it is one line: `make` and target or
# VAR=value words (no flags), and nothing else (no `&&`, `;`, `|`, second command or second line). `uses:` steps are free.
# Reads *.yml and *.yaml with yaml.safe_load. Prints one line per offending step,
#   <file>: job <job id>, step <n>: <first line of run>
# and for a file that is not a YAML mapping, `<file>: not valid YAML: <reason>`.
# Exit 0 no offending step, 1 some, 2 a file that does not parse. Run it with PyYAML 6.0.4 and `python -I`.
import re
import sys
from pathlib import Path

import yaml

# a word never starts with "-": a flag such as -n or -f would stop the target from running
MAKE_LINE = re.compile(r"^make( [A-Za-z0-9_./][A-Za-z0-9_.=/-]*)+$")


def run_lines(run):
    """The lines of a run value that count: not blank, not a comment."""
    return [ln.strip() for ln in str(run).splitlines() if ln.strip() and not ln.strip().startswith("#")]


def is_make_only(run):
    lines = run_lines(run)
    return len(lines) == 1 and bool(MAKE_LINE.match(lines[0]))


def first_line(run):
    lines = run_lines(run)
    return lines[0] if lines else str(run).strip()


def check_file(path):
    """(offending lines, parse error or None) for one workflow file."""
    try:
        doc = yaml.safe_load(path.read_text(encoding="utf-8"))
    except (yaml.YAMLError, UnicodeDecodeError, OSError) as err:
        return [], str(err).splitlines()[0] if str(err) else type(err).__name__
    if not isinstance(doc, dict):
        return [], "the file is not a mapping"
    found = []
    jobs = doc.get("jobs")
    if not isinstance(jobs, dict):
        return found, None
    for job_id, job in jobs.items():
        steps = job.get("steps") if isinstance(job, dict) else None
        if not isinstance(steps, list):
            continue
        for n, step in enumerate(steps, 1):
            if isinstance(step, dict) and "run" in step and not is_make_only(step["run"]):
                found.append(f"{path.name}: job {job_id}, step {n}: {first_line(step['run'])}")
    return found, None


def main(argv):
    if len(argv) != 2:
        print("usage: ci_make.py <workflows dir>", file=sys.stderr)
        return 2
    folder = Path(argv[1])
    files = sorted(p for p in folder.iterdir() if p.is_file() and p.suffix in (".yml", ".yaml"))
    code = 0
    for path in files:
        found, err = check_file(path)
        if err is not None:
            print(f"{path.name}: not valid YAML: {err}")
            code = 2
        else:
            for line in found:
                print(line)
            if found and code == 0:
                code = 1
    return code


if __name__ == "__main__":
    sys.exit(main(sys.argv))
