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

# not_comparable on two copies of the canonical context, changed case by case.
c_same() {
  py "
a = ic.loads(open(sys.argv[1]).read()); b = ic.loads(open(sys.argv[1]).read())
b['build'] = {'tree': '1' * 40}; b['judge_saw'] = ['memory', 'earlier-report']; a['judge_saw'] = ['unknown']
assert ic.not_comparable('critique', a, 'critique', b) == [], ic.not_comparable('critique', a, 'critique', b)" "$T/canon.yaml"
}
c_kind() {
  py "
a = ic.loads(open(sys.argv[1]).read())
r = ic.not_comparable('critique', a, 'audit', a); assert r == ['kind'], r" "$T/canon.yaml"
}
c_runs() {
  # 22-09-03Z judged one run (the 24); 02-04-13Z judged three (the 26).
  py "
a = ic.loads(open(sys.argv[1]).read()); b = ic.loads(open(sys.argv[1]).read())
a['subject']['runs'] = ['20261209-014714-8f75c8']
b['subject']['runs'] = ['20261211-020655-265c40', '20261212-015000-350025', '20261209-014714-8f75c8']
r = ic.not_comparable('critique', a, 'critique', b); assert 'subject.runs' in r, r
b['subject']['runs'] = ['20261209-014714-8f75c8']; assert ic.not_comparable('critique', a, 'critique', b) == []
a['subject']['runs'] = ['x', 'y']; b['subject']['runs'] = ['y', 'x']
assert ic.not_comparable('critique', a, 'critique', b) == ['subject.runs']
a['subject']['runs'] = 'unknown'; b['subject']['runs'] = 'unknown'
assert ic.not_comparable('critique', a, 'critique', b) == ['subject.runs']
a['subject']['runs'] = ['unknown']; b['subject']['runs'] = ['unknown']
assert ic.not_comparable('critique', a, 'critique', b) == ['subject.runs']" "$T/canon.yaml"
}
c_unknown() {
  py "
a = ic.loads(open(sys.argv[1]).read()); b = ic.loads(open(sys.argv[1]).read())
b['impeccable'] = 'unknown'
assert ic.not_comparable('critique', a, 'critique', b) == ['impeccable']
assert ic.not_comparable('critique', b, 'critique', a) == ['impeccable']
assert ic.not_comparable('critique', b, 'critique', b) == ['impeccable']
a = ic.loads(open(sys.argv[1]).read()); b = ic.loads(open(sys.argv[1]).read())
a['subject']['states'] = 'unknown'
assert ic.not_comparable('critique', a, 'critique', b) == ['subject.states']
assert ic.not_comparable('critique', b, 'critique', a) == ['subject.states']" "$T/canon.yaml"
}
c_absent() {
  py "
a = ic.loads(open(sys.argv[1]).read()); b = ic.loads(open(sys.argv[1]).read())
del a['subject']['states']['waiting']['since']; del b['subject']['states']['waiting']['since']
assert ic.not_comparable('critique', a, 'critique', b) == []
del b['scope']; del a['scope']
assert ic.not_comparable('critique', a, 'critique', b) == []
b = ic.loads(open(sys.argv[1]).read())
r = ic.not_comparable('critique', a, 'critique', b); assert r == ['subject.states.waiting.since', 'scope'], r
r = ic.not_comparable('critique', b, 'critique', a); assert r == ['subject.states.waiting.since', 'scope'], r" "$T/canon.yaml"
}
c_last_visit() {
  py "
a = ic.loads(open(sys.argv[1]).read()); b = ic.loads(open(sys.argv[1]).read())
b['subject']['states']['waiting']['last_visit'] = 'at-spec-gate'
r = ic.not_comparable('critique', a, 'critique', b); assert r == ['subject.states.waiting.last_visit'], r" "$T/canon.yaml"
}
c_order() {
  py "
a = ic.loads(open(sys.argv[1]).read()); b = ic.loads(open(sys.argv[1]).read())
S = b['subject']['states']
S['waiting']['how'] = 'live'; S['stalled-2h']['how'] = 'live'
S['waiting']['since'] = '1d'; S['moved-on-gate']['since'] = '1d'
S['waiting']['last_visit'] = 'x'
b['subject']['fixture'] = 'other/1'; b['subject']['runs'] = ['r']
b['subject']['fixture_source'] = '2' * 40; b['scope'] = 's'; b['impeccable'] = '5'
r = ic.not_comparable('audit', a, 'critique', b)
want = ['kind', 'subject.fixture', 'subject.runs', 'subject.states.stalled-2h.how', 'subject.states.waiting.how',
        'subject.states.moved-on-gate.since', 'subject.states.waiting.since',
        'subject.states.waiting.last_visit', 'subject.fixture_source', 'scope', 'impeccable']
assert r == want, (r, want)
# different state names: only subject.states, no per-state fields
del b['subject']['states']['waiting']; b['subject']['fixture'] = a['subject']['fixture']
r = ic.not_comparable('critique', a, 'critique', b)
assert 'subject.states' in r and not [x for x in r if x.startswith('subject.states.')], r" "$T/canon.yaml"
}
c_loads_spaces() {
  py "
c = ic.loads('a: x\nb:  [p, q]\nc:   plain\nd:  {how: live}\n')
assert c == {'a': 'x', 'b': ['p', 'q'], 'c': 'plain', 'd': {'how': 'live'}}, c"
}
c_state_name() {
  py "
c = ic.loads(open(sys.argv[1]).read())
c['subject']['states']['bad name'] = {'how': 'live'}
p = ic.problems(c, []); assert p == ['subject.states.bad name: not a valid state name'], p
c = ic.loads(open(sys.argv[1]).read())
c['subject']['states']['a/b'] = {'how': 'live'}
p = ic.problems(c, []); assert p == ['subject.states.a/b: not a valid state name'], p" "$T/canon.yaml"
}
c_how_missing() {
  py "
c = ic.loads(open(sys.argv[1]).read())
c['subject']['states']['waiting'] = {'since': '1d'}
p = ic.problems(c, []); assert p == ['subject.states.waiting.how: missing'], p" "$T/canon.yaml"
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
check "same context apart from build and judge_saw is comparable" c_same
check "a different kind is not comparable" c_kind
check "the 24 and the 26 differ in subject.runs; runs compare in order; unknown runs fail" c_runs
check "unknown on either side fails" c_unknown
check "absent on both sides is equal; absent on one side fails" c_absent
check "a different last_visit fails" c_last_visit
c_forbidden() {
  # forbidden(problem) tells the forbidden-content messages from the field problems.
  py "c = ic.loads(open(sys.argv[1]).read())
for note, want in [('seen by alice', 'names the operator'), ('claude.ai/x', 'holds claude.ai'), ('/tmp/claude-1/x', 'holds a scratchpad path'),
                   ('Claude-Session: x', 'holds a Claude-Session trailer'), ('1b4e28ba-2fa1-11d2-883f-0016d3cca427', 'holds a session id')]:
    c['note'] = note; p = ic.problems(c, ['alice']); assert p == [want], p; assert ic.forbidden(p[0])
assert not ic.forbidden('build.tree: required') and not ic.forbidden('judge_saw: none stands alone')" "$T/canon.yaml"
}
check "forbidden: the forbidden-content problems are told apart" c_forbidden
check "fields come in the design's order; different state names give subject.states alone" c_order
check "loads: more than one space after the colon" c_loads_spaces
check "problems: invalid state name" c_state_name
check "problems: state without how" c_how_missing
c_compare_args() {
  py "assert ic.compare_args(['a', 'b']) == ('a', 'b', False)
assert ic.compare_args(['--anyway', 'a', 'b']) == ('a', 'b', True)
assert ic.compare_args(['a', '--anyway', 'b']) == ('a', 'b', True)
assert ic.compare_args(['a']) is None and ic.compare_args(['a', 'b', 'c']) is None and ic.compare_args(['--anyway', 'a']) is None"
}
check "compare_args: --anyway anywhere, two records or None" c_compare_args
c_check_comparable() {
  # texts stay as they are, even when a path holds the words 'not comparable: '
  local d="$T/not comparable: x"; mkdir -p "$d/critique"
  : >"$d/critique/a.md"; : >"$d/critique/b.md"
  py "import io, contextlib
d = sys.argv[1] + '/critique/'
buf = io.StringIO()
try:
    with contextlib.redirect_stdout(buf): ic.check_comparable('critique', d + 'a.md', d + 'b.md', False)
    raise AssertionError('no exit')
except SystemExit as e:
    assert e.code == 1
assert buf.getvalue() == 'NOT COMPARABLE: no context for ' + d + 'a.md\\nNOT COMPARABLE: no context for ' + d + 'b.md\\n', buf.getvalue()
buf = io.StringIO()
with contextlib.redirect_stdout(buf): ic.check_comparable('critique', d + 'a.md', d + 'b.md', True)
assert buf.getvalue() == 'WARNING: no context for ' + d + 'a.md\\nWARNING: no context for ' + d + 'b.md\\n', buf.getvalue()" "$d"
}
check "check_comparable: texts are built once, a path with 'not comparable: ' is kept" c_check_comparable
exit "$fail"
