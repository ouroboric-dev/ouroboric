#!/usr/bin/env bash
# Tests for lab-graph.py.   scripts/tests/lab-graph.test.sh
# shellcheck disable=SC2329  # the case functions are called by check
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
SRC="$SCRIPTS/testdata/lab-graph/voluspa"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
LAB() { python3 -I "$SCRIPTS/lab-graph.py" "$@"; }

check "it writes the library manifest and the graph" bash -c "
  python3 -I '$SCRIPTS/lab-graph.py' --voluspa '$SRC' --out '$T/lab' >/dev/null &&
  grep -qx 'name: lab' '$T/lab/library.yaml' && grep -q 'levels: \[graphs, loops, steps\]' '$T/lab/library.yaml' &&
  test -f '$T/lab/graphs/software/graph.yaml'"
check "the graph differs from the source only in the header and the three added parameters" bash -c "
  d=\$(diff <(grep -v '^#' '$SRC/graphs/software/graph.yaml') <(grep -v '^#' '$T/lab/graphs/software/graph.yaml') | grep '^[<>]')
  [ \$(printf '%s\n' \"\$d\" | grep -c '^<') -eq 0 ] && [ \$(printf '%s\n' \"\$d\" | grep -c '^>') -eq 3 ] &&
  printf '%s\n' \"\$d\" | grep -q '^>   implement-loop: {kind: loop, default: jormungandr/implement, sets: tasks.implement.loop}' &&
  printf '%s\n' \"\$d\" | grep -q '^>   attempts: {kind: count, default: 3, min: 1, max: 10, sets: tasks.implement.attempts}' &&
  printf '%s\n' \"\$d\" | grep -q '^>   reviewers: {kind: steps, default: \[jormungandr/spec-compliance, jormungandr/simplicity, jormungandr/quality\], sets: tasks.implement.reviewers}'"
check "the header says it is generated and from which graph" bash -c "head -3 '$T/lab/graphs/software/graph.yaml' | grep -qi 'generated' && head -3 '$T/lab/graphs/software/graph.yaml' | grep -q 'voluspa/software'"
check "a second run changes nothing" bash -c "
  a=\$(cd '$T/lab' && find . -type f | sort | xargs sha256sum)
  python3 -I '$SCRIPTS/lab-graph.py' --voluspa '$SRC' --out '$T/lab' >/dev/null
  b=\$(cd '$T/lab' && find . -type f | sort | xargs sha256sum); [ \"\$a\" = \"\$b\" ]"
check "the output names no absolute path of the source" bash -c "! grep -rq '$SRC' '$T/lab'"
check "a source with no nodes line is refused" bash -c "
  mkdir -p '$T/bad/graphs/software' && printf 'name: software\n' > '$T/bad/graphs/software/graph.yaml' && printf 'name: voluspa\nlevels: [graphs]\n' > '$T/bad/library.yaml'
  ! python3 -I '$SCRIPTS/lab-graph.py' --voluspa '$T/bad' --out '$T/lab2' 2>'$T/err' && grep -q 'nodes' '$T/err'"
check "a folder that holds something else is not overwritten" bash -c "
  mkdir -p '$T/other' && echo x > '$T/other/keep.txt'
  ! python3 -I '$SCRIPTS/lab-graph.py' --voluspa '$SRC' --out '$T/other' 2>/dev/null && test -f '$T/other/keep.txt'"
check "the operator's copies under loops/ and steps/ survive a second run" bash -c "
  mkdir -p '$T/lab/loops/mine' && echo x > '$T/lab/loops/mine/loop.yaml'
  python3 -I '$SCRIPTS/lab-graph.py' --voluspa '$SRC' --out '$T/lab' >/dev/null && test -f '$T/lab/loops/mine/loop.yaml'"
exit "$fail"
