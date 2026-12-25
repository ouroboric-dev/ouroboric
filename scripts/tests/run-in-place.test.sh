#!/usr/bin/env bash
# Every script of scripts/ that starts a run passes --disposable-clone (change run-copy-and-single-repository, R29): the
# run then works in the project it is given, and the script finds it at <project>/.factory, also after `ygg run` makes a
# copy of its own.   scripts/tests/run-in-place.test.sh
# A start is `run` or `run start` of a ygg command followed by a flag or all the words of an array, or any `run --graph`
# or `run --project`; `resume`, `approve`, `reject` and `retry` start nothing new. A command may go on over lines with
# `\`, in a shell array and in a Python list. A comment line and a command that a text names in backticks do not count.
# Needs python3. It reads files only.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }

# starts DIR: prints "FILE:LINE yes|no" for each start of a run in the .sh and .py files of DIR, tests/ left out:
# whether that command has the flag.
cat >"$T/starts.py" <<'EOT'
import os, re, sys

# A start, in its two forms; the group `run` is the word both find, so a command is counted once.
START = re.compile(
    r"""ygg\w*(?:\[[@*]\])?\}?["']?,?\s+["']?(?P<run>run)["']?,?\s+(?:["']?start["']?,?\s+)?["']?(?:-|\$(?:[@*]|\{\w+\[))""", re.I)
FLAGGED = re.compile(r"""\b(?P<run>run)["']?,?\s+(?:["']?start["']?,?\s+)?["']?--(?:graph|project)\b""")

def statements(path):
    """Yields (text, lines): the lines of one command joined, and the line number of each of its characters."""
    text, lines, depth, array = "", [], 0, False
    with open(path, encoding="utf-8", errors="replace") as f:
        for n, line in enumerate(f, 1):
            s = line.strip()
            if s.startswith("#"):
                continue
            more = s.endswith("\\")
            s = s.rstrip("\\") + " "
            text += s
            lines += [n] * len(s)
            if path.endswith(".py"):
                depth = max(0, depth + sum(s.count(c) for c in "([{") - sum(s.count(c) for c in ")]}"))
                more = more or depth > 0
            else:
                if array or "=(" in s:
                    depth = max(0, depth + s.count("(") - s.count(")"))
                    array = depth > 0
                more = more or array
            if not more:
                yield text, lines
                text, lines, depth = "", [], 0
    if text:
        yield text, lines

root = sys.argv[1]
for d, dirs, files in os.walk(root):
    dirs[:] = sorted(x for x in dirs if not (d == root and x == "tests") and x != "__pycache__")
    for name in sorted(files):
        if not name.endswith((".sh", ".py")):
            continue
        path = os.path.join(d, name)
        for text, lines in statements(path):
            # A command that a text names in backticks is not run.
            code = re.sub(r"`[^`]*`", lambda m: " " * len(m.group()), text)
            found = sorted({m.start("run") for p in (START, FLAGGED) for m in p.finditer(code)})
            for i, at in enumerate(found):
                end = found[i + 1] if i + 1 < len(found) else len(text)
                flag = "yes" if "--disposable-clone" in text[at:end] else "no"
                print(f"{os.path.relpath(path, root)}:{lines[at]} {flag}")
EOT
starts() { python3 -I "$T/starts.py" "$1"; }

# The finder, on made-up scripts: it names the file and the line, and leaves the other verbs alone.
mkdir -p "$T/made/lib" "$T/made/tests"
cat >"$T/made/with.sh" <<'EOT'
#!/usr/bin/env bash
eval "$ygg run --project '$p' --graph software --disposable-clone" 2>&1
"${ygg[@]}" run start --project "$p" \
  --graph software --disposable-clone
run_argv=("${ygg_arr[@]}" run --project "$p"
  --graph software --disposable-clone)
EOT
cat >"$T/made/without.sh" <<'EOT'
#!/usr/bin/env bash
# ygg run --graph software in a comment
eval "$ygg run --project '$p' --graph software"
"$ygg" run \
  --graph software
timeout 5 "$bin" run --graph software
eval "$ygg run "${args[@]}""
ygg run start --brief b.md; ygg run --graph software --disposable-clone
EOT
cat >"$T/made/lib/start.py" <<'EOT'
cmd = ["timeout", a.ygg, "run",
       "--graph", "lab/x"]
cmd = [a.ygg, "run", "--graph", "lab/x", "--disposable-clone"]
EOT
cat >"$T/made/other.sh" <<'EOT'
#!/usr/bin/env bash
eval "$ygg run resume '$id' --project '$p'"
"${ygg[@]}" run approve "$id" "$gate" --project "$p"
ygg run reject "$id" "$gate" --reason "$r"; ygg run retry "$id" "$task"
ygg run report "$id" --project "$p"
echo "ygg run ended done; --graph names a graph"
echo "sent ygg run $action of $id"
echo "it is what `ygg run --graph x` takes"
EOT
cp "$T/made/without.sh" "$T/made/tests/a.test.sh"
starts "$T/made" >"$T/made.out"
cat >"$T/made.want" <<'EOT'
with.sh:2 yes
with.sh:3 yes
with.sh:5 yes
without.sh:3 no
without.sh:4 no
without.sh:6 no
without.sh:7 no
without.sh:8 no
without.sh:8 yes
lib/start.py:1 no
lib/start.py:3 yes
EOT
check "the finder names each start by file and line, and whether it has the flag" diff <(sort "$T/made.want") <(sort "$T/made.out")

# The scripts of this repository.
starts "$HERE/.." >"$T/real.out"
check "the finder finds starts of runs in scripts/" test -s "$T/real.out"
while read -r at flag; do
  [ "$flag" = yes ] || { echo "     scripts/$at starts a run without --disposable-clone"; echo "$at" >>"$T/bad"; }
done <"$T/real.out"
check "every script that starts a run says it works in place" test ! -e "$T/bad"

[ "$fail" -eq 0 ] && echo "run-in-place: PASS" || echo "run-in-place: FAIL"
exit "$fail"
