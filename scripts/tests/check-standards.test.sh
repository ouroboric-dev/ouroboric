#!/usr/bin/env bash
# Tests for check_standards.py.   scripts/tests/check-standards.test.sh
# Each case builds a two-level chain (top, low) of standards folders in a temp dir, runs the check on it and looks
# for a message. Python is $CHECK_STANDARDS_PYTHON when set; else a venv with PyYAML, made once in the temp dir.
# shellcheck disable=SC2329,SC2016  # the case functions are called by check
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
ROOT="$(cd "$SCRIPTS/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }

if [ -n "${CHECK_STANDARDS_PYTHON:-}" ]; then
  PY="$CHECK_STANDARDS_PYTHON"
else
  if ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))'; then
    echo "check-standards.test.sh: python3 must be 3.11 or newer" >&2; exit 2
  fi
  if ! { python3 -m venv "$T/venv" && "$T/venv/bin/pip" install -q --disable-pip-version-check PyYAML==6.0.4; }; then
    echo "check-standards.test.sh: could not make the venv with PyYAML" >&2; exit 2
  fi
  PY="$T/venv/bin/python"
fi

# chain <dir>...: run check_rules on levels named after each folder (its parent's name), root first; print the
# problems, one per line.
chain() {
  "$PY" -I -c '
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import check_standards as cs
levels = [cs.Level(Path(p).parent.name, Path(p)) for p in sys.argv[2:]]
_, problems = cs.check_rules(levels)
for p in problems:
    print(p)
' "$SCRIPTS" "$@"
}
# mk <case> <level> <file> <text>: write standards/<file> of a level of a case; the text is printf-escaped.
mk() { local f="$T/$1/$2/standards/$3"; mkdir -p "$(dirname "$f")"; printf '%b' "$4" >"$f"; }
# run <case>: the problems of a case's two levels
run() { chain "$T/$1/top/standards" "$T/$1/low/standards"; }
# has <case> <text>: the case's output holds the text
has() { run "$1" | grep -qF -- "$2"; }
# clean <case>: no problem at all
clean() { local o; o="$(run "$1")" || return 1; [ -z "$o" ] || { echo "$o" >&2; return 1; }; }

c_rules_ok() {
  mk ok top a.md '# A\n\n## OU-AA-01 (MUST) x\nTightens: none\n\nbody\n\n## RR-01 (SHOULD) y\n\nbody\n'
  mk ok low b.md '# B\n'
  clean ok
}
c_fence() {
  mk fence top a.md '```md\n## OU-AA-01 (MUST) x\n## OU-AA-09 MUST bad\n```\n\n~~~\n## OU-AA-01 (MUST) x\n~~~\n\n## OU-AA-01 (MUST) real\n'
  mk fence low b.md '# B\n'
  clean fence
}
c_bad_heading() {
  mk bad top a.md '## OU-AA-02 MUST x\n\n### OU-AA-03 (MUST) x\n\n## OU-AA-04 (MUSTN'"'"'T) x\n'
  mk bad low b.md '# B\n'
  has bad 'a.md:1: rule heading does not parse' && has bad 'a.md:3: rule heading does not parse' \
    && has bad 'a.md:5: rule heading does not parse'
}
c_dup() {
  mk dup top a.md '## OU-AA-01 (MUST) x\n'
  mk dup low b.md '## OU-AA-01 (MUST) y\n'
  has dup 'duplicate rule ID OU-AA-01 (also in top:standards/a.md:'
}
c_prefix() {
  mk prefix top a.md '## OU-AA-01 (MUST) x\n'
  mk prefix low b.md '## OU-BB-01 (MUST) y\n'
  has prefix 'prefix OU belongs to top'
}
c_tightens_unknown() {
  mk unk top a.md '## OU-AA-01 (MUST) x\nTightens: none\n\n## OU-AA-02 (MUST) y\nTightens: OU-AA-01\n'
  mk unk low b.md '## YG-AA-01 (MUST) z\nTightens: OU-ZZ-09\n'
  has unk 'tightens OU-ZZ-09, which no level above defines' || return 1
  # a target in the same level is not above
  mk unk2 top a.md '## OU-AA-01 (MUST) x\nTightens: none\n\n## OU-AA-02 (MUST) y\nTightens: OU-AA-01\n'
  mk unk2 low b.md '# B\n'
  has unk2 'tightens OU-AA-01, which no level above defines'
}
c_tightens_weaker() {
  mk weak top a.md '## OU-AA-01 (MUST) x\n'
  mk weak low b.md '## YG-AA-01 (SHOULD) y\nTightens: OU-AA-01 (more)\n'
  has weak 'is a SHOULD but tightens OU-AA-01, a MUST'
}
c_tightens_syntax() {
  mk syn top a.md '## OU-AA-01 (MUST) x\n'
  mk syn low b.md '## YG-AA-01 (MUST) y\nTightens: OU-AA-01 and more\n'
  has syn 'Tightens line does not parse'
}
c_tightens_ok() {
  mk tok top a.md '## OU-AA-01 (SHOULD) x\n\n## OU-AA-02 (MUST) x\n'
  mk tok low b.md '## YG-AA-01 (MUST) y\n\nTightens: OU-AA-01 (why, here), OU-AA-02\n'
  clean tok
}
c_submodule() {
  mk sub top a.md '## OU-AA-01 (MUST) x\n'
  mk sub low b.md '# B\n'
  mk sub top mimir/r.md '## OU-AA-01 (MUST) dup\n## bad AA-1\n## OU-ZZ-01 MUST x\n'
  printf 'gitdir: ../../.git/modules/mimir\n' >"$T/sub/top/standards/mimir/.git"
  clean sub
}
c_real_tree() {
  local o; o="$(chain "$ROOT/standards")" || return 1
  [ -z "$o" ] || { echo "$o" >&2; return 1; }
}

check "rules ok" c_rules_ok
check "headings in fences are not rules" c_fence
check "bad headings" c_bad_heading
check "duplicate ID" c_dup
check "prefix of a higher level" c_prefix
check "tightens unknown target" c_tightens_unknown
check "tightens with a weaker word" c_tightens_weaker
check "tightens syntax" c_tightens_syntax
check "tightens ok" c_tightens_ok
check "submodule skipped" c_submodule
check "real tree" c_real_tree
exit "$fail"
