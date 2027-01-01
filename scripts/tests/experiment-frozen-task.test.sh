#!/usr/bin/env bash
# Tests for experiment-frozen-task.sh, on a stub `ygg`.   scripts/tests/experiment-frozen-task.test.sh
# No engine, no model, no network, no credentials: the source run is skipped (--source-outputs) or refused before it starts.
# shellcheck disable=SC2329,SC2016
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
# shellcheck source-path=SCRIPTDIR source=stdin-tty.sh
. "$HERE/stdin-tty.sh"
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 YGG_ENGINE_CHECK=0
# The default credentials file is looked for under YGG_HOME: an empty folder, never the operator's. No credential of
# the caller's environment either.
export YGG_HOME="$T/yhome"; mkdir -p "$YGG_HOME"
# Every variable the output filter would take for a secret goes (names only are listed, no value is read): the cases
# on what it knows must see only the made-up files.
for v in $(compgen -e); do case "${v^^}" in *TOKEN* | *KEY* | *SECRET* | *PASSWORD* | *CREDENTIAL*) unset "$v" ;; esac; done
U="$T/umbrella"
mkdir -p "$U/voluspa/software" "$U/midgard-react/testdata/design-input" "$U/odin"
printf 'nodes: []\n' > "$U/voluspa/software/graph.yaml"
printf 'name: midgard-react\n' > "$U/midgard-react/pack.yaml"
mkdir -p "$T/it" "$T/src"
printf 'sandbox:\n  engine: unix://%s/e.sock\n' "$T" > "$T/it/factory.yaml"
printf '{"tasks": [{"id": "slots-T001"}, {"id": "slots-T002"}]}\n' > "$T/src/plan.json"
printf '{"title": "S"}\n' > "$T/src/spec.json"
cat > "$T/ygg" <<'EOF2'
#!/usr/bin/env bash
case "${1:-} ${2:-}" in "run --"* | "run approve" | "run reject" | "run resume" | "run retry") [ -z "${STDIN_LOG:-}" ] || { t=none; [ ! -t 0 ] || t=tty; echo "$2 $t" >>"$STDIN_LOG"; } ;; esac
case "${1:-} ${2:-}" in
  "run resume"|"run approve"|"run reject"|"run retry"|"run review"|"run grade"|"run score"|"run record"|"run report"|"view status"|"view metrics"|"view board") v="$2"; shift 2; set -- "$v" "$@" ;;
  "project init") shift 2; set -- starter "$@" ;;
  "library pin") shift 2; set -- pin "$@" ;;
