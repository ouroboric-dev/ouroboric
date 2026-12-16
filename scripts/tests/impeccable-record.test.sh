#!/usr/bin/env bash
# Tests for impeccable-record.py.   scripts/tests/impeccable-record.test.sh
# Each case builds a folder that looks like a repo where Impeccable wrote reports, then runs the script on it.
# The operator is "alice" (CHECK_REPOS_OPERATOR), whose home is /home/alice.
# SHARD=<name>[,<name>…] runs only that section; unset runs all. A selection matching nothing fails at the end.
# Sections: records check index edges.
# shellcheck disable=SC2329,SC2016  # the case functions are called by check; the texts hold literal backticks
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../impeccable-record.py"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
SHARD_MATCHED=0
shard() { # NAME: true when SHARD is unset or names NAME; a match is recorded for the no-match failure at the end
  [ -z "${SHARD:-}" ] && return 0
  case ",$SHARD," in *",$1,"*) SHARD_MATCHED=1; return 0 ;; *) return 1 ;; esac
}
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
TAG judged/$t12 $C: git tag judged/$t12 $C && scripts/as-bot.sh flags git push origin refs/tags/judged/$t12" ] || { echo "$out"; return 1; }
  local sc="$f.context.yaml"
  grep -qx "  tree: $TR" "$sc" && grep -qx "  commit: $C" "$sc" && grep -Fqx '  runs: [r1, r2]' "$sc" \
    && grep -qx '    waiting: {how: live}' "$sc" && grep -qx '    gone: {how: generated, since: 1d, last_visit: v1}' "$sc" \
    && grep -Fqx 'judge_saw: [unknown]' "$sc" && grep -qx 'impeccable: 4.13.8' "$sc"
}
c_tag_origin() {
  local r="$T/tagorigin"; gitrepo "$r"; git -C "$r" remote add origin https://example.invalid/org/my-repo.git
  report "$r" critique x.md no ''
  local out; out="$(run --commit "$C" --from-root /home/alice/work/app "$r")" || return 1
  printf '%s\n' "$out" | grep -qF "TAG judged/${TR:0:12} $C: git tag judged/${TR:0:12} $C && scripts/as-bot.sh my-repo git push origin"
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
c_relative_record() {
  # --judging DIR: a path under DIR/build becomes relative to DIR/build, another path under DIR relative to DIR,
  # so the record holds no absolute path of the folder (which may sit under a scratchpad TMPDIR).
  local r="$T/judgrel" j="$T/judgrel-dir"; mkdir -p "$r"
  report "$j/build" critique a.md no \
    "Served from \`$j/fixture/waiting/proj/run.json\`, built in $j/build and judged in $j (blind).
It was built in $j/build. It was judged in $j."
  sed -i "s#/home/alice/work/app#$j/build#g" "$j/build/.impeccable/critique/a.md"
  printf 'kind: critique\nbuild:\n  tree: %s\n' "$TREE" >"$j/judging.yaml"
  run --judging "$j" "$r" >/dev/null || return 1
  local f="$r/.impeccable/records/critique/a.md"
  if ! { grep -q '^target_path: page/page.html$' "$f" && grep -qF '`page/page.js:12`' "$f" \
    && grep -qF 'Served from `fixture/waiting/proj/run.json`, built in . and judged in . (blind).' "$f" \
    && grep -qxF 'It was built in ./. It was judged in ./.' "$f" && ! grep -qF "$T" "$f"; }; then
    cat "$f"
    return 1
  fi
}
c_relative_realpath() {
  # --judging DIR given through a symlink (as /tmp is on some systems): a path by the folder's real path is
  # relative too, and the root is replaced only where a path starts, never inside a longer one
  local b="$T/realp" r="$T/realp-repo"; mkdir -p "$r" "$b/private$b/tmp/j"
  ln -s "private$b/tmp" "$b/tmp"
  local j="$b/tmp/j" real="$b/private$b/tmp/j"
  report "$j/build" critique a.md no "Seen at $real/build/page/page.js and at file://$real/build/page/x.html."
  sed -i "s#/home/alice/work/app#$real/build#g" "$j/build/.impeccable/critique/a.md"
  printf 'kind: critique\nbuild:\n  tree: %s\n' "$TREE" >"$j/judging.yaml"
  run --judging "$j" "$r" >/dev/null || return 1
  local f="$r/.impeccable/records/critique/a.md"
  if ! { grep -q '^target_path: page/page.html$' "$f" \
    && grep -qxF 'Seen at page/page.js and at file:page/x.html.' "$f" && ! grep -qF "$T" "$f"; }; then
    cat "$f"
    return 1
  fi
  # --from-root: a root inside a longer path stays as it is; a file:// URL of it becomes file:<relative>
  local o="$T/anchored"
  report "$o" critique a.md no 'Not ours: /mnt/srv/app/y; ours: /srv/app/z and file:///srv/app/w.html.'
  run --tree "$TREE" --from-root /srv/app "$o" >/dev/null || return 1
  f="$o/.impeccable/records/critique/a.md"
  grep -qxF 'Not ours: /mnt/srv/app/y; ours: z and file:w.html.' "$f" || { cat "$f"; return 1; }
}
c_judging_refuses_folder() {
  # a path of the folder that cleaning leaves (no boundary after it), or a scratchpad path: REFUSED, nothing written
  local r="$T/judgref" j="$T/judgref-dir" x out rc
  for x in "copied to $j-old/x" "kept in /tmp/claude-1000/scratchpad/x"; do
    mkdir -p "$r" "$j"
    printf 'kind: critique\nbuild:\n  tree: %s\n' "$TREE" >"$j/judging.yaml"
    report "$j/build" critique a.md no "$x"
    out="$(run --judging "$j" "$r")"; rc=$?
    [ "$rc" = 1 ] && [ "$out" = "REFUSED .impeccable/critique/a.md: the record would name the judging folder" ] \
      && [ ! -e "$r/.impeccable/records/critique/a.md" ] || { echo "$x: $rc $out"; return 1; }
  done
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
TAG judged/$t12 $C: git tag judged/$t12 $C && scripts/as-bot.sh ctxfor-git git push origin refs/tags/judged/$t12" ] || { echo "$out"; return 1; }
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

# Shared scaffold, made before any section so a section can run alone: rec() and SC(), which the check,
# index and edges sections use.
# rec <repo> <kind> <name> <timestamp> <total/max or ''> [flags]: make a report with that front matter, then record it.
rec() {
  local r="$1" k="$2" n="$3" ts="$4" sc="$5"; shift 5
  report "$r" "$k" "$n" no ''
  local f="$r/.impeccable/$k/$n"
  sed -i "s/^timestamp: .*/timestamp: $ts/" "$f"
  [ -n "$sc" ] && sed -i "s/^total_score: .*/total_score: ${sc%/*}\nmax_score: ${sc#*/}/" "$f"
  run --from-root /home/alice/work/app "$@" "$r"
}
SC() { printf '%s/.impeccable/records/%s/%s.context.yaml' "$1" "$2" "$3"; }

if shard records; then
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

fi

c_check_no_context() {
  local r="$T/chknoctx"; rec "$r" critique a.md 2026-12-12T17-43-55Z '' --tree "$TREE" --runs r1 >/dev/null || return 1
  rm -f -- "$(SC "$r" critique a.md)"
  run --index "$r" >/dev/null
  local out rc; out="$(run --check "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "NO CONTEXT .impeccable/records/critique/a.md" ]
}
c_check_bad() {
  local r="$T/chkbad"; rec "$r" critique a.md 2026-12-12T17-43-55Z '' --tree "$TREE" >/dev/null || return 1
  sed -i 's/^  tree: .*/  tree: 74c21c9/' "$(SC "$r" critique a.md)"
  run --index "$r" >/dev/null
  local out rc; out="$(run --check "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "BAD CONTEXT .impeccable/records/critique/a.md: build.tree: not a full 40-hex hash" ] || { echo "$out"; return 1; }
  # a sidecar that does not parse; a compares_with naming a record that is not there
  printf 'schema: [\n' >"$(SC "$r" critique a.md)"
  run --index "$r" >/dev/null
  out="$(run --check "$r")"; rc=$?
  [ "$rc" = 1 ] && printf '%s\n' "$out" | grep -q '^BAD CONTEXT .impeccable/records/critique/a.md: ' || return 1
  rec "$r" critique b.md 2026-12-12T18-14-53Z '' --tree "$TREE" >/dev/null || return 1
  sed -i 's/^schema: .*/&\ncompares_with: [gone.md]/' "$(SC "$r" critique b.md)"
  run --index "$r" >/dev/null
  out="$(run --check "$r")"
  printf '%s\n' "$out" | grep -q '^BAD CONTEXT .impeccable/records/critique/b.md: compares_with: gone.md'
}
c_check_refused() {
  local r="$T/chkref"; rec "$r" critique a.md 2026-12-12T17-43-55Z '' --tree "$TREE" >/dev/null || return 1
  printf 'note: "see claude.ai"\n' >>"$(SC "$r" critique a.md)"
  run --index "$r" >/dev/null
  local out rc; out="$(run --check "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "REFUSED .impeccable/records/critique/a.md: the context holds claude.ai" ]
}
c_check_compare() {
  local r="$T/chkcmp"
  rec "$r" critique a.md 2026-12-12T17-43-55Z '' --tree "$TREE" --runs r1 --state s=live --scope x >/dev/null || return 1
  rec "$r" critique b.md 2026-12-12T18-14-53Z '' --tree "$TREE" --runs r1 --state s=live --scope x --compares-with a.md >/dev/null || return 1
  run --check "$r" >/dev/null || return 1
  rec "$r" critique c.md 2026-12-12T19-00-00Z '' --tree "$TREE" --runs r2,r3 --state s=faked-in-browser,since=2h --scope x \
    --compares-with a.md >/dev/null || return 1
  local out rc; out="$(run --check "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "NOT COMPARABLE critique/c.md -> critique/a.md: subject.runs differ ([r2, r3] vs [r1])
NOT COMPARABLE critique/c.md -> critique/a.md: subject.states.s.how differ (faked-in-browser vs live)
NOT COMPARABLE critique/c.md -> critique/a.md: subject.states.s.since differ (2h vs absent)" ] || { echo "$out"; return 1; }
}
c_check_tree() {
  local r="$T/chktree"; gitrepo "$r"
  rec "$r" critique a.md 2026-12-12T17-43-55Z '' --commit HEAD >/dev/null || return 1
  local t12="${TR:0:12}" out rc
  out="$(run --check "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "UNTAGGED .impeccable/records/critique/a.md: git tag judged/$t12 $C && scripts/as-bot.sh chktree git push origin refs/tags/judged/$t12" ] || { echo "$out"; return 1; }
  git -C "$r" tag "judged/$t12"
  out="$(run --check "$r")" || { echo "$out"; return 1; }
  [ -z "$out" ] || return 1
  # a tree that is not the commit's
  sed -i "s/^  tree: .*/  tree: $TREE/" "$(SC "$r" critique a.md)"
  run --index "$r" >/dev/null
  out="$(run --check "$r")"; rc=$?
  [ "$rc" = 1 ] && printf '%s\n' "$out" | grep -q '^TREE MISMATCH .impeccable/records/critique/a.md: ' && ! printf '%s\n' "$out" | grep -q UNTAGGED
}
c_check_fresh_clone() {
  local r="$T/chkfresh"; gitrepo "$r"
  rec "$r" critique a.md 2026-12-12T17-43-55Z '' --commit HEAD >/dev/null || return 1
  sed -i "s/^  commit: .*/  commit: $TREE/" "$(SC "$r" critique a.md)"
  run --index "$r" >/dev/null
  local out; out="$(run --check "$r")" || { echo "$out"; return 1; }
  [ -z "$out" ]
}
c_index() {
  local r="$T/index"
  rec "$r" audit c.md 2026-12-11T09-00-00Z '' --tree "$TREE" >/dev/null || return 1
  rec "$r" critique a.md 2026-12-12T17-43-55Z 24/40 --tree "$TREE" --runs r1 --state waiting=live --state gone=faked-in-browser,last_visit=v1 \
    --scope x --judge-saw memory,earlier-report >/dev/null || return 1
  rec "$r" critique b.md 2026-12-12T18-14-53Z 27/40 --tree "$TREE" --runs r1 --state waiting=live --state gone=faked-in-browser,last_visit=v1 \
    --scope x --judge-saw none --compares-with a.md >/dev/null || return 1
  rec "$r" critique d.md 2026-12-13T08-00-00Z 30/40 --tree "$TREE" --fixture f/1 --runs r1 --state w=generated,since=1d --state z=generated,since=2h \
    --scope x --judge-saw none --compares-with a.md >/dev/null || return 1
  local want
  want="<!-- Generated by scripts/impeccable-record.py from the records and their sidecars. Do not edit. -->
# Impeccable records

| Date | Kind | Score | Build (tree, commit) | Subject | States | Judge saw | Compares with |
| --- | --- | --- | --- | --- | --- | --- | --- |
| [2026-12-11 09:00Z](audit/c.md) | audit | ? | 74c21c9 | | | | |
| [2026-12-12 17:43Z](critique/a.md) | critique | 24/40 | 74c21c9 | run r1 | waiting (live); gone (faked) (last visit not controlled) | memory, earlier-report ⚠ | |
| [2026-12-12 18:14Z](critique/b.md) | critique | 27/40 | 74c21c9 | run r1 | waiting (live); gone (faked) (last visit not controlled) | none | 17:43Z |
| [2026-12-13 08:00Z](critique/d.md) | critique | 30/40 | 74c21c9 | f/1, run r1 | w 1d, z 2h (generated) (last visit not controlled) | none | 2026-12-12 17:43Z |
"
  [ "$(cat "$r/.impeccable/records/README.md")" = "${want%$'\n'}" ] && [ "$(tail -c1 "$r/.impeccable/records/README.md" | wc -l)" = 1 ] || { cat "$r/.impeccable/records/README.md"; return 1; }
}
c_index_commit() {
  local r="$T/indexcommit"; gitrepo "$r"
  local fl=(--commit HEAD --runs 20261211-020655-265c40 --state waiting=live --state moved-on-gate=faked-in-browser
    --state stalled-2h=faked-in-browser --scope x --judge-saw "memory,earlier-report")
  rec "$r" critique a.md 2026-12-12T17-43-55Z 24/40 "${fl[@]}" >/dev/null || return 1
  rec "$r" critique b.md 2026-12-12T18-14-53Z 27/40 "${fl[@]}" --compares-with a.md >/dev/null || return 1
  local b="${TR:0:7} (${C:0:7})" st='waiting (live); moved-on-gate, stalled-2h (faked) (last visit not controlled)'
  local want="| [2026-12-12 17:43Z](critique/a.md) | critique | 24/40 | $b | run 20261211-020655-265c40 | $st | memory, earlier-report ⚠ | |
| [2026-12-12 18:14Z](critique/b.md) | critique | 27/40 | $b | run 20261211-020655-265c40 | $st | memory, earlier-report ⚠ | 17:43Z |"
  [ "$(tail -n 2 "$r/.impeccable/records/README.md")" = "$want" ] || { cat "$r/.impeccable/records/README.md"; return 1; }
}
c_stale() {
  local r="$T/stale"; rec "$r" critique a.md 2026-12-12T17-43-55Z '' --tree "$TREE" >/dev/null || return 1
  run --check "$r" || return 1
  printf 'hand edit\n' >>"$r/.impeccable/records/README.md"
  local out rc; out="$(run --check "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "STALE INDEX .impeccable/records/README.md" ] || return 1
  out="$(run --index "$r")" && [ "$out" = "recorded .impeccable/records/README.md" ] || return 1
  run --check "$r" || return 1
  out="$(run --index "$r")" && [ -z "$out" ] || return 1
  rm -f -- "$r/.impeccable/records/README.md"
  out="$(run --check "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "STALE INDEX .impeccable/records/README.md" ]
}
c_no_records_no_index() {
  local r="$T/noindex"; mkdir -p "$r"
  run --check "$r" && run --index "$r" >/dev/null && [ ! -e "$r/.impeccable/records" ]
}

