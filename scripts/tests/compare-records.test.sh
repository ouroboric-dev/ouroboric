#!/usr/bin/env bash
# Tests for compare-critiques.py and compare-audits.py: they compare only records whose sidecars compare.
# scripts/tests/compare-records.test.sh
# shellcheck disable=SC2329  # the case functions are called by check
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }

TREE=74c21c9f0e1a2b3c4d5e6f708192a3b4c5d6e7f8
SRC=9f3c1d2e7a4b5c6d7e8f9012a3b4c5d6e7f80912

# sidecar <runs> [scope]: a valid sidecar text.
sidecar() {
  cat <<EOT
schema: impeccable.record-context/v1
build:
  tree: $TREE
subject:
  fixture: waiting-contract-gate/1
  fixture_source: $SRC
  runs: [$1]
  states:
    waiting: {how: generated, since: 1d15h, last_visit: at-plan-gate}
scope: "${2:-graph-editor}"
impeccable: 4.13.8
judge_saw: [none]
EOT
}

# critique <file> <timestamp> <total> <heuristic score>
critique() {
  cat >"$1" <<EOT
---
timestamp: "$2"
total_score: $3
max_score: 40
target_identity: "page"
p0_count: 0
p1_count: 1
p2_count: 0
p3_count: 0
heuristics: [{"n": 1, "score": $4}, {"n": 2, "score": 3}]
---
# Critique

## All Findings

| ID | P | H | Where | What |
| --- | --- | --- | --- | --- |
| F1 | P1 | 1 | \`.gate-card\` | The waiting gate hides its age |
EOT
}

# audit <file> <timestamp> <total> <accessibility score>
audit() {
  cat >"$1" <<EOT
---
timestamp: "$2"
total_score: $3
max_score: 20
target: "page"
p0_count: 0
p1_count: 1
p2_count: 0
p3_count: 0
---
# Audit

| # | Dimension | Score | Note |
| --- | --- | --- | --- |
| 1 | Accessibility | $4 | ok |
| 2 | Performance | 4 | ok |

**[P1] Gate age is not announced**
- Location: \`.gate-card\`
- Category: Accessibility
EOT
}

mk() { # mk <kind> <name> <runs> -> record path in $T/<kind>/
  local kind="$1" name="$2" runs="$3"
  mkdir -p "$T/$kind"
  if [ "$kind" = critique ]; then critique "$T/$kind/$name.md" "$name" 27 "$4"; else audit "$T/$kind/$name.md" "$name" 15 "$4"; fi
  sidecar "$runs" >"$T/$kind/$name.md.context.yaml"
}

run() { python3 -I "$SCRIPTS/$1" "${@:2}" 2>&1; }

mk critique 2026-12-11T10-00-00Z run-a 2
mk critique 2026-12-12T10-00-00Z run-a 3
mk critique 2026-12-12T11-00-00Z run-b 3
mk audit 2026-12-11T10-00-00Z run-a 2
mk audit 2026-12-12T10-00-00Z run-a 3
mk audit 2026-12-12T11-00-00Z run-b 3
CO="$T/critique/2026-12-11T10-00-00Z.md"; CN="$T/critique/2026-12-12T10-00-00Z.md"; CX="$T/critique/2026-12-12T11-00-00Z.md"
AO="$T/audit/2026-12-11T10-00-00Z.md"; AN="$T/audit/2026-12-12T10-00-00Z.md"; AX="$T/audit/2026-12-12T11-00-00Z.md"

t_crit_ok() {
  local out; out="$(run compare-critiques.py "$CO" "$CN")" || return 1
  grep -Fx 'old  2026-12-11T10-00-00Z  27/40' <<<"$out" && grep -Fx 'new  2026-12-12T10-00-00Z  27/40' <<<"$out" \
    && grep -Fx "$(printf '%-22s%4s%5s  up' '1 System status' 2 3)" <<<"$out" && ! grep -q 'NOT COMPARABLE' <<<"$out"
}
t_crit_runs() {
  local out rc; out="$(run compare-critiques.py "$CO" "$CX")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = 'NOT COMPARABLE: subject.runs' ]
}
t_crit_anyway() {
  local out; out="$(run compare-critiques.py --anyway "$CO" "$CX")" || return 1
  [ "$(head -n1 <<<"$out")" = 'WARNING: not comparable: subject.runs' ] && grep -Fx 'old  2026-12-11T10-00-00Z  27/40' <<<"$out" \
    && grep -Fx 'new  2026-12-12T11-00-00Z  27/40' <<<"$out"
}
t_crit_anyway_last() {
  local out; out="$(run compare-critiques.py "$CO" "$CX" --anyway)" || return 1
  [ "$(head -n1 <<<"$out")" = 'WARNING: not comparable: subject.runs' ]
}
t_aud_ok() {
  local out; out="$(run compare-audits.py "$AO" "$AN")" || return 1
  grep -Fx 'old  2026-12-11T10-00-00Z  15/20' <<<"$out" && grep -Fx 'new  2026-12-12T10-00-00Z  15/20' <<<"$out" \
    && grep -Fx "$(printf '%-26s%4s%5s  up' Accessibility 2 3)" <<<"$out" && ! grep -q 'NOT COMPARABLE' <<<"$out"
}
t_aud_runs() {
  local out rc; out="$(run compare-audits.py "$AO" "$AX")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = 'NOT COMPARABLE: subject.runs' ]
}
t_aud_anyway() {
  local out; out="$(run compare-audits.py --anyway "$AO" "$AX")" || return 1
  [ "$(head -n1 <<<"$out")" = 'WARNING: not comparable: subject.runs' ] && grep -Fx 'new  2026-12-12T11-00-00Z  15/20' <<<"$out"
}
t_two_fields() {
  sidecar run-a other-scope >"$CX.context.yaml"
  local out rc; out="$(run compare-critiques.py "$CO" "$CX")"; rc=$?
  sidecar run-b >"$CX.context.yaml"
  [ "$rc" = 1 ] && [ "$out" = 'NOT COMPARABLE: scope' ] || return 1
  sidecar run-b other-scope >"$CX.context.yaml"
  out="$(run compare-critiques.py "$CO" "$CX")"
  sidecar run-b >"$CX.context.yaml"
  [ "$out" = 'NOT COMPARABLE: subject.runs, scope' ]
}
t_missing() {
  mkdir -p "$T/m/critique"; cp "$CO" "$T/m/critique/a.md"; cp "$CN" "$T/m/critique/b.md"
  local out rc; out="$(run compare-critiques.py "$T/m/critique/a.md" "$T/m/critique/b.md")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = "NOT COMPARABLE: no context for $T/m/critique/a.md
NOT COMPARABLE: no context for $T/m/critique/b.md" ] || return 1
  out="$(run compare-critiques.py --anyway "$T/m/critique/a.md" "$T/m/critique/b.md")" || return 1
  [ "$(head -n2 <<<"$out")" = "WARNING: no context for $T/m/critique/a.md
WARNING: no context for $T/m/critique/b.md" ] && grep -Fx 'old  2026-12-11T10-00-00Z  27/40' <<<"$out"
}
t_bad() {
  mkdir -p "$T/b/audit"; cp "$AO" "$T/b/audit/a.md"; cp "$AN" "$T/b/audit/b.md"
  cp "$AO.context.yaml" "$T/b/audit/a.md.context.yaml"
  printf 'schema: [unclosed\n\tbad\n' >"$T/b/audit/b.md.context.yaml"
  local out rc; out="$(run compare-audits.py "$T/b/audit/a.md" "$T/b/audit/b.md")"; rc=$?
  [ "$rc" = 1 ] && [[ "$out" == "NOT COMPARABLE: bad context for $T/b/audit/b.md: "* ]] && [ "$(wc -l <<<"$out")" = 1 ] || return 1
  # parses, but breaks a rule (the tree is not 40-hex)
  sed 's/tree: .*/tree: abc123/' "$AO.context.yaml" >"$T/b/audit/b.md.context.yaml"
  out="$(run compare-audits.py "$T/b/audit/a.md" "$T/b/audit/b.md")"; rc=$?
  [ "$rc" = 1 ] && [[ "$out" == "NOT COMPARABLE: bad context for $T/b/audit/b.md: build.tree"* ]] || return 1
  out="$(run compare-audits.py --anyway "$T/b/audit/a.md" "$T/b/audit/b.md")" || return 1
  [[ "$(head -n1 <<<"$out")" == "WARNING: bad context for $T/b/audit/b.md: build.tree"* ]] && grep -Fx 'old  2026-12-11T10-00-00Z  15/20' <<<"$out"
}
t_kind_folder() {
  # a critique script given a record from the audit folder: the kind differs
  local out rc; out="$(run compare-critiques.py "$CO" "$AN")"; rc=$?
  [ "$rc" = 1 ] && [ "$out" = 'NOT COMPARABLE: kind' ]
}
t_usage() {
  local out rc; out="$(run compare-critiques.py "$CO")"; rc=$?
  [ "$rc" != 0 ] && grep -q 'Usage: python3 -I compare-critiques.py' <<<"$out" && grep -q -- '--anyway' <<<"$out" || return 1
  out="$(run compare-audits.py --anyway "$AO")"; rc=$?
  [ "$rc" != 0 ] && grep -q 'Usage: python3 -I compare-audits.py' <<<"$out"
}

check "critiques with comparable sidecars print the scores side by side" t_crit_ok
check "critiques with different runs: NOT COMPARABLE, exit 1" t_crit_runs
check "critiques --anyway: warning line, then the scores" t_crit_anyway
check "--anyway is accepted after the records" t_crit_anyway_last
check "audits with comparable sidecars print the scores side by side" t_aud_ok
check "audits with different runs: NOT COMPARABLE, exit 1" t_aud_runs
check "audits --anyway: warning line, then the scores" t_aud_anyway
check "the fields are listed in order, joined by comma" t_two_fields
check "a missing sidecar is named, one line per side" t_missing
check "a bad sidecar is named with its first problem" t_bad
check "a record from the other kind's folder differs in kind" t_kind_folder
check "a wrong argument count prints the usage" t_usage
exit "$fail"