esac
[ -z "${FAKE_CALLS:-}" ] || echo "$*" >>"$FAKE_CALLS"
cmd="$1"; shift
project=""
while [ $# -gt 0 ]; do case "$1" in --project) project="$2"; shift 2 ;; --json | --disposable-clone) shift ;; --*) shift 2 ;; *) shift ;; esac; done
case "$cmd" in
  run) R="$project/.factory/runs/20261217-000000-aaaaaa"; mkdir -p "$R"
    case "$project" in */source/project) # the source run: it leaves the outputs the freeze takes
      mkdir -p "$R/outputs"; cp "$FAKE_OUTPUTS"/*.json "$R/outputs/"
      echo "the source run runs, ${CLAUDE_CODE_OAUTH_TOKEN:+with }${CLAUDE_CODE_OAUTH_TOKEN:-without} a credential${FAKE_PLANT:+ saw $FAKE_PLANT}"
      [ -z "${FAKE_SPEC_STOP:-}" ] || echo "stopped at approval point spec-gate"
      # FAKE_CHATTY: the run writes on after a second, and leaves writer.done only if every write went through.
      if [ -n "${FAKE_CHATTY:-}" ]; then
        sleep 1; i=0; while [ $i -lt 200 ]; do echo "chatter $i" 2>/dev/null || exit 9; i=$((i+1)); done; : >"$FAKE_CHATTY"
      fi
      exit 4 ;;
    esac
    exit "${FAKE_FREE_RC:-4}" ;;
  status)
    [ -z "${FAKE_STATUS_ERR:-}" ] || { echo "ygg: $FAKE_STATUS_ERR" >&2; exit 2; }
    echo "status:   stopped"; [ -z "${FAKE_SEEN:-}" ] || echo "seen:     $FAKE_SEEN" ;;
  metrics) echo '{"time": {"active_ms": 4200}, "usage": {"cost_usd": 0}}' ;;
esac
EOF2
chmod +x "$T/ygg"
build() { YGG_CMD="$T/ygg" with_tty "$S/experiment-frozen-task.sh" --folder "$T/it" --yggdrasil "$U" --any-ygg "$@" > "$T/out" 2>&1; rc=$?; }
build --out "$T/f1" --source-outputs "$T/src"
check "a rebuild from outputs: exit 0, replay.yaml and frozen.txt are written" bash -c "[ $rc -eq 0 ] && [ -f '$T/f1/replay.yaml' ] && [ -d '$T/f1/project/.factory/runs' ] && [ -f '$T/f1/factory.yaml' ]"
check "frozen.txt names the run, the first task and the free phase's time" bash -c "grep -q '^run: 20261217-000000-aaaaaa' '$T/f1/frozen.txt' && grep -q '^task: slots-T001' '$T/f1/frozen.txt' && grep -q 'free_phase_active_ms: 4200' '$T/f1/frozen.txt'"
check "the replay pauses at every task" bash -c "grep -c 'pause here' '$T/f1/replay.yaml' | grep -q '^2$'"
check "the free phase's config scripts every role from the replay" bash -c "[ \$(grep -c 'script: $T/f1/replay.yaml' '$T/f1/factory.yaml') -ge 5 ]"
build --out "$T/f2" --source-outputs "$T/src" --task slots-T002
check "a task that is not the first of the plan is refused (exit 1)" bash -c "[ $rc -eq 1 ] && grep -q 'not the first task' '$T/out'"
FAKE_FREE_RC=0 build --out "$T/f3" --source-outputs "$T/src"
check "a free phase that does not pause (exit 0, not 4) fails (exit 1)" bash -c "[ $rc -eq 1 ] && grep -q 'wanted 4' '$T/out'"
build --out "$T/f1" --source-outputs "$T/src"
check "a folder that holds files is refused (exit 2)" bash -c "[ $rc -eq 2 ]"
export FAKE_OUTPUTS="$T/src"
runtxt() { cat "$T"/it/frozen-task-*/source/run.txt 2>/dev/null; }
clearwork() { rm -rf -- "$T"/it/frozen-task-*; }
clearwork; FAKE_CALLS="$T/calls" build --out "$T/f6"
placed() {
  local d; d="$(echo "$T"/it/frozen-task-*/source)"
  grep -qx 'endpoints: { claude: {} }' "$d/factory.yaml" && ! grep -qE '^(models|credentials):' "$d/factory.yaml" &&
    [ "$(cat "$d/serve.yaml")" = "default: [claude]" ] && grep -q -- "source/factory.yaml --serve $d/serve.yaml " "$T/calls" &&
    ! grep -q endpoints "$T/f6/factory.yaml" && [ "$(grep -c -- --serve "$T/calls")" -eq 1 ]
}
check "the source run's roles are at the endpoint claude, by a run file; the free phase, all scripted, names no endpoint" placed
check "runs with no credentials file" bash -c "[ $rc -eq 0 ] && [ -f '$T/f6/frozen.txt' ]"
check "no file: the source run's output is kept, not withheld" bash -c 'grep -q "the source run runs, without a credential" <<<"$1"' _ "$(runtxt)"
check "no file: it says where it looked" grep -q -F "no credentials file at $T/yhome/factory.env" "$T/out"
SECRET='tok-made-up-VALUE-1'
printf 'CLAUDE_CODE_OAUTH_TOKEN=%s\n' "$SECRET" > "$T/env"
clearwork
YGG_CMD="$T/ygg" bash -x "$S/experiment-frozen-task.sh" --folder "$T/it" --yggdrasil "$U" --any-ygg --out "$T/f7" --env "$T/env" > "$T/out" 2>&1; rc=$?
check "a file is loaded in the source run, and its value is filtered, also under bash -x" bash -c '[ "$1" -eq 0 ] && grep -q "the source run runs, with \[REDACTED\] a credential" <<<"$2" && ! grep -q -F -- "$3" "$4" && ! grep -q -F -- "$3" <<<"$2"' _ "$rc" "$(runtxt)" "$SECRET" "$T/out"
printf 'CLAUDE_CODE_OAUTH_TOKEN=%s (\n' "$SECRET" > "$T/env-broken"
clearwork; build --out "$T/f8" --env "$T/env-broken"
check "a file that cannot be loaded: no source run, it says so, no value is shown" bash -c '[ "$1" -eq 1 ] && grep -q "could not be read" "$2" && ! grep -q -F -- "$3" "$2" && ! grep -q "the source run runs" <<<"$4"' _ "$rc" "$T/out" "$SECRET" "$(runtxt)"
# A value that is no secret by its name is not enough to show the output.
for c in 'typo:CLAUDE_CODE_OAUTH_TOKN=tok-made-up-VALUE-2' 'unknown:MADE_UP_PLAIN=tok-made-up-VALUE-3'; do
  v="${c##*=}"; printf '%s\n' "${c#*:}" > "$T/env-${c%%:*}"
  clearwork; FAKE_PLANT="$v" build --out "$T/f9-${c%%:*}" --env "$T/env-${c%%:*}"
  check "filter, a value under a name the pattern does not know, alone (${c%%:*}): the output is withheld" bash -c 'grep -q "nothing to redact" "$3" && grep -q "output is withheld" "$3" && ! grep -q "the source run runs" <<<"$1" && ! grep -q -F -- "$2" "$3"' _ "$(runtxt)" "$v" "$T/out"
