#!/usr/bin/env bash
# Tests for check_standards.py.   scripts/tests/check-standards.test.sh
# Each case builds a two-level chain (top, low) of standards folders in a temp dir, runs the check on it and looks
# for a message. Python is $CHECK_STANDARDS_PYTHON when set; else a venv with PyYAML, made once in the temp dir.
# SHARD=<name>[,<name>…] runs only that section; unset runs all. A selection matching nothing fails at the end.
# Sections: rules data exceptions cli.
# shellcheck disable=SC2329,SC2016  # the case functions are called by check
set -uo pipefail
export PYTHONDONTWRITEBYTECODE=1
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
ROOT="$(cd "$SCRIPTS/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
SHARD_MATCHED=0
shard() { # NAME: true when SHARD is unset or names NAME; a match is recorded for the no-match failure at the end
  [ -z "${SHARD:-}" ] && return 0
  case ",$SHARD," in *",$1,"*) SHARD_MATCHED=1; return 0 ;; *) return 1 ;; esac
}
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

# exrun <case> <today> <repo>: the problems of check_exceptions on a case's levels (top, low). Below top are
# helheim-go, odin, gleipnir and voluspa; below low, the first three. Errors print as they are, warnings with their prefix.
exrun() {
  "$PY" -I -B -c '
import sys
from datetime import date
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import check_standards as cs
case, today, repo = Path(sys.argv[2]), date.fromisoformat(sys.argv[3]), sys.argv[4]
chain = [cs.Level(n, case / n / "standards") for n in ("top", "low")]
rules, _ = cs.check_rules(chain)
three = {"helheim-go", "odin", "gleipnir"}
for p in cs.check_exceptions(chain, rules, repo, {"top": three | {"voluspa"}, "low": three}, today):
    print(p)
' "$SCRIPTS" "$T/$1" "${2:-2026-12-12}" "${3:-low}"
}
exhas() { exrun "$@" | grep -qF -- "$EXWANT"; }
exclean() { local o; o="$(exrun "$@")" || return 1; [ -z "$o" ] || { echo "$o" >&2; return 1; }; }
EXRULES='## RR-13 (MUST) x\n'
EX1='- id: EX-2026-001\n  rule: RR-13\n  scope: [helheim-go, odin, gleipnir]\n  what: w\n  why: y\n  approved_by: founder\n  date: 2026-12-11\n  expires: 2026-12-22\n'
exmk() { mk "$1" top a.md '## OU-AA-01 (MUST) x\n'; mk "$1" low a.md "$EXRULES"; mk "$1" low urd/exceptions.yaml "$2"; }
c_ex_ok() { exmk exok "$EX1"; exclean exok; }
c_ex_fields() {
  exmk exf '- id: EX-2026-001\n  rule: RR-13\n  scope: [odin]\n  what: w\n  approved_by: f\n  date: 2026-12-11\n  expires: 2026-12-22\n'
  EXWANT='EX-2026-001: missing field why' exhas exf || return 1
  exmk exf2 '- id: EX-26-1\n  rule: RR-13\n  scope: [odin]\n  what: w\n  why: y\n  approved_by: f\n  date: 2026-12-11\n  expires: 2026-12-22\n'
  EXWANT='EX-26-1: the ID is not EX-YYYY-NNN' exhas exf2
}
c_ex_dup() {
  exmk exd "$EX1"
  mk exd top urd/exceptions.yaml "$(printf '%b' "$EX1" | sed 's/RR-13/OU-AA-01/')\n"
  EXWANT='EX-2026-001: duplicate exception ID' exhas exd
}
c_ex_higher_rule() {
  exmk exh "$(printf '%b' "$EX1" | sed 's/RR-13/OU-AA-01/')\n"
  EXWANT='rule OU-AA-01 is not a rule of low' exhas exh
}
c_ex_scope() {
  exmk exs "$(printf '%b' "$EX1" | sed 's/\[helheim-go, odin,/[helheim-go, odinn,/')\n"
  EXWANT='scope odinn is not a repo below low' exhas exs || return 1
  exmk exs2 "$(printf '%b' "$EX1" | sed 's/\[helheim-go, odin, gleipnir\]/["*", odin]/')\n"
  EXWANT='scope mixes * with names' exhas exs2 || return 1
  exmk exs3 "$(printf '%b' "$EX1" | sed 's/\[helheim-go, odin, gleipnir\]/["*"]/')\n"
  exclean exs3
}
c_ex_dates() {
  exmk exda "$(printf '%b' "$EX1" | sed 's/expires: 2026-12-22/expires: 2026-12-10/')\n"
  EXWANT='expires before its date' exhas exda || return 1
  exmk exda2 "$(printf '%b' "$EX1" | sed 's/expires: 2026-12-22/expires: soon/')\n"
  EXWANT='EX-2026-001: expires is not YYYY-MM-DD' exhas exda2
}
c_ex_expired_owner() {
  exmk exo "$EX1"
  EXWANT='low:standards/urd/exceptions.yaml: EX-2026-001: expired after 2026-12-22' exhas exo 2026-12-23 low || return 1
  ! exrun exo 2026-12-23 low | grep -qF 'warning'
}
c_ex_expired_scope() {
  exmk exe "$EX1"
  EXWANT='warning: EX-2026-001: expired after 2026-12-22' exhas exe 2026-12-23 odin || return 1
  local o; o="$(exrun exe 2026-12-23 voluspa)" || return 1
  [ -z "$o" ] || { echo "$o" >&2; return 1; }
  exclean exe 2026-12-22 low
}
c_ex_shape() {
  exmk exsh 'not: a list\n'
  EXWANT='is not a list' exhas exsh || return 1
  exmk exsh2 '- just a string\n'
  EXWANT='#1: is not a mapping' exhas exsh2 || return 1
  exmk exsh3 '- [a\n'
  EXWANT='does not parse' exhas exsh3
}
c_unreadable() {
  # a standards file that is not UTF-8, or not a file, is a problem that names it, never a traceback
  mk u8 top a.md '## OU-AA-01 (MUST) x\n'
  mk u8 low b.md '# B \xff\xfe\n'
  has u8 'low:standards/b.md: cannot read' || return 1
  mk exdir top a.md '## OU-AA-01 (MUST) x\n'
  mk exdir low a.md "$EXRULES"
  mkdir -p "$T/exdir/low/standards/urd/exceptions.yaml"
  EXWANT='low:standards/urd/exceptions.yaml: urd/exceptions.yaml: cannot read' exhas exdir
}
c_ex_real() {
  "$PY" -I -B -c '
import sys
from datetime import date
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import check_standards as cs
chain = [cs.Level("ouroboric", Path(sys.argv[2]))]
rules, _ = cs.check_rules(chain)
for p in cs.check_exceptions(chain, rules, "ouroboric", {"ouroboric": {"yggdrasil", "odin"}}, date(2026, 12, 12)):
    print(p)
' "$SCRIPTS" "$ROOT/standards" | { local o; o="$(cat)"; [ -z "$o" ] || { echo "$o" >&2; return 1; }; }
}

