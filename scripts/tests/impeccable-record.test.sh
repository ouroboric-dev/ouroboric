#!/usr/bin/env bash
# Tests for impeccable-record.py.   scripts/tests/impeccable-record.test.sh
# Each case builds a folder that looks like a repo where Impeccable wrote reports, then runs the script on it.
# The operator is "alice" (CHECK_REPOS_OPERATOR), whose home is /home/alice.
# shellcheck disable=SC2329,SC2016  # the case functions are called by check; the texts hold literal backticks
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../impeccable-record.py"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
TREE=74c21c9f0e1a2b3c4d5e6f708192a3b4c5d6e7f8
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
run() { CHECK_REPOS_OPERATOR=alice HOME=/home/alice python3 -I "$S" "$@"; }

# report <repo> <kind> <name> <closed: yes|no> <extra body line>: a report as Impeccable writes it, made in a repo
# that lived at /home/alice/work/app.
report() {
  local d="$1/.impeccable/$2"
  mkdir -p "$d"
  printf '# Written by Impeccable: local runtime state, never committed.\n*\n!ignore.md\n' >"$d/.gitignore"
  {
    printf -- '---\ntarget: critique the page\ntotal_score: 24\n'
    printf 'target_identity: "file:/home/alice/work/app/page/page.html"\n'
    printf 'target_path: /home/alice/work/app/page/page.html\n'
    printf 'timestamp: 2026-12-11T22-09-03Z\n'
    [ "$4" = yes ] && printf 'closed: true\n'
    printf -- '---\n# Critique\n\nSee `/home/alice/work/app/page/page.js:12` and `/home/alice/notes/x.md`.\n%s\n' "$5"
  } >"$d/$3"
}

c_records() {
  local r="$T/records"; report "$r" critique 2026-12-11T22-09-03Z__page.md yes ''
  local out; out="$(run --tree "$TREE" --from-root /home/alice/work/app "$r")" || return 1
  local f="$r/.impeccable/records/critique/2026-12-11T22-09-03Z__page.md"
  [ "$out" = "recorded .impeccable/records/critique/2026-12-11T22-09-03Z__page.md" ] && [ -f "$f" ] \
    && grep -q '^target_path: page/page.html$' "$f" \
    && grep -q '^target_identity: "file:page/page.html"$' "$f" \
    && grep -qF '`page/page.js:12`' "$f" && grep -qF '`~/notes/x.md`' "$f" \
    && ! grep -q 'closed' "$f" && ! grep -qiw alice "$f"
}
c_keeps() {
  local r="$T/keeps"; report "$r" audit a.md no ''
  run --tree "$TREE" --from-root /home/alice/work/app "$r" >/dev/null || return 1
  local f="$r/.impeccable/records/audit/a.md"; printf 'hand edit\n' >>"$f"
  local before; before="$(cat "$f")"
  local out; out="$(run --from-root /home/alice/work/app "$r")" || return 1
  [ "$out" = "kept .impeccable/records/audit/a.md" ] && [ "$(cat "$f")" = "$before" ]
}
c_refuses() {
  local r="$T/refuses"; report "$r" critique b.md no 'Seen on /srv/alice/build too.'
  local out rc; out="$(run --tree "$TREE" --from-root /home/alice/work/app "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "REFUSED .impeccable/critique/b.md: the record would name the operator" ] \
    && [ ! -e "$r/.impeccable/records/critique/b.md" ]
}
c_not_reports() {
  local r="$T/notreports"; report "$r" critique c.md no ''
  printf '# ignore\n' >"$r/.impeccable/critique/ignore.md"
  run --tree "$TREE" --from-root /home/alice/work/app "$r" >/dev/null || return 1
  [ ! -e "$r/.impeccable/records/critique/ignore.md" ] && [ ! -e "$r/.impeccable/records/critique/.gitignore" ]
}
c_check() {
  local r="$T/check"; report "$r" critique d.md no ''
  local out rc; out="$(run --check --from-root /home/alice/work/app "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "MISSING .impeccable/critique/d.md" ] && [ ! -e "$r/.impeccable/records" ] || return 1
  run --tree "$TREE" --from-root /home/alice/work/app "$r" >/dev/null || return 1
  out="$(run --check --from-root /home/alice/work/app "$r")"
}
c_from() {
  local src="$T/from-src" dst="$T/from-dst"; report "$src" audit e.md no ''; mkdir -p "$dst"
  run --tree "$TREE" --from "$src" --from-root /home/alice/work/app "$dst" >/dev/null || return 1
  [ -f "$dst/.impeccable/records/audit/e.md" ] && [ ! -e "$src/.impeccable/records" ]
}
c_root_default() {
  # Without --from-root, the repo's paths are those of the folder the reports are read from.
  local r="$T/rootdefault"; report "$r" critique f.md no ''
  sed -i "s#/home/alice/work/app#$r#g" "$r/.impeccable/critique/f.md"
  run --tree "$TREE" "$r" >/dev/null || return 1
  grep -q '^target_path: page/page.html$' "$r/.impeccable/records/critique/f.md"
}

