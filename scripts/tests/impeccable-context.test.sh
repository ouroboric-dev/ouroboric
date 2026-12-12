#!/usr/bin/env bash
# Tests for impeccable_context.py.   scripts/tests/impeccable-context.test.sh
# Each case calls the module through python3 -I -c. -I implies -P, so the scripts folder is put on sys.path by hand.
# The operator is "alice", as in impeccable-record.test.sh.
# shellcheck disable=SC2329,SC2016  # the case functions are called by check; the python texts hold literal quotes
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
# py <code> [args]: run python with the module importable as ic.
py() {
  local code="$1"; shift
  python3 -I -c "import sys; sys.path.insert(0, sys.argv.pop(1)); import impeccable_context as ic
$code" "$SCRIPTS" "$@"
}

TREE=74c21c9f0e1a2b3c4d5e6f708192a3b4c5d6e7f8
COMMIT=017592a3b1c2d3e4f5061728394a5b6c7d8e9f01
SRC=9f3c1d2e7a4b5c6d7e8f9012a3b4c5d6e7f80912

# The design's section 6 example, in the canonical form dumps writes (no comments).
canon() {
  cat <<EOT
schema: impeccable.record-context/v1
build:
  tree: $TREE
  commit: $COMMIT
subject:
  fixture: waiting-contract-gate/1
  fixture_source: $SRC
  runs: [20261211-020655-265c40]
  states:
    waiting: {how: generated, since: 1d15h, last_visit: at-plan-gate}
    moved-on-gate: {how: generated, since: 1d15h, last_visit: at-plan-gate}
    stalled-2h: {how: generated, since: 2h, last_visit: at-plan-gate}
scope: "graph-editor-returning-operator/1"
impeccable: 4.13.8
judge_saw: [none]
compares_with: [2026-12-12T18-14-53Z__internal-graphserve-page-page-html.md]
note: "The round's after; its before is 18-14-53Z."
EOT
}
# The same example as the design shows it, with its comments.
commented() {
  cat <<EOT
schema: impeccable.record-context/v1
# a full-line comment

build:
  tree: $TREE            # full 40-hex tree hash: required
  commit: $COMMIT          # optional
subject:
  fixture: waiting-contract-gate/1   # the fixture's id and version
  fixture_source: $SRC      # the full odin commit
  runs: [20261211-020655-265c40]     # the runs the judge opened
  states:                            # each state the judge saw
    waiting: {how: generated, since: 1d15h, last_visit: at-plan-gate}  # how: generated | faked-in-browser | live
    moved-on-gate: {how: generated, since: 1d15h, last_visit: at-plan-gate}  # since
    stalled-2h: {how: generated, since: 2h, last_visit: at-plan-gate}  # last_visit
scope: "graph-editor-returning-operator/1"   # a scope id
impeccable: 4.13.8                   # the Impeccable version
judge_saw: [none]                    # none, or a list
compares_with: [2026-12-12T18-14-53Z__internal-graphserve-page-page-html.md]
note: "The round's after; its before is 18-14-53Z # not a comment."
EOT
}
canon >"$T/canon.yaml"
commented >"$T/commented.yaml"


