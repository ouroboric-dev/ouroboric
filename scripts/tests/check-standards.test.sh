#!/usr/bin/env bash
# Tests for check_standards.py.   scripts/tests/check-standards.test.sh
# Each case builds a two-level chain (top, low) of standards folders in a temp dir, runs the check on it and looks
# for a message. Python is $CHECK_STANDARDS_PYTHON when set; else a venv with PyYAML, made once in the temp dir.
# shellcheck disable=SC2329,SC2016  # the case functions are called by check
set -uo pipefail
export PYTHONDONTWRITEBYTECODE=1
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
  "$PY" -I -B -c '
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
# data <dir>...: run check_data on levels named after each folder's parent, root first
data() {
  "$PY" -I -B -c '
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import check_standards as cs
levels = [cs.Level(Path(p).parent.name, Path(p)) for p in sys.argv[2:]]
for p in cs.check_data(levels):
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

# drun <case>: the data problems of a case's two levels. dhas <case> <text>, dclean <case>: as has and clean.
drun() { data "$T/$1/top/standards" "$T/$1/low/standards"; }
dhas() { drun "$1" | grep -qF -- "$2"; }
dclean() { local o; o="$(drun "$1")" || return 1; [ -z "$o" ] || { echo "$o" >&2; return 1; }; }
# d3has <case> <text>, d3clean <case>: as dhas and dclean, on three levels (top, mid, low)
d3run() { data "$T/$1/top/standards" "$T/$1/mid/standards" "$T/$1/low/standards"; }
d3has() { d3run "$1" | grep -qF -- "$2"; }
d3clean() { local o; o="$(d3run "$1")" || return 1; [ -z "$o" ] || { echo "$o" >&2; return 1; }; }
BASE='guarded: [.github/workflows/**, guardrails.yaml, standards/**]\n'
c_data_ok() {
  mkdir -p "$T/dok/top/standards/hvergelmir" "$T/dok/low/standards/hvergelmir"
  cp "$ROOT/standards/hvergelmir/baseline.yaml" "$T/dok/top/standards/hvergelmir/baseline.yaml"
  cp "$SCRIPTS/testdata/check-standards/yggdrasil-baseline.yaml" "$T/dok/low/standards/hvergelmir/baseline.yaml"
  dclean dok
}
c_data_drop() {
  mk drop top hvergelmir/baseline.yaml "$BASE"
  mk drop low hvergelmir/baseline.yaml 'guarded: [.github/workflows/**, guardrails.yaml]\n'
  dhas drop 'hvergelmir/baseline.yaml: guarded: drops standards/** from top'
}
c_data_narrow() {
  mk nar top hvergelmir/baseline.yaml "$BASE"
  mk nar low hvergelmir/baseline.yaml 'guarded: [.github/workflows/ci.yml, guardrails.yaml, standards/**]\n'
  dhas nar 'guarded: drops .github/workflows/** from top'
}
c_data_lower() {
  mk low1 top hvergelmir/baseline.yaml "${BASE}images: {min_age_days: 14}\n"
  mk low1 low hvergelmir/baseline.yaml "${BASE}images: {min_age_days: 7}\n"
  dhas low1 'hvergelmir/baseline.yaml: images.min_age_days: 7 loosens 14 (top)' || return 1
  mk low2 top hvergelmir/baseline.yaml "${BASE}images: {min_age_days: 14}\n"
  mk low2 low hvergelmir/baseline.yaml "${BASE}images: {min_age_days: 21}\n"
  dclean low2
}
c_data_unknown() {
  mk unkn top hvergelmir/baseline.yaml "${BASE}images: {max_size: 5}\n"
  mk unkn low hvergelmir/baseline.yaml "${BASE}images: {max_size: 6}\n"
  dhas unkn 'images.max_size: no direction is known for this number' || return 1
  mk unkn2 top hvergelmir/baseline.yaml "${BASE}images: {max_size: 5}\n"
  mk unkn2 low hvergelmir/baseline.yaml "${BASE}images: {max_size: 5}\n"
  dclean unkn2
}
c_data_absent() {
  mk abs top hvergelmir/baseline.yaml "${BASE}images: {min_age_days: 14}\n"
  mk abs low hvergelmir/baseline.yaml "${BASE}"
  mk abs top other/x.yaml 'a: 1\n'
  dclean abs || return 1
  # a level with no standards folder is no problem, and the next level compares with the merged value
  mk gap top hvergelmir/baseline.yaml "$BASE"
  mkdir -p "$T/gap/low"
  dclean gap
}
c_data_exceptions() {
  mk exc top urd/exceptions.yaml '- id: EX-2026-001\n  scope: [a]\n'
  mk exc low urd/exceptions.yaml '- id: EX-2026-009\n  scope: [b]\n'
  dclean exc
}
c_data_bad_yaml() {
  mk bad2 top hvergelmir/baseline.yaml "$BASE"
  mk bad2 low hvergelmir/baseline.yaml 'guarded: [a\n'
  dhas bad2 'low:standards/hvergelmir/baseline.yaml: hvergelmir/baseline.yaml: does not parse'
}
c_data_scalar() {
  mk sc top x.yaml 'mode: strict\nlist: [a]\n'
  mk sc low x.yaml 'mode: loose\nlist: b\n'
  dhas sc 'x.yaml: mode: loose differs from strict (top)' && dhas sc 'x.yaml: list: is a scalar, not a list like the one in top'
}

c_data_three_number() {
  mk n3 top hvergelmir/baseline.yaml "${BASE}images: {min_age_days: 14}\n"
  mk n3 mid hvergelmir/baseline.yaml "${BASE}images: {min_age_days: 21}\n"
  mk n3 low hvergelmir/baseline.yaml "${BASE}images: {min_age_days: 15}\n"
  d3has n3 'images.min_age_days: 15 loosens 21 (mid)'
}
c_data_three_omit() {
  mk om top hvergelmir/baseline.yaml "${BASE}images: {min_age_days: 14}\n"
  mk om mid hvergelmir/baseline.yaml "${BASE}"
  mk om low hvergelmir/baseline.yaml "${BASE}images: {min_age_days: 14}\n"
  d3clean om || return 1
  mk om2 top hvergelmir/baseline.yaml "${BASE}images: {min_age_days: 14}\n"
  mk om2 mid hvergelmir/baseline.yaml "${BASE}"
  mk om2 low hvergelmir/baseline.yaml "${BASE}images: {min_age_days: 7}\n"
  d3has om2 'images.min_age_days: 7 loosens 14 (top)'
}
c_data_three_list() {
  mk l3 top x.yaml 'g: [a]\n'
  mk l3 mid x.yaml 'g: [a, b]\n'
  mk l3 low x.yaml 'g: [a]\n'
  d3has l3 'g: drops b from mid'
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
check "data ok (the real baselines)" c_data_ok
check "data: a list drops an entry" c_data_drop
check "data: a narrower glob is a drop" c_data_narrow
check "data: a limit loosened" c_data_lower
check "data: a number with no direction" c_data_unknown
check "data: absent keys, files and folders" c_data_absent
check "data: exceptions never merge" c_data_exceptions
check "data: a file that does not parse" c_data_bad_yaml
check "data: scalars and types" c_data_scalar
check "data: a number tightened in the middle" c_data_three_number
check "data: a middle level omits a key" c_data_three_omit
check "data: a list grown in the middle" c_data_three_list
exit "$fail"