# The command line, on a tree of local bare repos in $T/gh, fetched through --github file://$T/gh/. Their links and
# .gitmodules URLs are in the GitHub form. org/root (root: true) lists products/mid (an umbrella); org/mid lists
# engine/leaf and engine/priv (private, never fetched); org/loose is listed nowhere. Git reads no operator config.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
g() { git -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c init.defaultBranch=main "$@"; }
ROOTL='[Root](https://github.com/org/root/blob/main/standards/README.md)'
MIDL='[Mid](https://github.com/org/mid/blob/main/standards/README.md)'
# agents <item>...: an AGENTS.md whose ## Standards list holds the items, in order
agents() {
  printf '# AGENTS.md\n\n## Standards\n\nThis repo obeys these standards.\n\n'
  local i=1 item; for item in "$@"; do printf '%d. %s\n' "$i" "$item"; i=$((i + 1)); done
  printf '\n## Map\n\n- x\n'
}
# src <name> <file> <text>: write a file of a source repo; the text is printf-escaped
src() { local f="$T/src/$1/$2"; mkdir -p "$(dirname "$f")"; printf '%b' "$3" >"$f"; }
commit() { g -C "$T/src/$1" add -A . && g -C "$T/src/$1" commit -qm "$2"; }
publish() {
  g clone -q --bare "$T/src/$1" "$T/gh/org/$1" && g -C "$T/gh/org/$1" config uploadpack.allowAnySHA1InWant true
}
tree_fixture() {
  for r in root mid leaf loose extra; do g init -q "$T/src/$r" || return 1; done
  src root umbrella.yaml 'root: true\nowner: org\nvisibility: public\nchildren:\n  products/mid: {kind: umbrella, owner: org, visibility: public}\n'
  src root .gitmodules '[submodule "mid"]\n\tpath = products/mid\n\turl = https://github.com/org/mid.git\n'
  agents '[Root](standards/README.md)' >"$T/src/root/AGENTS.md"
  src root standards/README.md '# Root\n\n## RT-AA-01 (MUST) x\n'
  src root standards/x.yaml 'g: [a]\n'
  commit root one || return 1
  src leaf standards/README.md '# Leaf\n'
  commit leaf 'no AGENTS.md' && LEAF_NONE="$(g -C "$T/src/leaf" rev-parse HEAD)" || return 1
  agents "$ROOTL" >"$T/src/leaf/AGENTS.md"
  commit leaf 'a dropped level' && LEAF_BAD="$(g -C "$T/src/leaf" rev-parse HEAD)" || return 1
  agents "$ROOTL" "$MIDL" >"$T/src/leaf/AGENTS.md"
  commit leaf 'the chain' && LEAF_OK="$(g -C "$T/src/leaf" rev-parse HEAD)" || return 1
  src mid umbrella.yaml 'owner: org\nvisibility: public\nchildren:\n  engine/leaf: {kind: leaf, owner: org, visibility: public}\n  engine/priv: {kind: leaf, owner: org, visibility: private}\n'
  # realms/extra is a submodule that umbrella.yaml does not list: below mid, never children-checked (its pin has a
  # dropped level). standards/mimir is a submodule of the standards, not a member of the tree.
  agents "$ROOTL" >"$T/src/extra/AGENTS.md"
  commit extra 'a dropped level' && EXTRA_BAD="$(g -C "$T/src/extra" rev-parse HEAD)" || return 1
  agents "$ROOTL" "$MIDL" >"$T/src/extra/AGENTS.md"
  commit extra 'the chain' || return 1
  src mid .gitmodules '[submodule "leaf"]\n\tpath = engine/leaf\n\turl = git@github.com:org/leaf.git\n[submodule "priv"]\n\tpath = engine/priv\n\turl = https://github.com/org/priv\n[submodule "extra"]\n\tpath = realms/extra\n\turl = https://github.com/org/extra.git\n[submodule "mimir"]\n\tpath = standards/mimir\n\turl = https://github.com/org/mimir.git\n'
  agents "$ROOTL" '[Mid](standards/README.md)' >"$T/src/mid/AGENTS.md"
  src mid standards/README.md '# Mid\n\n## MD-AA-01 (MUST) y\nTightens: RT-AA-01\n'
  src mid standards/x.yaml 'g: [a, b]\n'
  src mid standards/urd/exceptions.yaml '- id: EX-2026-005\n  rule: MD-AA-01\n  scope: ["*"]\n  what: w\n  why: y\n  approved_by: founder\n  date: 2026-12-11\n  expires: 2026-12-22\n- id: EX-2026-006\n  rule: MD-AA-01\n  scope: [extra]\n  what: w\n  why: y\n  approved_by: founder\n  date: 2026-12-11\n  expires: 2026-12-22\n'
  g -C "$T/src/mid" add -A . || return 1
  g -C "$T/src/mid" update-index --add --cacheinfo "160000,$LEAF_OK,engine/leaf" || return 1
  g -C "$T/src/mid" update-index --add --cacheinfo "160000,$LEAF_OK,engine/priv" || return 1
  g -C "$T/src/mid" update-index --add --cacheinfo "160000,$EXTRA_BAD,realms/extra" || return 1
  g -C "$T/src/mid" commit -qm one || return 1
  agents "$ROOTL" >"$T/src/loose/AGENTS.md"
  commit loose one || return 1
  # root pins products/mid at mid's commit
  g -C "$T/src/root" update-index --add --cacheinfo "160000,$(g -C "$T/src/mid" rev-parse HEAD),products/mid" \
    && g -C "$T/src/root" commit -qm 'pin mid' || return 1
  for r in root mid leaf loose extra; do publish "$r" || return 1; done
}
# work <repo> <dir>: a clone of org/<repo> in $T/w/<dir>, to check
work() { g clone -q "file://$T/gh/org/$1" "$T/w/$2"; }
# cs <arg>...: the command, with no $GITHUB_REPOSITORY, on the fixture's GitHub, on the day $TODAY
cs() {
  env -u GITHUB_REPOSITORY "$PY" -I -B "$SCRIPTS/check_standards.py" --root org/root --github "file://$T/gh/" \
    --today "${TODAY:-2026-12-12}" "$@"
}
# want <code> <text> <arg>...: cs exits with the code, prints the text, and never a traceback. The output is in $OUT.
want() {
  local code="$1" text="$2" rc; shift 2
  OUT="$(cs "$@" 2>&1)"; rc=$?
  if [ "$rc" != "$code" ] || ! grep -qF -- "$text" <<<"$OUT" || grep -q Traceback <<<"$OUT"; then
    printf 'exit %s, want %s and %s:\n%s\n' "$rc" "$code" "$text" "$OUT" >&2; return 1
  fi
}
c_cli_leaf_ok() { work leaf leaf-ok && want 0 'check-standards: ok (0 warnings)' "$T/w/leaf-ok"; }
c_cli_dropped_level() {
  work leaf drop && agents "$ROOTL" >"$T/w/drop/AGENTS.md" || return 1
  want 1 'org/leaf: AGENTS.md chain is [org/root], expected [org/root, org/mid]' "$T/w/drop" || return 1
  grep -qxF 'check-standards: 1 problem' <<<"$OUT"
}
c_cli_loose() { work loose loose && want 0 'check-standards: ok (0 warnings)' "$T/w/loose"; }
c_cli_mid_ok() {
  work mid mid-ok && want 0 'check-standards: engine/priv: warning: skipped: private' "$T/w/mid-ok" || return 1
  grep -qF 'check-standards: ok (1 warning)' <<<"$OUT"
}
c_cli_local_wins() {
  work mid local && printf '## MD-AA-02 (MUST) z\n\n## MD-AA-01 (MUST) again\n' >"$T/w/local/standards/new.md" || return 1
  want 1 'duplicate rule ID MD-AA-01' "$T/w/local"
}
c_cli_children() {
  work mid kids && g -C "$T/w/kids" update-index --cacheinfo "160000,$LEAF_BAD,engine/leaf" || return 1
  want 1 'engine/leaf' "$T/w/kids" || return 1
  grep -qF 'AGENTS.md chain is [org/root], expected [org/root, org/mid]' <<<"$OUT"
}
c_cli_fetch_fail() {
  work leaf ff || return 1
  want 2 'cannot fetch org/root at main' --github file:///nonexistent/ --repo org/leaf "$T/w/ff" || return 1
  ! grep -qF ': ok' <<<"$OUT" || return 1
  work mid gone && g -C "$T/w/gone" update-index --cacheinfo "160000,$(printf '%040d' 7),engine/leaf" || return 1
  want 2 "org/leaf at $(printf '%040d' 7)" "$T/w/gone" || return 1
  want 2 'org/nothere' --root org/nothere "$T/w/ff"
}
c_cli_not_root() { work leaf nr && want 1 'org/mid: umbrella.yaml has no root: true' --root org/mid "$T/w/nr"; }
c_cli_no_section() {
  work leaf ns && printf '# AGENTS.md\n\n## Map\n' >"$T/w/ns/AGENTS.md" || return 1
  want 1 'org/leaf: AGENTS.md has no ## Standards chain' "$T/w/ns"
}
c_cli_star_owner() {
  work mid star && TODAY=2027-01-01 want 1 'check-standards: mid:standards/urd/exceptions.yaml: EX-2026-005: expired after 2026-12-22' "$T/w/star" || return 1
  ! grep -qF 'warning: EX-2026-005' <<<"$OUT"
}
c_cli_star_scope() {
  work leaf star-leaf || return 1
  TODAY=2027-01-01 want 0 'mid:standards/urd/exceptions.yaml: warning: EX-2026-005: expired after 2026-12-22' "$T/w/star-leaf" || return 1
  grep -qF 'check-standards: ok (1 warning)' <<<"$OUT"
}
c_cli_bad_utf8() {
  work mid u8 && printf '# Bad \xff\n' >"$T/w/u8/standards/bad.md" || return 1
  want 1 'mid:standards/bad.md: cannot read' "$T/w/u8"
}
c_cli_unlisted() {
  # a submodule that umbrella.yaml does not list is below its umbrella: its chain holds the umbrella
  work extra extra && want 0 'check-standards: ok (0 warnings)' "$T/w/extra" || return 1
  # and the umbrella's children check leaves it out
  work mid unl && want 0 'check-standards: ok (1 warning)' "$T/w/unl" || return 1
  ! grep -qF 'realms/extra' <<<"$OUT"
}
c_cli_standards_submodule() {
  mkdir -p "$T/w/mimir" && agents "$ROOTL" >"$T/w/mimir/AGENTS.md" || return 1
  want 0 'check-standards: ok (0 warnings)' --repo org/mimir "$T/w/mimir"
}
c_cli_scope_unlisted() {
  work mid scu && want 0 'ok' "$T/w/scu" || return 1
  ! grep -qF 'scope extra' <<<"$OUT"
}
c_cli_bad_key() {
  work mid key && printf 'owner: org\nchildren:\n  1: {kind: leaf}\n' >"$T/w/key/umbrella.yaml" || return 1
  want 1 'org/mid: umbrella.yaml: children has a path that is not a string: 1' "$T/w/key"
}
c_cli_no_pin() {
  work mid nopin && g -C "$T/w/nopin" rm -q --cached engine/leaf || return 1
  want 1 'check-standards: engine/leaf: no pinned commit' "$T/w/nopin"
}
c_cli_no_agents() {
  work mid noag && g -C "$T/w/noag" update-index --cacheinfo "160000,$LEAF_NONE,engine/leaf" || return 1
  want 1 'AGENTS.md: missing' "$T/w/noag" || return 1
  grep -qF "engine/leaf (org/leaf at ${LEAF_NONE:0:12}): AGENTS.md: missing" <<<"$OUT"
}
c_cli_root_ok() { work root root-ok && want 0 'check-standards: ok (0 warnings)' "$T/w/root-ok"; }
c_cli_child_umbrella_data() {
  # the root's working tree adds a list entry that the mid umbrella's pinned standards lack
  work root rdrop && printf 'g: [a, c]\n' >"$T/w/rdrop/standards/x.yaml" || return 1
  want 1 'products/mid (org/mid at ' "$T/w/rdrop" || return 1
  grep -qF 'mid:standards/x.yaml: x.yaml: g: drops c from root' <<<"$OUT"
}
c_cli_child_umbrella_rules() {
  # a root rule ID that the mid umbrella's pinned standards define too
  work root rdup && printf '\n## MD-AA-01 (MUST) z\n' >>"$T/w/rdup/standards/README.md" || return 1
  want 1 'duplicate rule ID MD-AA-01' "$T/w/rdup" || return 1
  grep -qF 'products/mid (org/mid at ' <<<"$OUT"
}
c_cli_link_form() {
  # a chain link is standards/README.md or https://github.com/<owner>/<repo>/blob/main/standards/README.md
  local link
  for link in https://github.com/org/mid/issues https://github.com/org/mid; do
    work leaf "lf-${link##*/}" && agents "$ROOTL" "[Mid]($link)" >"$T/w/lf-${link##*/}/AGENTS.md" || return 1
    want 1 "AGENTS.md chain link $link is not standards/README.md or https://github.com/OWNER/REPO/blob/main/standards/README.md" \
      "$T/w/lf-${link##*/}" || return 1
  done
}
c_cli_fork() {
  work leaf fork || return 1
  want 1 '(checked as someone/leaf; pass --repo OWNER/NAME if this is a fork or a renamed remote)' \
    --repo someone/leaf "$T/w/fork"
}
c_cli_git_env() {
  # a pre-commit hook runs with git's variables set for the user's repo; the clones must never touch that repo
  local v="$T/victim"
  g init -q "$v" && printf 'u\n' >"$v/file" && g -C "$v" add file && g -C "$v" commit -qm u || return 1
  cp "$v/.git/index" "$T/victim.index" && cp "$v/.git/config" "$T/victim.config" || return 1
  work leaf genv || return 1
  GIT_INDEX_FILE="$v/.git/index" want 0 'ok (0 warnings)' --repo org/leaf "$T/w/genv" || return 1
  GIT_DIR="$v/.git" want 0 'ok (0 warnings)' --repo org/leaf "$T/w/genv" || return 1
  cmp "$v/.git/index" "$T/victim.index" && cmp "$v/.git/config" "$T/victim.config" \
    && [ ! -e "$v/.git/info/sparse-checkout" ]
}
c_cli_identity() {
  mkdir -p "$T/w/plain" && agents "$ROOTL" >"$T/w/plain/AGENTS.md" || return 1
  want 2 '--repo' "$T/w/plain" || return 1
  want 0 'ok (0 warnings)' --repo https://github.com/org/loose.git "$T/w/plain" || return 1
  want 0 'ok (0 warnings)' --repo git@github.com:org/loose.git "$T/w/plain" || return 1
  want 2 'not-a-repo' --repo not-a-repo "$T/w/plain" || return 1
  OUT="$(GITHUB_REPOSITORY=org/loose "$PY" -I -B "$SCRIPTS/check_standards.py" --root org/root \
    --github "file://$T/gh/" "$T/w/plain" 2>&1)" && grep -qF 'ok (0 warnings)' <<<"$OUT"
}