# gitrepo <dir>: a repo with one commit; sets C (the commit) and TR (its tree).
gitrepo() {
  mkdir -p "$1" && git -C "$1" init -q && git -C "$1" config user.name test && git -C "$1" config user.email test@example.invalid \
    && printf 'x\n' >"$1/f" && git -C "$1" add f && git -C "$1" -c commit.gpgsign=false commit -q -m one \
    && C="$(git -C "$1" rev-parse HEAD)" && TR="$(git -C "$1" rev-parse 'HEAD^{tree}')"
}
nothing_written() { [ ! -e "$1/.impeccable/records" ]; }

c_no_context() {
  local r="$T/noctx"; report "$r" critique x.md no ''
  local out rc; out="$(run --from-root /home/alice/work/app "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "NO CONTEXT .impeccable/critique/x.md" ] && nothing_written "$r"
}
c_flags() {
  local r="$T/flags"; gitrepo "$r"; report "$r" critique x.md no ''
  local out rc; out="$(run --commit HEAD --runs r1,r2 --state waiting=live --state gone=generated,since=1d,last_visit=v1 \
    --scope s --impeccable 4.13.8 --judge-saw unknown --from-root /home/alice/work/app "$r")"; rc=$?
  local t12="${TR:0:12}" f="$r/.impeccable/records/critique/x.md"
  [ "$rc" = 0 ] && [ "$out" = "recorded .impeccable/records/critique/x.md
TAG judged/$t12 $C: scripts/as-bot.sh flags git push origin $C:refs/tags/judged/$t12" ] || { echo "$out"; return 1; }
  local sc="$f.context.yaml"
  grep -qx "  tree: $TR" "$sc" && grep -qx "  commit: $C" "$sc" && grep -Fqx '  runs: [r1, r2]' "$sc" \
    && grep -qx '    waiting: {how: live}' "$sc" && grep -qx '    gone: {how: generated, since: 1d, last_visit: v1}' "$sc" \
    && grep -Fqx 'judge_saw: [unknown]' "$sc" && grep -qx 'impeccable: 4.13.8' "$sc"
}
c_tag_origin() {
  local r="$T/tagorigin"; gitrepo "$r"; git -C "$r" remote add origin https://example.invalid/org/my-repo.git
  report "$r" critique x.md no ''
  local out; out="$(run --commit "$C" --from-root /home/alice/work/app "$r")" || return 1
  printf '%s\n' "$out" | grep -qF "TAG judged/${TR:0:12} $C: scripts/as-bot.sh my-repo git push origin"
}
c_commit_forms() {
  local r="$T/commitforms"; gitrepo "$r"; report "$r" critique x.md no ''
  local out rc
  out="$(run --commit HEAD --tree "$TREE" --from-root /home/alice/work/app "$r")"; rc=$?
  [ "$rc" = 1 ] && printf '%s\n' "$out" | grep -q '^BAD CONTEXT .impeccable/critique/x.md: ' && nothing_written "$r" || return 1
  out="$(run --commit abc123 --from-root /home/alice/work/app "$r")"; rc=$?
  [ "$rc" = 1 ] && printf '%s\n' "$out" | grep -q '^BAD CONTEXT ' && nothing_written "$r" || return 1
  # an unresolved full hash, with a tree: written, no TAG line
  out="$(run --commit "$TREE" --tree "$TREE" --from-root /home/alice/work/app "$r")" || return 1
  [ "$out" = "recorded .impeccable/records/critique/x.md" ]
}
c_two_reports() {
  local r="$T/two"; report "$r" critique a.md no ''; report "$r" critique b.md no ''
  local out rc; out="$(run --tree "$TREE" --from-root /home/alice/work/app "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "NO CONTEXT .impeccable/critique/a.md: more than one new report: name one with --report
NO CONTEXT .impeccable/critique/b.md: more than one new report: name one with --report" ] && nothing_written "$r" || return 1
  out="$(run --tree "$TREE" --report b.md --from-root /home/alice/work/app "$r")" || return 1
  [ "$out" = "recorded .impeccable/records/critique/b.md" ] && [ ! -e "$r/.impeccable/records/critique/a.md" ]
}
c_judging() {
  local r="$T/judgrepo" j="$T/judgdir"; mkdir -p "$r"; report "$j/build" critique a.md no ''; report "$j/build" critique b.md no ''
  cat >"$j/judging.yaml" <<EOT
kind: critique
build:
  tree: $TREE
subject:
  fixture: waiting-contract-gate/1
  states:
    waiting: {how: generated, since: 1d15h, last_visit: at-plan-gate}
scope: "s/1"
impeccable: 4.13.8
judge_saw: [none]
brief: "v1"
EOT
  local out; out="$(run --judging "$j" --note 'Both after.' "$r")" || { echo "$out"; return 1; }
  local n=0 x
  for x in a b; do
    local sc="$r/.impeccable/records/critique/$x.md.context.yaml"
    grep -qx "  tree: $TREE" "$sc" && grep -qx '  fixture: waiting-contract-gate/1' "$sc" \
      && grep -qx '    waiting: {how: generated, since: 1d15h, last_visit: at-plan-gate}' "$sc" \
      && grep -Fqx 'judge_saw: [none]' "$sc" && grep -q '^note: "Both after\."$' "$sc" && ! grep -q brief "$sc" && n=$((n + 1))
  done
  [ "$n" = 2 ] && [ "$(printf '%s\n' "$out" | grep -c '^recorded ')" = 2 ] || return 1
  # a flag overrides the file; a kind that is not the report's folder is bad
  report "$j/build" audit c.md no ''
  out="$(run --judging "$j" --judge-saw memory --report c.md "$r")"
  printf '%s\n' "$out" | grep -q '^BAD CONTEXT .impeccable/audit/c.md: .*kind' && [ ! -e "$r/.impeccable/records/audit/c.md" ]
}
c_context_for() {
  local r="$T/ctxfor"; report "$r" critique x.md no ''
  run --tree "$TREE" --from-root /home/alice/work/app "$r" >/dev/null || return 1
  local sc="$r/.impeccable/records/critique/x.md.context.yaml"; rm -f -- "$sc"
  local out; out="$(run --context-for .impeccable/records/critique/x.md --tree "$TREE" --scope first "$r")" || return 1
  [ "$out" = "recorded .impeccable/records/critique/x.md.context.yaml" ] && [ -f "$sc" ] || return 1
  local before; before="$(cat "$sc")"
  out="$(run --context-for "$r/.impeccable/records/critique/x.md" --tree "$TREE" --scope second "$r")" || return 1
  [ "$out" = "kept .impeccable/records/critique/x.md.context.yaml" ] && [ "$(cat "$sc")" = "$before" ] || return 1
  # with a commit that resolves, the TAG line follows recorded; kept prints no TAG
  local g="$T/ctxfor-git"; gitrepo "$g"; report "$g" critique x.md no ''
  run --tree "$TR" --from-root /home/alice/work/app "$g" >/dev/null || return 1
  rm -f -- "$g/.impeccable/records/critique/x.md.context.yaml"
  out="$(run --context-for .impeccable/records/critique/x.md --commit HEAD "$g")" || return 1
  local t12="${TR:0:12}"
  [ "$out" = "recorded .impeccable/records/critique/x.md.context.yaml
TAG judged/$t12 $C: scripts/as-bot.sh ctxfor-git git push origin $C:refs/tags/judged/$t12" ] || { echo "$out"; return 1; }
  out="$(run --context-for .impeccable/records/critique/x.md --commit HEAD "$g")" || return 1
  [ "$out" = "kept .impeccable/records/critique/x.md.context.yaml" ]
}
c_bad_flags() {
  local r="$T/badflags"; report "$r" critique x.md no ''
  local out rc; out="$(run --tree "$TREE" --state waiting=mocked --from-root /home/alice/work/app "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "BAD CONTEXT .impeccable/critique/x.md: subject.states.waiting.how: not one of generated, faked-in-browser, live" ] \
    && nothing_written "$r" || return 1
  out="$(run --tree "$TREE" --compares-with nope.md --from-root /home/alice/work/app "$r")"; rc=$?
  [ "$rc" = 1 ] && printf '%s\n' "$out" | grep -q '^BAD CONTEXT .*compares_with' && nothing_written "$r"
}
c_compares_with() {
  local r="$T/cmp"; report "$r" critique a.md no ''; report "$r" critique b.md no ''
  run --tree "$TREE" --report a.md --from-root /home/alice/work/app "$r" >/dev/null || return 1
  run --tree "$TREE" --report b.md --compares-with a.md --from-root /home/alice/work/app "$r" >/dev/null || return 1
  grep -q '^compares_with: \[a.md\]$' "$r/.impeccable/records/critique/b.md.context.yaml"
}
c_refuses_operator() {
  local r="$T/refop"; report "$r" critique x.md no ''
  local out rc; out="$(run --tree "$TREE" --note 'seen by alice' --from-root /home/alice/work/app "$r")"; rc=$?
  [ "$rc" = 1 ] && printf '%s\n' "$out" | grep -q '^REFUSED .impeccable/critique/x.md: ' && nothing_written "$r"
}
c_one_bad_not_all() {
  local r="$T/onebad"; report "$r" critique a.md no ''; report "$r" audit b.md no ''
  local j="$T/onebad-j"; mkdir -p "$j"; rm -rf -- "$j"; mkdir -p "$j/build"; cp -r "$r/.impeccable" "$j/build/.impeccable"
  printf 'kind: critique\nbuild:\n  tree: %s\n' "$TREE" >"$j/judging.yaml"
  local out rc; out="$(run --judging "$j" "$r")"; rc=$?
  [ "$rc" = 1 ] && [ -f "$r/.impeccable/records/critique/a.md.context.yaml" ] && [ ! -e "$r/.impeccable/records/audit/b.md" ] \
    && printf '%s\n' "$out" | grep -q '^BAD CONTEXT .impeccable/audit/b.md'
}

check "records a report: repo paths relative, home paths with ~, no closed line, no operator" c_records
check "never rewrites a record that exists" c_keeps
check "refuses a record that would still name the operator, and writes nothing" c_refuses
check "ignore.md and .gitignore are not reports" c_not_reports
check "--check fails on a report with no record, writes nothing, then passes" c_check
check "--from reads reports from another checkout" c_from
check "without --from-root, the repo's paths are the source folder's" c_root_default
check "a new report with no context: NO CONTEXT, nothing written" c_no_context
check "context flags write the record and a sidecar, then print the TAG line" c_flags
check "the TAG line names the repo from origin" c_tag_origin
check "--commit: a resolving commit gives the tree; a clash or a short hash is BAD CONTEXT" c_commit_forms
check "two new reports with flags and no --report: NO CONTEXT, nothing written; --report names one" c_two_reports
check "--judging records every report with the folder's context, and --note goes to each" c_judging
check "--context-for writes a missing sidecar and keeps an existing one" c_context_for
check "a bad flag is BAD CONTEXT with the message, nothing written" c_bad_flags
check "--compares-with names an existing record" c_compares_with
check "a note that names the operator is REFUSED, nothing written" c_refuses_operator
check "a bad report does not stop the others" c_one_bad_not_all
exit "$fail"