done
# A command in the file that gives the credential to the run and nothing to the filter, beside a value that is no secret:
# the filter does not know the credential, so nothing is shown.
printf 'case " ${FUNCNAME[*]} " in *" redact "*) ;; *) CLAUDE_CODE_OAUTH_TOKEN=once-made-up-VALUE-14 ;; esac\nHTTPS_PROXY=http://proxy.example:3128\n' > "$T/env-once"
clearwork; build --out "$T/f22" --env "$T/env-once"
check "filter, a credential the filter did not get, beside a value that is no secret: withheld" bash -c 'grep -q "output is withheld" "$1" && ! grep -q once-made-up "$1" && ! grep -q "the source run runs" <<<"$2"' _ "$T/out" "$(runtxt)"
# Beside a secret, every value the file itself sets is redacted, whatever its name.
printf 'CLAUDE_CODE_OAUTH_TOKN=tok-made-up-VALUE-2\nOPENROUTER_API_KEY=router-made-up-VALUE-4\n' > "$T/env-typo-beside"
clearwork; FAKE_PLANT='tok-made-up-VALUE-2 router-made-up-VALUE-4' build --out "$T/f16" --env "$T/env-typo-beside"
check "filter, a misspelt name beside a good secret: both values are redacted" bash -c 'grep -q "saw \[REDACTED\] \[REDACTED\]" <<<"$1" && ! grep -q made-up-VALUE <<<"$1"' _ "$(runtxt)"
# With a file, the output is withheld only when no secret-named variable holds a value after the load.
printf 'CLAUDE_CODE_OAUTH_TOKEN=%s\n' "$SECRET" > "$T/env-same"
clearwork; CLAUDE_CODE_OAUTH_TOKEN="$SECRET" build --out "$T/f20" --env "$T/env-same"
check "filter, the file repeats the shell's token and nothing else: shown, the value redacted" bash -c 'grep -q "the source run runs, with \[REDACTED\] a credential" <<<"$1" && ! grep -q -F -- "$2" <<<"$1"' _ "$(runtxt)" "$SECRET"
printf '# a comment\n/bin/true made-up-argument-VALUE-11\n' > "$T/env-comment"
printf 'CLAUDE_CODE_OAUTH_TOKEN=$(false)\n:\n' > "$T/env-nocmd"
for c in comment nocmd; do
  clearwork; OTHER_API_KEY=ambient-made-up-VALUE-8 FAKE_PLANT=ambient-made-up-VALUE-8 build --out "$T/f21-$c" --env "$T/env-$c"
  check "filter, a file that sets nothing and a secret in the shell ($c): shown, that value redacted" bash -c 'grep -q "saw \[REDACTED\]" <<<"$1" && ! grep -q ambient-made-up <<<"$1"' _ "$(runtxt)"
  clearwork; build --out "$T/f17-$c" --env "$T/env-$c"
  check "filter, a file that sets nothing and no secret in the shell ($c): the source run's output is withheld" bash -c 'grep -q "nothing to redact" "$1" && grep -q "output is withheld" "$1" && ! grep -q "the source run runs" <<<"$2"' _ "$T/out" "$(runtxt)"