if shard rules; then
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
fi
if shard data; then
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
fi
if shard exceptions; then
check "exceptions ok" c_ex_ok
check "exceptions: missing field, bad ID" c_ex_fields
check "exceptions: duplicate ID" c_ex_dup
check "exceptions: a rule of a higher level" c_ex_higher_rule
check "exceptions: scope typo, * mixed" c_ex_scope
check "exceptions: dates" c_ex_dates
check "exceptions: expired, the owner's error" c_ex_expired_owner
check "exceptions: expired, a repo's warning" c_ex_expired_scope
check "exceptions: file shape" c_ex_shape
check "exceptions: the real file" c_ex_real
check "a file that cannot be read" c_unreadable
fi
if shard cli; then
if tree_fixture; then
  check "cli: a leaf's chain" c_cli_leaf_ok
  check "cli: a leaf drops a level" c_cli_dropped_level
  check "cli: a repo listed nowhere" c_cli_loose
  check "cli: an umbrella and its children" c_cli_mid_ok
  check "cli: the local level is the working tree" c_cli_local_wins
  check "cli: a child's pinned commit" c_cli_children
  check "cli: a fetch fails" c_cli_fetch_fail
  check "cli: a root without root: true" c_cli_not_root
  check "cli: no ## Standards section" c_cli_no_section
  check "cli: an expired * exception, the owner" c_cli_star_owner
  check "cli: an expired * exception, a repo below" c_cli_star_scope
  check "cli: a file that is not UTF-8" c_cli_bad_utf8
  check "cli: the repo's identity" c_cli_identity
  check "cli: a submodule umbrella.yaml does not list" c_cli_unlisted
  check "cli: a submodule of standards/ is not in the tree" c_cli_standards_submodule
  check "cli: an exception's scope names an unlisted submodule" c_cli_scope_unlisted
  check "cli: a child path that is not a string" c_cli_bad_key
  check "cli: a child with no pin in the index" c_cli_no_pin
  check "cli: a child with no AGENTS.md at its pin" c_cli_no_agents
  check "cli: git's hook variables never reach the clones" c_cli_git_env
  check "cli: the root and its child umbrella" c_cli_root_ok
  check "cli: a child umbrella's data at its pin" c_cli_child_umbrella_data
  check "cli: a child umbrella's rules at its pin" c_cli_child_umbrella_rules
  check "cli: a chain link in the wrong form" c_cli_link_form
  check "cli: a repo the tree does not hold" c_cli_fork
else
  echo "FAIL the tree fixture"; fail=1
fi
fi
if [ -n "${SHARD:-}" ] && [ "$SHARD_MATCHED" -eq 0 ]; then echo "FAIL SHARD=$SHARD matches no section of this test"; fail=1; fi
exit "$fail"