c_roundtrip() {
  # dumps(loads(canonical text)) is the canonical text itself.
  py "t = open(sys.argv[1]).read(); assert ic.dumps(ic.loads(t)) == t, ic.dumps(ic.loads(t)); assert ic.problems(ic.loads(t), ['alice']) == [], ic.problems(ic.loads(t), ['alice'])" "$T/canon.yaml" || return 1
  # The design's example has comments; loads drops them, so its roundtrip is compared with the text WITHOUT comments
  # (the canonical dumps text), apart from the one '#' inside the note's quotes, which is part of the value.
  py "c = ic.loads(open(sys.argv[1]).read()); assert c['note'].endswith('# not a comment.'), c['note']; assert c['build']['tree'] == '$TREE'; assert c['subject']['states']['stalled-2h'] == {'how': 'generated', 'since': '2h', 'last_visit': 'at-plan-gate'}; c['note'] = c['note'].replace(' # not a comment.', '.'); assert ic.dumps(c) == open(sys.argv[2]).read()" "$T/commented.yaml" "$T/canon.yaml"
}
c_bad_yaml() {
  local bad
  for bad in $'schema: x\nbuild:\n\ttree: abc\n' $'schema: x\nscope: &a one\n' $'schema: x\nnote: "one\n  two"\n' $'schema: x\nnote: one\n  two\n'; do
    py "
try:
    ic.loads(sys.argv[1])
except ValueError as e:
    import re
    assert re.match(r'line \d+: ', str(e)), str(e)
else:
    raise SystemExit('no ValueError for ' + repr(sys.argv[1]))" "$bad" || return 1
  done
}
c_short_hash() {
  py "c = ic.loads(open(sys.argv[1]).read()); c['build']['tree'] = '74c21c9'; p = ic.problems(c, []); assert p == ['build.tree: not a full 40-hex hash'], p" "$T/canon.yaml"
}
c_tree_unknown() {
  py "
c = ic.loads(open(sys.argv[1]).read()); c['build']['tree'] = 'unknown'
p = ic.problems(c, []); assert p == ['build.tree: not a full 40-hex hash'], p
c = ic.loads(open(sys.argv[1]).read()); c['impeccable'] = 'unknown'
p = ic.problems(c, []); assert p == [], p
c = ic.loads(open(sys.argv[1]).read()); del c['build']['tree']
assert ic.problems(c, []) == ['build.tree: required'], ic.problems(c, [])" "$T/canon.yaml"
}
c_how() {
  py "c = ic.loads(open(sys.argv[1]).read()); c['subject']['states']['waiting'] = {'how': 'mocked', 'since': '1d'}; p = ic.problems(c, []); assert p == ['subject.states.waiting.how: not one of generated, faked-in-browser, live'], p" "$T/canon.yaml"
}
c_saw() {
  py "
c = ic.loads(open(sys.argv[1]).read())
c['judge_saw'] = ['none', 'memory']; p = ic.problems(c, []); assert p == ['judge_saw: none stands alone'], p
c['judge_saw'] = ['unknown']; assert ic.problems(c, []) == []
c['judge_saw'] = ['memory', 'earlier-report']; assert ic.problems(c, []) == []
c['judge_saw'] = ['dream']; p = ic.problems(c, []); assert len(p) == 1 and p[0].startswith('judge_saw: '), p" "$T/canon.yaml"
}
c_forbidden() {
  py "
base = ic.loads(open(sys.argv[1]).read())
for note, want in [
    ('Seen in 123e4567-e89b-12d3-a456-426614174000.', 'holds a session id'),
    ('See https://claude.ai/code/x.', 'holds claude.ai'),
    ('Made in /tmp/claude-1000/x.', 'holds a scratchpad path'),
    ('Claude-Session: abc', 'holds a Claude-Session trailer'),
    ('Alice ran it.', 'names the operator'),
]:
    c = dict(base); c['note'] = note
    p = ic.problems(c, ['alice']); assert p == [want], (note, p)
c = dict(base); c['note'] = 'Alicia ran it.'; assert ic.problems(c, ['alice']) == []
c = dict(base); c['compares_with'] = ['alice.md']; assert ic.problems(c, ['alice']) == ['names the operator'], ic.problems(c, ['alice'])
" "$T/canon.yaml"
}
c_schema_and_extra() {
  py "
c = ic.loads(open(sys.argv[1]).read()); del c['schema']; p = ic.problems(c, []); assert p == ['schema: missing'], p
c = ic.loads(open(sys.argv[1]).read()); c['schema'] = 'other/v2'; p = ic.problems(c, []); assert p == ['schema: not impeccable.record-context/v1'], p
c = ic.loads(open(sys.argv[1]).read()); c['kind'] = 'critique'; p = ic.problems(c, []); assert p == ['kind: not a field of impeccable.record-context/v1'], p
" "$T/canon.yaml"
}
c_context_path() {
  py "assert ic.context_path('a/b/2026-12-12T02-04-13Z__page.md') == 'a/b/2026-12-12T02-04-13Z__page.md.context.yaml'"
}
c_constants() {
  py "assert ic.SCHEMA == 'impeccable.record-context/v1'; assert ic.HOWS == ('generated', 'faked-in-browser', 'live'); assert ic.SAW == ('none', 'memory', 'earlier-report', 'unknown')"
}

check "roundtrip: the design's example comes back as the same text" c_roundtrip
check "bad yaml: tab, anchor, multi-line scalar raise ValueError with a line number" c_bad_yaml
check "short hash is refused" c_short_hash
check "build.tree unknown is a problem; impeccable unknown is not" c_tree_unknown
check "how must be generated, faked-in-browser or live" c_how
check "judge_saw none stands alone" c_saw
check "forbidden content is refused" c_forbidden
check "schema and unknown top-level keys" c_schema_and_extra
check "context_path" c_context_path
check "constants" c_constants
exit "$fail"
