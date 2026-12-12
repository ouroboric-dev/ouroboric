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
  local out; out="$(run --from-root /home/alice/work/app "$r")" || return 1
  local f="$r/.impeccable/records/critique/2026-12-11T22-09-03Z__page.md"
  [ "$out" = "recorded .impeccable/records/critique/2026-12-11T22-09-03Z__page.md" ] && [ -f "$f" ] \
    && grep -q '^target_path: page/page.html$' "$f" \
    && grep -q '^target_identity: "file:page/page.html"$' "$f" \
    && grep -qF '`page/page.js:12`' "$f" && grep -qF '`~/notes/x.md`' "$f" \
    && ! grep -q 'closed' "$f" && ! grep -qiw alice "$f"
}
c_keeps() {
  local r="$T/keeps"; report "$r" audit a.md no ''
  run --from-root /home/alice/work/app "$r" >/dev/null || return 1
  local f="$r/.impeccable/records/audit/a.md"; printf 'hand edit\n' >>"$f"
  local before; before="$(cat "$f")"
  local out; out="$(run --from-root /home/alice/work/app "$r")" || return 1
  [ "$out" = "kept .impeccable/records/audit/a.md" ] && [ "$(cat "$f")" = "$before" ]
}
c_refuses() {
  local r="$T/refuses"; report "$r" critique b.md no 'Seen on /srv/alice/build too.'
  local out rc; out="$(run --from-root /home/alice/work/app "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "REFUSED .impeccable/critique/b.md: the record would name the operator" ] \
    && [ ! -e "$r/.impeccable/records/critique/b.md" ]
}
c_not_reports() {
  local r="$T/notreports"; report "$r" critique c.md no ''
  printf '# ignore\n' >"$r/.impeccable/critique/ignore.md"
  run --from-root /home/alice/work/app "$r" >/dev/null || return 1
  [ ! -e "$r/.impeccable/records/critique/ignore.md" ] && [ ! -e "$r/.impeccable/records/critique/.gitignore" ]
}
c_check() {
  local r="$T/check"; report "$r" critique d.md no ''
  local out rc; out="$(run --check --from-root /home/alice/work/app "$r")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "MISSING .impeccable/critique/d.md" ] && [ ! -e "$r/.impeccable/records" ] || return 1
  run --from-root /home/alice/work/app "$r" >/dev/null || return 1
  out="$(run --check --from-root /home/alice/work/app "$r")"
}
c_from() {
  local src="$T/from-src" dst="$T/from-dst"; report "$src" audit e.md no ''; mkdir -p "$dst"
  run --from "$src" --from-root /home/alice/work/app "$dst" >/dev/null || return 1
  [ -f "$dst/.impeccable/records/audit/e.md" ] && [ ! -e "$src/.impeccable/records" ]
}
c_root_default() {
  # Without --from-root, the repo's paths are those of the folder the reports are read from.
  local r="$T/rootdefault"; report "$r" critique f.md no ''
  sed -i "s#/home/alice/work/app#$r#g" "$r/.impeccable/critique/f.md"
  run "$r" >/dev/null || return 1
  grep -q '^target_path: page/page.html$' "$r/.impeccable/records/critique/f.md"
}

check "records a report: repo paths relative, home paths with ~, no closed line, no operator" c_records
check "never rewrites a record that exists" c_keeps
check "refuses a record that would still name the operator, and writes nothing" c_refuses
check "ignore.md and .gitignore are not reports" c_not_reports
check "--check fails on a report with no record, writes nothing, then passes" c_check
check "--from reads reports from another checkout" c_from
check "without --from-root, the repo's paths are the source folder's" c_root_default
exit "$fail"