if shard check; then
check "--check: a record without a sidecar is NO CONTEXT" c_check_no_context
check "--check: a sidecar that breaks a rule or does not parse is BAD CONTEXT" c_check_bad
check "--check: forbidden content in a sidecar is REFUSED" c_check_refused
check "--check: compares_with a record that differs is NOT COMPARABLE, one line per field" c_check_compare
check "--check: tree mismatch, untagged, and a tag" c_check_tree
check "--check: a commit that does not resolve is neither untagged nor a mismatch" c_check_fresh_clone

fi

c_tag_command_clears_check() {
  # The printed command, run in the repo with a fake as-bot.sh (which drops the repo word and runs the rest), pushes
  # the tag to a bare origin and leaves --check with no UNTAGGED.
  local r="$T/tagrun" o="$T/tagrun-origin.git"; gitrepo "$r"; git init -q --bare "$o"; git -C "$r" remote add origin "$o"
  mkdir -p "$r/scripts"
  printf '#!/usr/bin/env bash\nshift\nexec "$@"\n' >"$r/scripts/as-bot.sh"; chmod +x "$r/scripts/as-bot.sh"
  rec "$r" critique a.md 2026-12-12T17-43-55Z '' --commit HEAD >"$T/tagrun-out" || return 1
  local cmd; cmd="$(sed -n 's/^TAG [^:]*: //p' "$T/tagrun-out")"
  [ -n "$cmd" ] || return 1
  local out; out="$(run --check "$r")"; [ "$out" = "UNTAGGED .impeccable/records/critique/a.md: $cmd" ] || { echo "$out"; return 1; }
  (cd "$r" && bash -c "$cmd") >/dev/null 2>&1 || return 1
  git -C "$o" rev-parse --verify -q "refs/tags/judged/${TR:0:12}" >/dev/null || return 1
  out="$(run --check "$r")" || { echo "$out"; return 1; }
  ! printf '%s\n' "$out" | grep -q UNTAGGED
}
c_judging_missing() {
  local r="$T/judgmiss"; report "$r" critique x.md no ''
  local out rc; out="$(run --judging "$T/judgmiss-nodir" "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "MISSING $T/judgmiss-nodir/judging.yaml" ] && nothing_written "$r" || return 1
  mkdir -p "$T/judgmiss-d"; printf 'schema: [\n' >"$T/judgmiss-d/judging.yaml"
  out="$(run --judging "$T/judgmiss-d" "$r")"; rc=$?
  [ "$rc" = 1 ] && printf '%s\n' "$out" | grep -q "^BAD CONTEXT $T/judgmiss-d/judging.yaml: " && nothing_written "$r"
}
c_context_for_not_record() {
  local r="$T/ctxnot"; report "$r" critique x.md no ''
  run --tree "$TREE" --from-root /home/alice/work/app "$r" >/dev/null || return 1
  local rec=.impeccable/records/critique p out rc
  for p in "$rec/x.md.context.yaml" "$rec/ignore.md" "$rec/x.txt"; do
    out="$(run --context-for "$p" --tree "$TREE" "$r")"; rc=$?
    [ "$rc" = 1 ] && [ "$out" = "BAD CONTEXT $p: not a record" ] || { echo "$p: $out"; return 1; }
  done
}
c_orphan_sidecar() {
  local r="$T/orphan"; report "$r" critique x.md no ''
  run --tree "$TREE" --from-root /home/alice/work/app "$r" >/dev/null || return 1
  local f="$r/.impeccable/records/critique/x.md"; rm -f -- "$f"
  local before; before="$(cat "$f.context.yaml")"
  local out rc; out="$(run --tree "$TREE" --scope other --from-root /home/alice/work/app "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "kept .impeccable/records/critique/x.md.context.yaml
BAD CONTEXT .impeccable/records/critique/x.md: a sidecar exists without its record" ] || { echo "$out"; return 1; }
  [ ! -e "$f" ] && [ "$(cat "$f.context.yaml")" = "$before" ]
}
c_check_index_together() {
  local r="$T/chkidx"; report "$r" critique x.md no ''
  local out rc; out="$(run --check --index "$r" 2>/dev/null)"; rc=$?
  [ "$rc" = 2 ] && [ -z "$out" ] && nothing_written "$r"
}