done
# What counts is what the file set: with a misspelt name, a secret of the shell is redacted too.
clearwork; OTHER_API_KEY=ambient-made-up-VALUE-8 FAKE_PLANT='tok-made-up-VALUE-2 ambient-made-up-VALUE-8' build --out "$T/f10" --env "$T/env-typo"
check "filter, a misspelt name and another secret in the shell: both are redacted" bash -c 'grep -q "saw \[REDACTED\] \[REDACTED\]" <<<"$1" && ! grep -q made-up-VALUE <<<"$1"' _ "$(runtxt)"
printf 'CLAUDE_CODE_OAUTH_TOKEN=%s\n' "$SECRET" > "$T/env"
clearwork; CLAUDE_CODE_OAUTH_TOKEN=ambient-made-up-VALUE-9 build --out "$T/f11" --env "$T/env"
check "filter, the file overrides a value of the shell: shown and redacted" bash -c 'grep -q "the source run runs, with \[REDACTED\] a credential" <<<"$1"' _ "$(runtxt)"
clearwork; CLAUDE_CODE_OAUTH_TOKEN=ambient-made-up-VALUE-9 build --out "$T/f12"
check "filter, no file: shown, and a secret of the shell is redacted" bash -c 'grep -q "the source run runs, with \[REDACTED\] a credential" <<<"$1"' _ "$(runtxt)"
# How often a command in the file runs: once for the filter and once for each `ygg` (and its filter) after it.
printf '#!/bin/sh\necho run >>"%s/tool.runs"\necho counted-made-up-VALUE-13\n' "$T" > "$T/count-tool"; chmod +x "$T/count-tool"
printf 'CLAUDE_CODE_OAUTH_TOKEN=$(%s)\n' "$T/count-tool" > "$T/env-count"
clearwork; rm -f "$T/tool.runs"; build --out "$T/f18" --env "$T/env-count"
check "a command in the file runs 2 times when the source run does not stop" bash -c '[ "$1" -eq 0 ] && [ "$(wc -l <"$2")" -eq 2 ]' _ "$rc" "$T/tool.runs"
clearwork; rm -f "$T/tool.runs"; FAKE_SPEC_STOP=1 build --out "$T/f19" --env "$T/env-count" --spec-note "a made-up note"
check "a command in the file runs 4 times when the spec gate is approved" bash -c '[ "$1" -eq 0 ] && [ "$(wc -l <"$2")" -eq 4 ]' _ "$rc" "$T/tool.runs"
# The approval of the spec gate carries the code of the source run's stop, which an older ygg does not print.
export FAKE_CALLS="$T/calls"
at_spec_gate() { clearwork; : >"$FAKE_CALLS"; FAKE_SPEC_STOP=1 build --out "$1" --spec-note "a made-up note"; }
FAKE_SEEN=4f0c9a2e at_spec_gate "$T/f23"
check "the approval of the spec gate has the code of the source run's stop" bash -c '[ "$1" -eq 0 ] && grep -q -E "^approve 20261217-000000-aaaaaa spec-gate --seen 4f0c9a2e --note a made-up note --project .*/source/project$" "$2"' _ "$rc" "$FAKE_CALLS"
at_spec_gate "$T/f24"
check "a ygg that prints no code: the approval has none" bash -c '[ "$1" -eq 0 ] && grep -q -E "^approve 20261217-000000-aaaaaa spec-gate --note a made-up note --project .*/source/project$" "$2"' _ "$rc" "$FAKE_CALLS"
FAKE_STATUS_ERR="a made-up failure" at_spec_gate "$T/f25"
check "ygg view status fails: exit 1, nothing is approved, and the reason can be read" bash -c '[ "$1" -eq 1 ] && ! grep -q "^approve" "$2" && grep -q "a made-up failure" "$3"' _ "$rc" "$FAKE_CALLS" "$T/out"
unset FAKE_CALLS
# A command in the file that needs a secret-named variable of the shell: it answers in the filter as it does in the run.
TOOLED=tool-made-up-VALUE-9
printf '#!/bin/sh\n[ -n "${OP_SERVICE_ACCOUNT_TOKEN:-}" ] || exit 1\necho %s\n' "$TOOLED" > "$T/tool"; chmod +x "$T/tool"
printf 'CLAUDE_CODE_OAUTH_TOKEN=$(%s)\nOPENROUTER_API_KEY=router-made-up-VALUE-2\n' "$T/tool" > "$T/env-tool"
printf 'CLAUDE_CODE_OAUTH_TOKEN=$(%s)\n' "$T/tool" > "$T/env-tool-only"
for c in env-tool env-tool-only; do
  clearwork; OP_SERVICE_ACCOUNT_TOKEN=service-made-up-VALUE-10 build --out "$T/f14-$c" --env "$T/$c"
  check "filter, a command in the file that reads a secret of the shell ($c): its value is redacted" bash -c '[ "$1" -eq 0 ] && grep -q "the source run runs, with \[REDACTED\] a credential" <<<"$2" && ! grep -q -F -- "$3" <<<"$2" && ! grep -q -F -- "$3" "$4"' _ "$rc" "$(runtxt)" "$TOOLED" "$T/out"
done
# A file that does not load in the filter only (it looks at who is loading it): withheld, and the run writes to the end.
for c in 'return 1' 'exit 7'; do
  printf 'CLAUDE_CODE_OAUTH_TOKEN=%s\ncase " ${FUNCNAME[*]} " in *" redact "*) %s ;; esac\n' "$SECRET" "$c" > "$T/env-nofilter"
  clearwork; rm -f "$T/writer.done"; FAKE_CHATTY="$T/writer.done" build --out "$T/f15-${c% *}" --env "$T/env-nofilter"
  check "filter, its load fails ($c): the output is withheld" bash -c 'grep -q "output is withheld" "$1" && ! grep -q -e chatter -e "$3" <<<"$2" && ! grep -q -F -- "$3" "$1"' _ "$T/out" "$(runtxt)" "$SECRET"
  check "filter, its load fails ($c): the source run writes to its end" bash -c '[ -e "$1" ]' _ "$T/writer.done"
done
mkdir -p "$T/env-dir"; ln -sfn "$T/nowhere" "$T/env-dangling"
for c in env-dir env-dangling; do
  clearwork; build --out "$T/f13-$c" --env "$T/$c"
  check "a credentials path that is no regular file ($c) is refused before the run" bash -c '[ "$1" -eq 2 ] && grep -q "not a regular file" "$2" && [ ! -e "$3" ] && [ -z "$4" ]' _ "$rc" "$T/out" "$T/f13-$c" "$(runtxt)"
done
build --out "$T/f5" --dry-run --source-outputs "$T/src"
check "a dry run starts nothing and makes nothing (exit 0)" bash -c "[ $rc -eq 0 ] && grep -q 'nothing was started' '$T/out' && [ ! -e '$T/f5/project' ]"
check "no run is started or answered with a terminal on standard input" stdin_none
[ -n "${SHARD:-}" ] || check "and the runs this test is about were made: --project approve" stdin_none --project approve
check "and no --no-wait is among the arguments" bash -c '! grep -q -F -- --no-wait "$1"' _ "$T/calls"
exit "$fail"