if shard index; then
check "the index: rows in time order with every cell" c_index
check "the index: a build with a commit, and the design's two-name faked group" c_index_commit
check "a hand-edited or missing index is STALE INDEX; --index fixes it" c_stale
check "no records: no index, --check passes" c_no_records_no_index

fi

if shard edges; then
check "the printed tag command pushes the tag to origin and --check then passes" c_tag_command_clears_check
check "--judging with a missing folder or judging.yaml: MISSING or BAD CONTEXT, exit 1" c_judging_missing
check "--judging: paths under the folder become relative to build/ or to the folder" c_relative_record
check "--judging: the folder's real path is a root too; a root is replaced only where a path starts" c_relative_realpath
check "--judging: a record that would still name the folder or a scratchpad path is REFUSED" c_judging_refuses_folder
check "--context-for names a record: a sidecar, ignore.md or a non-.md file is BAD CONTEXT" c_context_for_not_record
check "an orphan sidecar is kept, and the report is BAD CONTEXT" c_orphan_sidecar
check "--check with --index is a usage error" c_check_index_together

fi

if [ -n "${SHARD:-}" ] && [ "$SHARD_MATCHED" -eq 0 ]; then echo "FAIL SHARD=$SHARD matches no section of this test"; fail=1; fi
exit "$fail"
