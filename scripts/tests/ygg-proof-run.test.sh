#!/usr/bin/env bash
# Tests for ygg-proof-run.sh (v0-T290): the refusals, the filled factory.yaml, the dry run, the credentials by name
# and the suites folder that is never read.   scripts/tests/ygg-proof-run.test.sh
# Each case uses a fake `ygg` (it records its arguments and answers doctor), a fake `devcontainer`, a tiny task, a
# tiny suites folder and a fake credentials file: no engine, no model, no network. v0-T291: the fake ygg also
# answers run, grade, metrics, report and status, and logs the credential names of its environment. The ouroboric
# review: it also answers approve, resume and metrics --compare (which reads both runs from the one project it gets).
# SHARD=<name>[,<name>…] runs only that section; unset runs all. A selection matching nothing fails at the end.
# Sections: terminal refusals creds config reasoning serve hosts dry guard suites run filter signals procgroup baseline
# continue reject seen decisions score retry nofile.
# shellcheck disable=SC2329,SC2016 # check calls has and hasnt by name; the $ in the patterns is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The whole test runs under env -i, with PATH, HOME and GOPATH in its own folder (hermetic.sh).
YGG_SCRIPTS_FROM="$HERE/.." # the umbrella's scripts folder
# shellcheck source-path=SCRIPTDIR/.. source=yggdrasil-scripts.sh
. "$HERE/../yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
YT="$YGG_SCRIPTS/tests"
HERMETIC_PASS="${HERMETIC_PASS:+$HERMETIC_PASS }YGG_SCRIPTS" # the second, env -i run finds the helpers where the first did
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YT/hermetic.sh"
HERMETIC_TOOLS="git python3" hermetic_enter "$@"
# shellcheck source-path=SCRIPTDIR source=stdin-tty.sh
. "$HERE/stdin-tty.sh"
S="$HERE/.."
SCRIPT="$S/ygg-proof-run.sh"
trap 'rm -rf -- "$T"' EXIT
fail=0
SHARD_MATCHED=0
shard() { # NAME: true when SHARD is unset or names NAME; a match is recorded for the no-match failure at the end
  [ -z "${SHARD:-}" ] && return 0
  case ",$SHARD," in *",$1,"*) SHARD_MATCHED=1; return 0 ;; *) return 1 ;; esac
}
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
# The script names its folder by the second, so each run that makes a project waits for the next second.
pathok() { hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }; }
run() { pathok; sleep 1; "$@" >"$T/out" 2>&1; rc=$?; }
runq() { pathok; rm -rf "$D"/proof-*; "$@" >"$T/out" 2>&1; rc=$?; } # a refusal makes no project: no wait
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
export HOME="$T/home"; mkdir -p "$HOME"
umask 022 # the caller's umask: the project and what ygg makes follow it; only the script's own files are private
mode_is() { [ "$(stat -c %a "$2")" = "$1" ]; } # MODE PATH
export YGG_ENGINE_CHECK=0
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export YGG_PROOF_TASK=tiny-task

D="$T/it"; mkdir -p "$D"
# The operator's config: its endpoints are used with --serve alone, and nothing else of it but the engine.
cat >"$D/factory.yaml" <<'EOF2'
mode: unattended
endpoints:
  # the operator's own server
  implementer:
    url: https://models.example/v1

    private: true
    models: { glimmer: { as: glimmer-there, context: 32768, output: 8192 } }
  openrouter:
    credential: { env: OPENROUTER_API_KEY }
    models:
      qwen3.8-27b: { as: qwen/qwen3.8-27b, context: 131072, output: 32768, price: { input: 0.10, output: 0.40 } }
serve: { default: [implementer] }
roles:
  planner: { agent: opencode, model: of-the-operator }
sandbox:
  engine: unix:///run/user/1000/podman/podman.sock
EOF2
# A tiny task (key names and format as mimir's task.toml), a tiny suites folder, a fake umbrella.
TK="$T/tasks"; mkdir -p "$TK/tiny-task"
printf '# brief\n' >"$TK/tiny-task/instruction.md"
sha="$(sha256sum "$TK/tiny-task/instruction.md" | cut -d' ' -f1)"
cat >"$TK/tiny-task/task.toml" <<EOF2
schema_version = "1.4"
[task]
name = "ouroboric-dev/tiny-task"
version = "1.0.0"
[metadata]
brief_sha256 = "$sha"
suite = "v7"
EOF2
SU="$T/suites"; mkdir -p "$SU/tiny-task/v7"
YG="$T/ygg-umbrella"; mkdir -p "$YG/voluspa" "$YG/midgard-react"
# The fake credentials: made-up values that must never show up anywhere.
ENVF="$T/factory.env"
printf 'CLAUDE_CODE_OAUTH_TOKEN=fake-claude-VALUE-1\nOPENROUTER_API_KEY=fake-router-VALUE-2\n' >"$ENVF"
# Fakes: ygg records its arguments, doctor exits 0; devcontainer answers a version.
FB="$T/fakebin"; mkdir -p "$FB"
export FAKE_DIR="$T"
cat >"$FB/ygg" <<'EOF3'
#!/bin/sh
case "${1:-} ${2:-}" in "run --"* | "run approve" | "run reject" | "run resume" | "run retry") [ -z "${STDIN_LOG:-}" ] || { t=none; [ ! -t 0 ] || t=tty; echo "$2 $t" >>"$STDIN_LOG"; } ;; esac
case "${1:-} ${2:-}" in
  "run resume"|"run approve"|"run reject"|"run retry"|"run review"|"run grade"|"run score"|"run record"|"run report"|"view status"|"view metrics"|"view board") v="$2"; shift 2; set -- "$v" "$@" ;;
  "project init") shift 2; set -- starter "$@" ;;
  "library pin") shift 2; set -- pin "$@" ;;
esac
# Fake ygg (v0-T291): records its arguments and the credential NAMES in its environment, answers each subcommand.
# FAKE_RUN_RC is the exit code of `run`; FAKE_PLANT is a value it prints from run, metrics, report, grade and status.
# With FAKE_DOCTOR `doctor` says where the credentials come from. With FAKE_NO_IMAGE it fails until `sandbox build` has
# run, as odin's checkGatewayImage does; FAKE_DOCTOR_ERROR is one more error of it, and
# FAKE_DOCTOR_RC the exit code of a doctor that fails.
# FAKE_CONT_RC is the exit code of `approve`, `resume`, `reject` and `retry`. `record` prints the path of record.json.
echo "$*" >>"$FAKE_DIR/ygg.calls"
printf '%s: %s\n' "$1" "$(env | grep -E '^(CLAUDE_CODE_OAUTH_TOKEN|OPENROUTER_API_KEY)=' | cut -d= -f1 | sort | tr '\n' ' ')" >>"$FAKE_DIR/ygg.env"
proj="" prev=""
for a in "$@"; do [ "$prev" = --project ] && proj="$a"; prev="$a"; done
case "$1" in
  run)
    # As ygg run --dry-run does: who does each step and where, or a refusal. It starts nothing.
    case "$*" in
      *"--serve nowhere"*) echo "ygg: --serve: no such endpoint" >&2; exit 2 ;;
      *" --dry-run"*) # the config as it is now: with --serve the script removes it at the end
        for a in "$@"; do [ "$prev" = --config ] && { cp -p "$a" "$FAKE_DIR/dry.yaml"; grep -r -l models.example "$proj/.." >"$FAKE_DIR/dry.has"; }; prev="$a"; done
        echo "  plan  opencode  glimmer  implementer"; exit 0 ;;
    esac
    [ -z "${FAKE_RUN_REFUSES:-}" ] || { echo "ygg: made up: refused" >&2; exit 2; }
    d="$proj/.factory/runs/RUN-1"; mkdir -p "$d"
    echo '{"event": "run_started"}' >"$d/ledger.jsonl"
    echo '{"pending":"ship-gate","pending_gate":"soft"}' >"$d/run.json"
    echo "the run runs"
    [ -z "${FAKE_SAYS:-}" ] || echo "$FAKE_SAYS"
    [ -z "${FAKE_PLANT:-}" ] || echo "run saw $FAKE_PLANT"
    [ -z "${FAKE_BAD:-}" ] || printf 'bad \377 byte %s\n' "${FAKE_PLANT:-}"
    # FAKE_CHILD: the run starts a child (SIGINT at its default, as a real tool's) that must not outlive it.
    if [ -n "${FAKE_CHILD:-}" ]; then
      python3 -I -c 'import os, signal, sys, time; signal.signal(signal.SIGINT, signal.SIG_DFL); open(sys.argv[1], "w").write(str(os.getpid())); time.sleep(20)' "$FAKE_DIR/child.pid" &
    fi
    # FAKE_CHATTY: the run writes on after a second, and leaves writer.done only if every write went through.
    if [ -n "${FAKE_CHATTY:-}" ]; then
      sleep 1; i=0; while [ $i -lt 200 ]; do echo "chatter $i" 2>/dev/null || exit 9; i=$((i+1)); done; : >"$FAKE_DIR/writer.done"
    fi
    if [ -n "${FAKE_SLEEP:-}" ]; then echo $$ >"$FAKE_DIR/run.pid"; exec sleep "$FAKE_SLEEP"; fi
    # FAKE_TRAP: the run shuts down on INT, HUP or TERM as ygg does: it prints for a second, then ends stopped (3).
    if [ -n "${FAKE_TRAP:-}" ]; then
      for s in INT HUP TERM; do
        trap "echo 'the run got $s; shutting down'; i=0; while [ \$i -lt 5 ]; do echo \"shutdown line \$i\"; sleep 0.2; i=\$((i+1)); done; echo 'the run shut down'; exit 3" "$s"
      done
      echo $$ >"$FAKE_DIR/run.pid"
      while :; do sleep 0.2; done
    fi
    exit "${FAKE_RUN_RC:-0}" ;;
  approve | resume | reject | retry)
    echo "$1 runs"
    [ -z "${FAKE_PLANT:-}" ] || echo "$1 saw $FAKE_PLANT"
    exit "${FAKE_CONT_RC:-0}" ;;
  metrics)
    # The comparison reads both runs from the one project it is given, as ygg does.
    if [ "$2" = --compare ]; then
      for r in "$3" "$4"; do
        [ -f "$proj/.factory/runs/$r/run.json" ] && [ -f "$proj/.factory/runs/$r/ledger.jsonl" ] || { echo "ygg: project $proj has no run $r" >&2; exit 2; }
      done
      echo "compare $3 to $4: $(cat "$proj/.factory/runs/$3/run.json")"
      exit 0
    fi
    echo "$1 output"
    [ -z "${FAKE_PLANT:-}" ] || echo "$1 leaked $FAKE_PLANT"
    exit 0 ;;
  grade | report | status)
    echo "$1 output"
    [ -z "${FAKE_SAYS:-}" ] || echo "$1: $FAKE_SAYS"
    # FAKE_SEEN: the code of the stop, as a newer ygg prints it; FAKE_STATUS_ERR: ygg refuses the run.
    if [ "$1" = status ]; then
      [ -z "${FAKE_STATUS_ERR:-}" ] || { echo "ygg: $FAKE_STATUS_ERR" >&2; exit 2; }
      [ -z "${FAKE_SEEN:-}" ] || echo "seen:     $FAKE_SEEN"
    fi
    [ -z "${FAKE_PLANT:-}" ] || echo "$1 leaked $FAKE_PLANT"
    exit 0 ;;
  record)
    echo "$proj/.factory/runs/$2/record.json"
    exit 0 ;;
  doctor)
    # With FAKE_DOCTOR, as odin's checkCredentials does (internal/cli/doctor.go), for the two credentials.
    bad=0
    if [ -n "${FAKE_NO_IMAGE:-}" ] && [ ! -e "$FAKE_DIR/image.built" ]; then
      echo "ERROR gateway: the image localhost/ygg-gateway:0123456789ab is missing; build it: ygg sandbox build --config x"; bad=1
    fi
    if [ -n "${FAKE_DOCTOR_ERROR:-}" ]; then echo "ERROR $FAKE_DOCTOR_ERROR"; bad=1; fi
    [ -n "${FAKE_DOCTOR:-}" ] || { [ "$bad" -eq 0 ] || exit "${FAKE_DOCTOR_RC:-1}"; exit 0; }
    say() { # NAME VARIABLE VALUE
      printf '%-5s %s: %s\n' OK "endpoints.$1.credential" "from the environment ($2), the weakest source"
      [ -n "$3" ] || printf '%-5s %s: %s\n' WARN "endpoints.$1.credential" "$2 is not set"
    }
    say claude CLAUDE_CODE_OAUTH_TOKEN "${CLAUDE_CODE_OAUTH_TOKEN:-}"
    say openrouter OPENROUTER_API_KEY "${OPENROUTER_API_KEY:-}"
    printf '%-5s %s: %s\n' WARN models "the made-up default model is not set"
    exit 0 ;;
  sandbox)
    if [ -n "${FAKE_BUILD_SLEEP:-}" ]; then echo $$ >"$FAKE_DIR/build.pid"; exec sleep "$FAKE_BUILD_SLEEP"; fi
    [ -z "${FAKE_PLANT:-}" ] || echo "build saw $FAKE_PLANT"
    [ -z "${FAKE_BUILD_RC:-}" ] || exit "$FAKE_BUILD_RC"
    : >"$FAKE_DIR/image.built"
    exit 0 ;;
  *) exit 0 ;;
esac
EOF3
REALTIMEOUT="$(command -v timeout)"
printf '#!/bin/sh\necho "$*" >>"%s/timeout.args"\nexec "%s" "$@"\n' "$T" "$REALTIMEOUT" >"$FB/timeout"
chmod +x "$FB/timeout"
printf '#!/bin/sh\necho 0.89.0\n' >"$FB/devcontainer"
chmod +x "$FB/ygg" "$FB/devcontainer"
export YGG_CMD="$FB/ygg" PATH="$FB:$PATH"

# The stub ygg is YGG_CMD, one executable file, so the guard checks it: the cases that are not about the guard pass
# --any-ygg (BASE); the guard's own cases use GBASE, without it.
DI="$T/identity"; mkdir -p "$DI"
GBASE=(--folder "$D" --env "$ENVF" --tasks "$TK" --suites "$SU" --yggdrasil "$YG" --design "$DI")
BASE=("${GBASE[@]}" --any-ygg)
proof() { "$SCRIPT" "${BASE[@]}" "$@"; }
made() { find "$D" -maxdepth 1 -name 'proof-*' | head -n 1; }
refuses() { [ "$rc" -eq 2 ] && has "$1" && [ -z "$(made)" ]; }

check "the script is executable" test -x "$SCRIPT"
check "the example is there" test -f "$S/testdata/proof/factory.proof.example.yaml"

# Shared scaffold, made before any section so a section can run alone: the credential files and role arrays the
# creds, local and retry sections share, the run helpers, the shim readers, the continuation helpers, the
# baseline planter and the decisions file.
printf 'CLAUDE_CODE_OAUTH_TOKEN=fake-claude-VALUE-1\n' >"$T/env-claude"
printf 'OPENROUTER_API_KEY=fake-router-VALUE-2\n' >"$T/env-router"
: >"$T/env-none"
printf 'decisions: []\n' >"$T/dec.yaml"
AC=(--planner claude-code:sonnet --implementer claude-code:sonnet --reviewer claude-code:opus)
AO=(--planner opencode:a.b --implementer opencode:c-d --reviewer opencode:e_f --retro-agent opencode --retro-model g)
old_free() { ! grep -q -E '^(credentials|models):|openrouter/|local/' "$1"; } # FILE has no block or name of the old config
# The steps of the proof run. The evidence wrapper (ygg-evidence.sh, tested on its own) also asks ygg for the figures of the
# ledger (`view metrics --ledger`) and the redacted report (`run report --redact`): those two calls are left out here and
# counted by `evidence_calls`.
calls() { grep -v -e '^status ' -e '^metrics --ledger ' -e '^report .* --redact ' "$T/ygg.calls" | cut -d' ' -f1 | paste -sd, -; }
evidence_calls() { grep -c -e '^metrics --ledger ' -e '^report .* --redact ' "$T/ygg.calls"; }
fresh() { rm -rf "$D"/proof-* "$T/ygg.calls" "$T/ygg.env" "$T/image.built"; }
runit() { fresh; FAKE_RUN_RC="$1" run proof --name go "${@:2}"; }
RUND() { find "$D" -maxdepth 1 -name 'proof-go-*' | head -n 1; }
# A baseline is a run of an earlier proof run, in its own proof folder and so its own project.
OLD=20200101-000000-abcdef
plant_base() { # [ID [FOLDER]]: a finished run in another proof folder
  local b="$D/${2:-proof-old-20200101-000000}/project/.factory/runs/${1:-$OLD}"
  mkdir -p "$b"
  echo '{"pending":"","marker":"BASELINE-MARK"}' >"$b/run.json"
  echo '{"event": "run_started"}' >"$b/ledger.jsonl"
}
SH="$T/shims"; mkdir -p "$SH"; : >"$T/shim.log"
for tool in ls find cat head tail grep sed awk du stat; do
  real="$(command -v "$tool")"
  printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s"\nexec "%s" "$@"\n' "$T/shim.log" "$real" >"$SH/$tool"
  chmod +x "$SH/$tool"
done
CBASE=(--folder "$D" --env "$ENVF" --any-ygg)
cont() { "$SCRIPT" "${CBASE[@]}" "$@"; }
runc() { pathok; "$@" >"$T/out" 2>&1; rc=$?; } # a continuation makes no folder: no wait
clearlogs() { rm -f "$T/ygg.calls" "$T/ygg.env" "$T/timeout.args"; }
refusesc() { [ "$rc" -eq 2 ] && has "$1" && [ ! -s "$T/ygg.calls" ]; } # exit 2, the reason, nothing started

if shard refusals; then
# --- refusals: exit 2, a reason, no project made
runq "$SCRIPT" "${BASE[@]}";                          check "no --name is refused" refuses "--name"
runq "$SCRIPT" --folder "$D" --env "$ENVF" --tasks "$TK" --suites "$SU" --yggdrasil "$YG" --any-ygg --name ok
check "a proof run with no design input is refused" refuses "--design"
runq proof --name ok --design "$T/nope";             check "a design input that is not a folder is refused" refuses "design input"
runq proof --name Bad_Name;                           check "a name outside a-z0-9- is refused" refuses "a-z0-9-"
runq proof --name ok --mode wild;                     check "a bad mode is refused" refuses "--mode"
runq proof --name ok --planner nonsense;              check "a role without a colon is refused" refuses "--planner"
runq proof --name ok --implementer gemini:flash;      check "a role with another agent is refused" refuses "--implementer"
for old in opencode:openrouter/qwen/qwen3.8-27b opencode:local/qwen3.8-27b pi:local/a claude-code:a/b; do
  runq proof --name ok --reviewer "$old"; check "a model named with a place ($old) is refused, and --serve is named" bash -c '[ "$1" -eq 2 ] && grep -q -e "--reviewer" "$2" && grep -q -e "--serve" "$2" && [ -z "$3" ]' _ "$rc" "$T/out" "$(made)"
done
runq proof --name ok --implementer nopi:a;            check "an unknown agent is refused and the three agents are named" refuses "AGENT claude-code, opencode or pi"
runq proof --name ok --reviewer 'opencode:a b'; check "a model with a space is refused" refuses "--reviewer"
runq proof --name ok --planner 'claude-code:x
y: z';                                                check "a model with a newline is refused" refuses "--planner"
runq proof --name ok --run-turns many;                check "a cap that is not a number is refused" refuses "--run-turns"
runq proof --name ok --day-usd 1x;                    check "a usd cap that is not a number is refused" refuses "--day-usd"
runq "$SCRIPT" --folder "$D" --env "$ENVF" --tasks "$T/nope" --suites "$SU" --yggdrasil "$YG" --name ok
check "a missing task folder is refused" refuses "no task"
cp -R "$TK" "$T/tasks2"; echo changed >>"$T/tasks2/tiny-task/instruction.md"
runq "$SCRIPT" --folder "$D" --env "$ENVF" --tasks "$T/tasks2" --suites "$SU" --yggdrasil "$YG" --name ok
check "a changed brief is refused as not the frozen brief" refuses "not the frozen brief"
mkdir -p "$T/emptysu"
runq "$SCRIPT" --folder "$D" --env "$ENVF" --tasks "$TK" --suites "$T/emptysu" --yggdrasil "$YG" --name ok
check "a suites folder without the task's suite is refused" refuses "tiny-task/v7"
mkdir -p "$TK/inside/tiny-task/v7"
runq "$SCRIPT" --folder "$D" --env "$ENVF" --tasks "$TK" --suites "$TK/inside" --yggdrasil "$YG" --name ok
check "a suites folder inside the tasks folder is refused" refuses "inside"
mkdir -p "$SU/tasksin"; cp -R "$TK/tiny-task" "$SU/tasksin/"
runq "$SCRIPT" --folder "$D" --env "$ENVF" --tasks "$SU/tasksin" --suites "$SU" --yggdrasil "$YG" --name ok
check "a tasks folder inside the suites folder is refused" refuses "inside"
runq "$SCRIPT" --folder "$D" --env "$ENVF" --tasks "$TK" --suites "$D/hidden" --yggdrasil "$YG" --name ok
check "a missing suites folder (and so not a hidden one in the project area) is refused" refuses "tiny-task/v7"
mkdir -p "$T/p-su/tiny-task/v7"
printf 'CLAUDE_CODE_OAUTH_TOKEN=\nOPENROUTER_API_KEY=fake-router-VALUE-2\n' >"$T/env-empty"
rm -rf "$D"/proof-*; run proof --name ok --dry-run --env "$T/env-empty"
check "a credentials file lacking a name is not refused by the script itself: ygg doctor decides" test "$rc" -eq 0
check "and no value of it is printed" hasnt "fake-router-VALUE-2"

# --- review round 1: physical paths, unsafe paths, a model ending in a colon
ln -s "$TK/inside" "$T/sl-suites"
runq "$SCRIPT" --folder "$D" --env "$ENVF" --tasks "$TK" --suites "$T/sl-suites" --yggdrasil "$YG" --name ok
check "a suites folder that is a symlink into the tasks folder is refused" refuses "inside"
ln -s "$SU/tasksin" "$T/sl-tasks"
runq "$SCRIPT" --folder "$D" --env "$ENVF" --tasks "$T/sl-tasks" --suites "$SU" --yggdrasil "$YG" --name ok
check "a tasks folder that is a symlink into the suites folder is refused" refuses "inside"
for odd in "a #b" "a, b" "a: b" "a}b" "a'b"; do
  mkdir -p "$T/$odd"; cp "$D/factory.yaml" "$T/$odd/"
  runq "$SCRIPT" --folder "$T/$odd" --env "$ENVF" --tasks "$TK" --suites "$SU" --yggdrasil "$YG" --name ok
  check "a --folder with '$odd' is refused, naming the flag" refuses "--folder"
done
runq "$SCRIPT" --folder "$D" --env "$ENVF" --tasks "$TK" --suites "$SU" --yggdrasil "$T/a, b" --name ok
check "a --yggdrasil with a comma and space is refused, naming the flag" refuses "--yggdrasil"
runq "$SCRIPT" --folder "$D" --env "$ENVF" --tasks "$T/a #b" --suites "$SU" --yggdrasil "$YG" --name ok
check "a --tasks with ' #' is refused, naming the flag" refuses "--tasks"
runq "$SCRIPT" --folder "$D" --env "$ENVF" --tasks "$TK" --suites "$T/a: b" --yggdrasil "$YG" --name ok
check "a --suites with ': ' is refused, naming the flag" refuses "--suites"
runq proof --name ok --planner claude-code:sonnet:
check "a model that ends in a colon is refused" refuses "--planner"
check "the script never enters the suites folder with cd" bash -c '! grep -E "(^|[^a-z_])cd[^#]*suites" "$1"' _ "$SCRIPT"
check "the script never evals" bash -c '! grep -E "^[^#]*\beval \"\$ygg" "$1"' _ "$SCRIPT"

fi

if shard creds; then
# --- B-130: only the names the roles need
run proof --name allclaude --dry-run --env "$T/env-claude" "${AC[@]}"
check "all-Claude without the OpenRouter key goes through" test "$rc" -eq 0
check "all-Claude does not ask for OPENROUTER_API_KEY" hasnt OPENROUTER_API_KEY
run proof --name allopen --dry-run --env "$T/env-router" "${AO[@]}"
check "all-OpenCode without the Claude token goes through" test "$rc" -eq 0
check "all-OpenCode does not ask for CLAUDE_CODE_OAUTH_TOKEN" hasnt CLAUDE_CODE_OAUTH_TOKEN
rm -rf "$D"/proof-*; run proof --name mixed --dry-run --env "$T/env-claude"
check "the default mix without the OpenRouter key in the file is planned" test "$rc" -eq 0

fi

if shard config; then
# --- the filled factory.yaml: defaults, then all-Claude
rm -rf "$D"/proof-*
run proof --name first --dry-run
check "a dry run with the defaults exits 0" test "$rc" -eq 0
P="$(made)"; FY="$P/factory.yaml"
check "the project is a git repository" test -d "$P/project/.git"
check "the umbrella.yaml sets root: true" grep -q '^root: true$' "$P/project/umbrella.yaml"
check "the project folder is DIR/proof-<name>-<time>/project" bash -c '[[ $1 =~ /proof-first-[0-9]{8}-[0-9]{6}$ ]]' _ "$P"
check "the config has the default mode" grep -q '^mode: key-points$' "$FY"
check "the config has the planner" grep -q 'planner: { agent: claude-code, model: sonnet }' "$FY"
check "the config has the designer, the planner's model, reasoning low" grep -q -x '  designer: { agent: claude-code, model: sonnet, reasoning: low }' "$FY"
check "the plan names the designer" has "designer claude-code:sonnet"
check "proof.meta keeps the designer" grep -q '^designer claude-code:sonnet$' "$P/proof.meta"
check "the config has the reviewer" grep -q 'reviewer: { agent: opencode, model: qwen3.8-27b, reasoning: medium }' "$FY"
check "the config has the run caps with usd" grep -q 'per_run: { tokens: 12000000, turns: 1500, usd: 5 }' "$FY"
check "the config has the day caps with usd" grep -q 'per_day: { tokens: 24000000, turns: 2000, usd: 10 }' "$FY"
check "the endpoints are the example's: claude, and openrouter with the reviewer's model and its own name there" bash -c 'grep -q -x "  claude: {}" "$1" && grep -q "as: qwen/qwen3.8-27b, context: 131072, output: 32768, images: true, efforts: \[low, medium, high\], price: { input: 0.06, output: 1.96, cache_read: 0.059 }" "$1"' _ "$FY"
check "nothing of the operator's config is in it, and nothing of the old form" bash -c '! grep -q -E "models.example|of-the-operator|^(credentials|models):|local/" "$1"' _ "$FY"
check "the config has the tasks folder" grep -q -x "  tasks_dir: $TK" "$FY"
check "the config has the suites folder" grep -q -x "  suite_dir: $SU" "$FY"
check "the config has the realms and graphs" grep -q "dir: $YG/voluspa" "$FY"
check "the config has the engine" grep -q 'engine: unix:///run/user/1000/podman/podman.sock' "$FY"
# A grouped umbrella: the config's realms folder is <umbrella>/realms, its graphs folder is in libraries/.
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YT/grouped-umbrella.sh"
group_umbrella "$YG" "$T/ygg-grouped"
run "$SCRIPT" "${GBASE[@]}" --yggdrasil "$T/ygg-grouped" --any-ygg --name grouped --dry-run
PG="$(find "$D" -maxdepth 1 -name 'proof-grouped-*' | head -n 1)"
check "grouped umbrella: the config's realms folder is <umbrella>/realms" bash -c 'grep -A1 "^realms:" "$1" | grep -q -x -F "  dir: $2/realms"' _ "$PG/factory.yaml" "$T/ygg-grouped"
check "grouped umbrella: the graphs folder is in libraries/" grep -q -F "dir: $T/ygg-grouped/libraries/voluspa" "$PG/factory.yaml"
rm -rf "$PG"
check "no place is left to fill" bash -c '! grep -q "@[A-Z_]*@" "$1"' _ "$FY"
check "proof.meta is private (600)" bash -c '[ "$(stat -c %a "$1")" = 600 ]' _ "$P/proof.meta"
check "no credential value is in the config" bash -c '! grep -r -q "VALUE" "$1"' _ "$P"
check "no credential value is in the output" bash -c '! grep -q "VALUE" "$1"' _ "$T/out"
check "the plan names the graph" has "--graph"
rm -rf "$D"/proof-*
run proof --name second --dry-run --mode unattended --run-turns 10 --run-tokens 20 --day-turns 30 --day-tokens 40 "${AC[@]}"
P="$(made)"; FY="$P/factory.yaml"
check "the mode asked for is in the config" grep -q '^mode: unattended$' "$FY"
check "the caps asked for are in the config" grep -q 'per_run: { tokens: 20, turns: 10, usd: 5 }' "$FY"
check "the day caps asked for are in the config" grep -q 'per_day: { tokens: 40, turns: 30, usd: 10 }' "$FY"
check "the reviewer asked for is in the config" grep -q 'reviewer: { agent: claude-code, model: opus, reasoning: medium }' "$FY"

fi

if shard reasoning; then
# --- gallery-runtime T28: the reviewer's reasoning effort (F2)
rm -rf "$D"/proof-* "$T/ygg.calls"
run proof --name reason --dry-run
P="$(made)"; FY="$P/factory.yaml"
check "the reviewer role asks for reasoning medium by default" grep -q 'reviewer: { agent: opencode, model: qwen3.8-27b, reasoning: medium }' "$FY"
rm -rf "$D"/proof-*
run proof --name desfollow --dry-run --planner claude-code:opus
check "the designer follows the planner's model" grep -q -x '  designer: { agent: claude-code, model: opus, reasoning: low }' "$(made)/factory.yaml"
rm -rf "$D"/proof-*
run proof --name desown --dry-run --designer claude-code:haiku
check "--designer sets the designer's model" grep -q -x '  designer: { agent: claude-code, model: haiku, reasoning: low }' "$(made)/factory.yaml"
check "--designer leaves the planner alone" grep -q 'planner: { agent: claude-code, model: sonnet }' "$(made)/factory.yaml"
rm -rf "$D"/proof-*
runq proof --name desbad --dry-run --designer nonsense
check "a designer without a colon is refused" refuses "--designer"
rm -rf "$D"/proof-*
run proof --name reason --dry-run
P="$(made)"; FY="$P/factory.yaml"
check "the planner and the implementer have no reasoning" bash -c '! grep -E "^  (planner|implementer):" "$1" | grep -q reasoning' _ "$FY"
check "the plan says reviewer AGENT:MODEL (reasoning medium)" has "reviewer opencode:qwen3.8-27b (reasoning medium)"
check "the config with reasoning passes ygg doctor" grep -q -- "^doctor --project .*/project --config $FY\$" "$T/ygg.calls"
check "the config has no place left to fill" bash -c '! grep -q "@[A-Z_]*@" "$1"' _ "$FY"
rm -rf "$D"/proof-*
run proof --name reasonoff --dry-run --reviewer-reasoning off "${AC[@]}"
P="$(made)"
check "--reviewer-reasoning off writes off, for a claude-code reviewer too" grep -q 'reviewer: { agent: claude-code, model: opus, reasoning: off }' "$P/factory.yaml"
check "--reviewer-reasoning off shows in the plan" has "(reasoning off)"
for v in low high; do
  rm -rf "$D"/proof-*; run proof --name reasonv --dry-run --reviewer-reasoning "$v"
  check "--reviewer-reasoning $v writes $v" grep -q "reasoning: $v }" "$(made)/factory.yaml"
done
runq proof --name ok --reviewer-reasoning extreme;    check "a reasoning outside low, medium, high and off is refused" refuses "--reviewer-reasoning"
runq proof --name ok --reviewer-reasoning 'low }';    check "a reasoning with YAML characters is refused" refuses "--reviewer-reasoning"

fi

if shard serve; then
# --- model-endpoints T042: --serve says which of the operator's own endpoints serve the run
OWN=(--planner opencode:glimmer --implementer pi:glimmer --reviewer opencode:glimmer)
gone() { # the run's folder is there, with no copy of the operator's endpoints
  [ "$rc" -eq 2 ] && [ -d "$(made)" ] && ! grep -r -q models.example "$(made)" && [ ! -e "$(made)/factory.yaml" ] && has "removed $(made)/factory.yaml"
}
fresh; run proof --name own --dry-run --mode key-points "${OWN[@]}" --serve implementer,openrouter
P="$(made)"; FY="$T/dry.yaml"
check "a dry run with --serve exits 0" test "$rc" -eq 0
check "it keeps no copy of the endpoints, and says so" bash -c '[ ! -e "$1/factory.yaml" ] && ! grep -r -q models.example "$1" && grep -q -F "The copy in $1/factory.yaml (mode 600) goes when this dry run ends" "$2" && grep -q -F "removed $1/factory.yaml" "$2"' _ "$P" "$T/out"
check "the roles have the names of the config" bash -c 'grep -q -x "  implementer: { agent: pi, model: glimmer }" "$1" && grep -q -x "  reviewer: { agent: opencode, model: glimmer, reasoning: medium }" "$1"' _ "$FY"
check "the endpoints are the operator's, whole, with no comment line" bash -c 'diff <(sed -n "/^endpoints:/,/^serve:/p" "$1" | grep -v -E "^ *(#|$)|^serve:") <(sed -n "/^endpoints:/,\$p" "$2")' _ "$D/factory.yaml" "$FY"
check "once, and the example's are gone" bash -c '[ "$(grep -c "^endpoints:" "$1")" = 1 ] && ! grep -q "claude: {}" "$1"' _ "$FY"
check "nothing else of the operator's config is taken" bash -c '! grep -q -E "^serve:|of-the-operator|^mode: unattended" "$1"' _ "$FY"
check "the caps stay" grep -q 'per_run: { tokens: 12000000, turns: 1500, usd: 5 }' "$FY"
check "nothing of the old form is there" old_free <(grep -v 'as: ' "$FY")
check "the copy is the operator's to read alone" mode_is 600 "$FY"
check "no other file has the block" bash -c '[ "$(wc -l <"$1")" = 1 ] && grep -q "/factory.yaml$" "$1"' _ "$T/dry.has"
check "it says whose endpoints they are" has "the endpoints are those of $D/factory.yaml: change them there."
check "proof.meta keeps the place" grep -q -x 'serve implementer,openrouter' "$P/proof.meta"
check "the plan names it" has "--serve implementer,openrouter"
check "the run that it would start has --serve" bash -c 'grep "would run: timeout" "$1" | grep -q -e "--serve implementer.\?,openrouter"' _ "$T/out"
check "the dry run asks ygg who does each step and where, and prints it" bash -c 'grep -q -e "^run --project .*--serve implementer,openrouter --dry-run$" "$1" && grep -q "plan  opencode  glimmer  implementer" "$2"' _ "$T/ygg.calls" "$T/out"
check "--reviewer-reasoning off goes with it too" bash -c 'grep -q "reasoning: off }" "$1"' _ <(fresh; run proof --name off --dry-run "${OWN[@]}" --serve implementer --reviewer-reasoning off; cat "$FY")
fresh; run proof --name own --dry-run --escalation-stop --serve implementer
check "--escalation-stop goes with it: one gates line, and the whole block" bash -c '[ "$(grep -c -x "gates: { escalation: stop }" "$1")" = 1 ] && grep -q models.example "$1"' _ "$FY"
fresh; run proof --name own --dry-run "${OWN[@]}" --serve nowhere
check "a place that ygg refuses ends the dry run with exit 2, and the copy is gone" gone
fresh; FAKE_DOCTOR_ERROR="config: made up" run proof --name own "${OWN[@]}" --serve implementer
check "a config that doctor refuses: exit 2, and the copy is gone" gone
fresh; FAKE_DOCTOR_ERROR="config: made up" run proof --name own
check "without --serve nothing of the operator's is in it, and it stays" test -f "$(made)/factory.yaml"
fresh; FAKE_BUILD_RC=1 run proof --name own "${OWN[@]}" --serve implementer --build
check "a build that fails: exit 2, and the copy is gone" gone
fresh; FAKE_RUN_REFUSES=1 run proof --name own "${OWN[@]}" --serve implementer
check "a run that ygg refuses: exit 2, and the copy is gone" gone
printf 'default: [implementer]\n' >"$T/places.yaml"
fresh; (cd "$T" && run proof --name own --dry-run "${OWN[@]}" --serve places.yaml)
check "a run file is taken, by its whole path" bash -c 'grep -q -e "--serve $1/places.yaml --dry-run$" "$1/ygg.calls"' _ "$T"
runq proof --name own --dry-run --serve "$T/no-such.yaml"
check "a run file that is missing is refused, by name" refuses "no run file at $T/no-such.yaml"
for bad in "home'; touch $T/ran; '" 'a b' 'a
b' ''; do
  runq proof --name own --dry-run --serve "$bad"
  check "--serve '${bad//[[:cntrl:]]/ }' is refused, and nothing is made" bash -c '[ "$1" -eq 2 ] && [ -z "$2" ]' _ "$rc" "$(made)"
done
check "and no word of it was run" test ! -e "$T/ran"
D2="$T/it-plain"; mkdir -p "$D2"; printf 'sandbox:\n  engine: unix:///run/user/1000/podman/podman.sock\n' >"$D2/factory.yaml"
runc proof --name own --dry-run --folder "$D2" --serve implementer
check "--serve with no endpoints in the operator's config is refused, says where they belong and makes nothing" bash -c '[ "$1" -eq 2 ] && grep -q "$2/factory.yaml has no endpoints" "$3" && [ -z "$(find "$2" -name "proof-*")" ]' _ "$rc" "$D2" "$T/out"
D3="$T/it-link"; mkdir -p "$D3" "$T/arepo"; git init -q "$T/arepo"; cp "$D/factory.yaml" "$T/arepo/factory.yaml"; ln -s "$T/arepo/factory.yaml" "$D3/factory.yaml"
runc proof --name own --dry-run --folder "$D3" --serve implementer
check "--serve with a factory.yaml that is a link into a repository is refused, with the reason, and makes nothing" bash -c '[ "$1" -eq 2 ] && grep -q "$2/factory.yaml: it is in a git repository" "$3" && [ -z "$(find "$2" -name "proof-*")" ]' _ "$rc" "$D3" "$T/out"
runc proof --name own --dry-run --folder "$D3"
check "without --serve it takes no endpoints, so the link is no fault" test "$rc" -eq 0
for gone_flag in "--models $T/places.yaml" --reviewer-images; do
  # shellcheck disable=SC2086 # a flag and its value
  runq proof --name own --dry-run $gone_flag; check "${gone_flag%% *} is gone: the usage" refuses "[--serve WHERE]"
done
check "the usage says where --serve takes the endpoints from" has "WHERE: names of the endpoints in your DIR/factory.yaml"
# With --serve, ygg run alone knows which of these endpoints a step needs, and it refuses before the first session.
fresh; FAKE_DOCTOR=1 FAKE_RUN_RC=3 run proof --name go --env "$T/env-claude" --serve implementer
check "with --serve, a credential that is not set is left to ygg run, and the script says so" bash -c '[ "$1" -eq 3 ] && grep -q "not set: endpoints.openrouter.credential (OPENROUTER_API_KEY): ygg run refuses" "$2" && grep -q "^run --project" "$3"' _ "$rc" "$T/out" "$T/ygg.calls"
W="$(RUND)"
check "a run that stopped keeps its config, mode 600" mode_is 600 "$W/factory.yaml"
clearlogs; FAKE_DOCTOR=1 runc cont --env "$T/env-claude" --continue RUN-1 --approve ship-gate
check "--continue leaves such a credential to ygg too, and passes no --serve" bash -c '[ "$1" -eq 0 ] && grep -q "^approve RUN-1" "$2" && ! grep -q -e --serve "$2"' _ "$rc" "$T/ygg.calls"
clearlogs; FAKE_DOCTOR_ERROR="config: made up" runc cont --continue RUN-1 --resume
check "--continue never removes the config, which the run needs" bash -c '[ "$1" -eq 2 ] && [ -f "$2/factory.yaml" ]' _ "$rc" "$W"
clearlogs; runc cont --continue RUN-1 --resume --serve implementer; check "--continue refuses --serve as a setup flag" refusesc "keeps the config"
cp "$W/proof.meta" "$T/meta.serve"
sed 's/^serve .*/serve a b/' "$T/meta.serve" >"$W/proof.meta"
clearlogs; runc cont --continue RUN-1 --resume; check "a proof.meta with a bad place is refused" refusesc "no valid --serve"
sed 's|^reviewer .*|reviewer opencode:local/qwen3.8-27b|' "$T/meta.serve" >"$W/proof.meta"
clearlogs; runc cont --continue RUN-1 --resume; check "a folder from before the endpoints is refused, and it says why" refusesc "is from before the endpoints"
# An older yggdrasil has no helper for the endpoints.
mkdir -p "$T/old-ygg"; cp -R "$YGG_SCRIPTS/." "$T/old-ygg/"; rm "$T/old-ygg/lib/ygg-endpoints.sh"
runq env YGG_SCRIPTS="$T/old-ygg" "$SCRIPT" "${BASE[@]}" --name own --dry-run
check "an older yggdrasil without lib/ygg-endpoints.sh: refused, and named" refuses "lib/ygg-endpoints.sh is not there: update the checkout of yggdrasil"

fi

if shard hosts; then
# --- model-endpoints ruling 75: report.txt and the clipboard hold no host and no address of an endpoint
CB="$T/clipbin"; mkdir -p "$CB"; printf '#!/bin/sh\ncat >"%s/clipped.txt"\n' "$T" >"$CB/wl-copy"; chmod +x "$CB/wl-copy"
said="looking up models.example: [10.9.8.7]"
fresh; FAKE_SAYS="$said" FAKE_RUN_RC=1 WAYLAND_DISPLAY=wayland-0 PATH="$CB:$PATH" run proof --name go --serve implementer --clip
W="$(RUND)"
check "a run that failed: its exit code" test "$rc" -eq 1
check "the raw output has the host" grep -q -x -F "$said" "$W/run.txt"
check "report.txt has the endpoint's name in its place" grep -q -x -F "report: looking up implementer: [implementer]" "$W/report.txt"
check "and no host and no address, as the clipboard" bash -c '! grep -q -E "models\.example|10\.9\.8\.7" "$1/report.txt" "$2" && grep -q "report output" "$2"' _ "$W" "$T/clipped.txt"
fresh; FAKE_SAYS="lookup openrouter.ai: 10.9.8.7" FAKE_RUN_RC=3 run proof --name go; W="$(RUND)"
check "without --serve too" bash -c '! grep -q -E "openrouter\.ai|10\.9\.8\.7" "$1/report.txt" && grep -q "lookup openrouter: openrouter" "$1/report.txt"' _ "$W"
clearlogs; FAKE_SAYS="lookup openrouter.ai: 10.9.8.7" runc cont --continue RUN-1 --approve ship-gate
check "and after --continue" bash -c '! grep -q -E "openrouter\.ai|10\.9\.8\.7" "$1/report.txt"' _ "$W"

fi

if shard dry; then
# --- the dry run
rm -rf "$D"/proof-* "$T/ygg.calls" "$T/ygg.env"
run proof --name dry --dry-run
check "doctor ran" grep -q '^doctor ' "$T/ygg.calls"
check "ygg run never ran but to say who does each step and where" bash -c '[ "$(grep -c "^run" "$1")" = 1 ] && grep -q -e "^run .* --dry-run$" "$1"' _ "$T/ygg.calls"
check "and that is printed" has "  plan  opencode  glimmer  implementer"
check "the dry run says nothing was started and the credentials were not loaded" has "nothing was started and the credentials were not loaded"
check "the dry run's doctor has no credential" grep -q -x 'doctor: ' "$T/ygg.env"
check "doctor was given the project and the config" grep -q -- "--project .*/project --config .*/factory.yaml" "$T/ygg.calls"

fi

if shard guard; then
# --- the stale-binary guard: a ygg from PATH (not YGG_CMD) must have build facts (ygg-build.sh) that name the HEAD of
# the umbrella's odin
mkdir -p "$YG/odin"; git -C "$YG/odin" init -q -b main; printf 'x\n' >"$YG/odin/f"; git -C "$YG/odin" add f
git -C "$YG/odin" -c user.name=t -c user.email=t@example.invalid commit -q -m odin
head12="$(git -C "$YG/odin" rev-parse --short=12 HEAD)"
facts() { printf 'format: 1\nodin: %s\nsha256: %s\n' "$2" "$(sha256sum "$1" | cut -d' ' -f1)" >"$1.build.txt"; } # BINARY ODIN_COMMIT
build_cmd="run: $(cd "$YGG_SCRIPTS" && pwd)/ygg-build.sh --yggdrasil $YG"
rm -f "$FB/ygg.build.txt"
runq env -u YGG_CMD "$SCRIPT" "${GBASE[@]}" --name guard --dry-run
check "guard: a dry run with a ygg with no build facts is not refused" test "$rc" -eq 0
check "guard: it prints STALE and says to run the build script" has "proof-run: ygg guard: STALE: the ygg at $FB/ygg has no build facts"
check "guard: it gives the whole build command and says the dry run did not refuse" has "$build_cmd (a dry run: not refused)"
: >"$T/ygg.calls"
runq env -u YGG_CMD "$SCRIPT" "${GBASE[@]}" --name guard
check "guard: a real run with no build facts is refused, and makes nothing" refuses "$build_cmd"
check "guard: the refusal names --any-ygg" has "--any-ygg"
check "guard: no ygg verb ran before the refusal" test ! -s "$T/ygg.calls"
facts "$FB/ygg" 000000000000
runq env -u YGG_CMD "$SCRIPT" "${GBASE[@]}" --name guard
check "guard: a binary from another commit is refused, with both commits" refuses "built from odin 000000000000, but the checkout $YG/odin is at $head12"
runq env -u YGG_CMD "$SCRIPT" "${GBASE[@]}" --name guard --any-ygg --dry-run
check "guard: --any-ygg passes a stale binary and says so" bash -c '[ "$1" -eq 0 ] && grep -q -F "proof-run: ygg guard: skipped (--any-ygg)" "$2"' _ "$rc" "$T/out"
: >"$T/ygg.calls"
run env -u YGG_CMD "$SCRIPT" "${GBASE[@]}" --name guard --any-ygg
check "guard: a real run with --any-ygg and a stale binary runs, and says it skipped the check" bash -c '[ "$1" -eq 0 ] && grep -q -F "proof-run: ygg guard: skipped (--any-ygg)" "$2" && grep -q "^run " "$3"' _ "$rc" "$T/out" "$T/ygg.calls"
rm -rf "$D"/proof-*
facts "$FB/ygg" "$head12"
runq env -u YGG_CMD "$SCRIPT" "${GBASE[@]}" --name guard --dry-run
check "guard: a binary built from odin's HEAD passes" bash -c '[ "$1" -eq 0 ] && grep -q -F "proof-run: ygg guard: ok" "$2"' _ "$rc" "$T/out"
cp "$FB/ygg" "$T/ygg.keep"; printf '# rebuilt by hand\n' >>"$FB/ygg"
runq env -u YGG_CMD "$SCRIPT" "${GBASE[@]}" --name guard
check "guard: a binary changed after its facts were written is refused" refuses "is not the binary ygg-build.sh wrote"
mv "$T/ygg.keep" "$FB/ygg"
# YGG_CMD, one executable file, is guarded as the ygg from PATH is, by the facts beside it.
rm -f "$FB/ygg.build.txt"
runq "$SCRIPT" "${GBASE[@]}" --name guard --dry-run
check "guard: a YGG_CMD with no build facts is STALE in a dry run" bash -c '[ "$1" -eq 0 ] && grep -q -F "proof-run: ygg guard: STALE: the ygg at $2/ygg has no build facts" "$3"' _ "$rc" "$FB" "$T/out"
rm -f "$T/ygg.calls"
runq "$SCRIPT" "${GBASE[@]}" --name guard
check "guard: a real run with a stale YGG_CMD is refused, and makes nothing" refuses "$build_cmd"
check "guard: no ygg verb ran before the refusal" test ! -s "$T/ygg.calls"
runq "$SCRIPT" "${GBASE[@]}" --name guard --any-ygg --dry-run
check "guard: --any-ygg skips a stale YGG_CMD and says so" bash -c '[ "$1" -eq 0 ] && grep -q -F "proof-run: ygg guard: skipped (--any-ygg)" "$2"' _ "$rc" "$T/out"
facts "$FB/ygg" "$head12"
runq "$SCRIPT" "${GBASE[@]}" --name guard --dry-run
check "guard: a YGG_CMD built from odin's HEAD passes" bash -c '[ "$1" -eq 0 ] && grep -q -F "proof-run: ygg guard: ok" "$2"' _ "$rc" "$T/out"
rm -f "$FB/ygg.build.txt"
YGG_CMD="$FB/ygg --extra" runq "$SCRIPT" "${GBASE[@]}" --name guard --dry-run
check "guard: a YGG_CMD of several words is used unchecked, and the script says so" bash -c '[ "$1" -eq 0 ] && grep -q -F "proof-run: ygg guard: YGG_CMD ($2/ygg --extra) is not one executable file: it is used without checking" "$3"' _ "$rc" "$FB" "$T/out"
rm -f "$FB/ygg.build.txt"; rm -rf "$D"/proof-* "$YG/odin"

fi

if shard suites; then
# --- the suites folder is never listed or read
rm -rf "$D"/proof-*
PATH="$SH:$PATH" run proof --name shims --dry-run
check "the shimmed dry run exits 0" test "$rc" -eq 0
check "the shims were called" test -s "$T/shim.log"
check "no reader was called with the suites folder" bash -c '! grep -q -F -- "$1" "$2"' _ "$SU" "$T/shim.log"
check "no reader was called with a folder inside the suites folder" bash -c '! grep -q -F -- "tiny-task/v7" "$1"' _ "$T/shim.log"

fi

if shard run; then
# --- v0-T291: the run, the grade and the evidence
runit 0
check "exit 0: the script exits 0" test "$rc" -eq 0
check "exit 0: doctor, run, metrics, report in that order" test "$(calls)" = "doctor,run,metrics,report,record"
check "exit 0: the evidence wrapper asked for the ledger figures and the redacted report" test "$(evidence_calls)" -eq 2
check "run.txt holds the run's output" grep -q 'the run runs' "$(RUND)/run.txt"
check "report.txt holds the metrics and the report" bash -c 'grep -q "metrics output" "$1" && grep -q "report output" "$1"' _ "$(RUND)/report.txt"
check "the run's output was shown" has "the run runs"
check "the exit code is printed" has "exit code 0"
runit 5
check "exit 5: the script exits 5" test "$rc" -eq 5
check "exit 5: doctor, run, metrics, report" test "$(calls)" = "doctor,run,metrics,report,record"
for c in 1 3 4 124; do
  runit "$c"
  check "exit $c: the script exits $c" test "$rc" -eq "$c"
  case "$c" in
    3 | 4) check "exit $c: no grade (the run graded itself), but metrics and report" test "$(calls)" = "doctor,run,metrics,report" ;;
    *) check "exit $c: no grade; doctor after the abnormal end, then metrics and report" test "$(calls)" = "doctor,run,doctor,metrics,report" ;;
  esac
  check "exit $c: the exit code is printed" has "exit code $c"
done
runit 3
check "exit 3: the output ends with the script's own --continue --approve command" bash -c 'tail -n 1 "$1" | grep -q -F "ygg-proof-run.sh --continue RUN-1 --approve ship-gate"' _ "$T/out"
check "exit 3: the --continue command names the folder and the credentials file" bash -c 'tail -n 1 "$1" | grep -q -F -- "--folder $2" && tail -n 1 "$1" | grep -q -F -- "--env $3"' _ "$T/out" "$D" "$ENVF"
check "exit 3: the raw approve command is still there, as a fallback" bash -c 'grep -F "ygg-engine.sh run" "$1" | grep -q -F "approve RUN-1 ship-gate --project"' _ "$T/out"
runit 4
check "exit 4: the output ends with the script's own --continue --resume command" bash -c 'tail -n 1 "$1" | grep -q -F "ygg-proof-run.sh --continue RUN-1 --resume"' _ "$T/out"
check "exit 4: the raw resume command is still there, as a fallback" bash -c 'grep -F "ygg-engine.sh run" "$1" | grep -q -F "resume RUN-1 --project"' _ "$T/out"
runit 0 --mode unattended
RL="$(grep '^run ' "$T/ygg.calls")"
check "run gets the task's instruction.md as the brief" bash -c 'grep -q -F -- "--brief $1/tiny-task/instruction.md" <<<"$2"' _ "$TK" "$RL"
check "run gets the design input, absolute" bash -c 'grep -q -F -- "--design $2" <<<"$1"' _ "$RL" "$(cd -P "$DI" && pwd -P)"
check "run gets --graph software" bash -c 'grep -q -F -- "--graph software" <<<"$1"' _ "$RL"
check "run gets the mode asked for" bash -c 'grep -q -F -- "--mode unattended" <<<"$1"' _ "$RL"
check "run gets the filled config and the project" bash -c 'grep -q -E -- "--config [^ ]*/proof-go-[0-9-]+/factory.yaml" <<<"$1" && grep -q -E -- "--project [^ ]*/project" <<<"$1"' _ "$RL"
check "no credential value is in any argument" bash -c '! grep -q VALUE "$1"' _ "$T/ygg.calls"
check "run has both credentials in its environment" grep -q -x 'run: CLAUDE_CODE_OAUTH_TOKEN OPENROUTER_API_KEY ' "$T/ygg.env"
check "the doctor before the run has both too, so it sees what the run will see" grep -q -x 'doctor: CLAUDE_CODE_OAUTH_TOKEN OPENROUTER_API_KEY ' "$T/ygg.env"
fresh; plant_base; FAKE_RUN_RC=0 run proof --name go --baseline "$OLD"
check "--baseline: metrics --compare follows metrics, on a project that holds both runs" test "$(grep -E '^metrics' "$T/ygg.calls" | grep -v -e '^metrics --ledger ' | paste -sd'|' -)" = "metrics RUN-1 --project $(RUND)/project|metrics --compare $OLD RUN-1 --project $(RUND)/compare"
check "--baseline: the baseline in another proof folder is found and compared" grep -q -F "compare $OLD to RUN-1: {\"pending\":\"\",\"marker\":\"BASELINE-MARK\"}" "$(RUND)/report.txt"
check "--baseline: the comparison is printed as given, with no verdict of the script" bash -c '! grep -q -i -E "better|worse|improv|verdict" "$1"' _ "$T/out"
fresh; plant_base; FAKE_RUN_RC=3 run proof --name go --baseline "$OLD"
check "--baseline with exit 3: the output still ends with the --continue command" bash -c 'tail -n 1 "$1" | grep -q -F -- "--continue RUN-1 --approve ship-gate"' _ "$T/out"
fresh
FAKE_PLANT=fake-claude-VALUE-1 FAKE_RUN_RC=0 run proof --name go
check "a planted credential value is not in the printed output" hasnt "fake-claude-VALUE-1"
check "a planted credential value is not in report.txt" bash -c '! grep -q -F fake-claude-VALUE-1 "$1"' _ "$(RUND)/report.txt"
check "a planted credential value is not in run.txt" bash -c '! grep -q -F fake-claude-VALUE-1 "$1"' _ "$(RUND)/run.txt"
check "the planted value was replaced, not dropped" grep -q 'REDACTED' "$(RUND)/report.txt"
fresh
FAKE_RUN_RC=0 run proof --name go --build
check "--build: sandbox build --all --config runs before doctor and the run" test "$(calls)" = "sandbox,doctor,run,metrics,report,record"
check "--build: the build call has --all and --config" grep -q -E '^sandbox build --all --config [^ ]*/factory.yaml$' "$T/ygg.calls"
fresh; FAKE_NO_IMAGE=1 FAKE_RUN_RC=0 run proof --name go --build
check "--build with the gateway's image missing: it is built, doctor passes and the run starts" bash -c '[ "$1" -eq 0 ] && [ "$2" = "sandbox,doctor,run,metrics,report,record" ]' _ "$rc" "$(calls)"
fresh; FAKE_NO_IMAGE=1 FAKE_RUN_RC=0 run proof --name go
check "the image missing with no --build: refused, and nothing is built or run" bash -c '[ "$1" -eq 2 ] && [ "$2" = doctor ]' _ "$rc" "$(calls)"
fresh; FAKE_BUILD_RC=1 FAKE_PLANT=fake-claude-VALUE-1 FAKE_RUN_RC=0 run proof --name go --build
check "a build that fails: refused (exit 2), with no doctor and no run" bash -c '[ "$1" -eq 2 ] && [ "$2" = sandbox ] && grep -q "the images could not be built (exit code 1); nothing was spent" "$3"' _ "$rc" "$(calls)" "$T/out"
check "and the build's output is shown and kept in run.txt, with no credential in it" bash -c 'grep -q "build saw \[REDACTED\]" "$1" && grep -q "build saw \[REDACTED\]" "$2/run.txt" && ! grep -r -q VALUE "$1" "$2"' _ "$T/out" "$(RUND)"
fresh; FAKE_NO_IMAGE=1 run proof --name go --build --dry-run
check "a dry run with --build and the image missing: not refused, and nothing is built" bash -c '[ "$1" -eq 0 ] && [ "$2" = doctor,run ]' _ "$rc" "$(calls)"
check "it says that the run builds the image first" has "not a fault yet: the run builds the images first (--build)"
check "it shows the build before the run" bash -c 'grep -A1 "would run: .* sandbox build --all --config " "$1" | tail -n 1 | grep -q "would run: timeout "' _ "$T/out"
fresh; FAKE_NO_IMAGE=1 FAKE_DOCTOR_ERROR="graphs: a made-up fault" run proof --name go --build --dry-run
check "a dry run with --build and another error too: refused" bash -c '[ "$1" -eq 2 ] && grep -q "ygg doctor refused the config" "$2"' _ "$rc" "$T/out"
fresh; FAKE_NO_IMAGE=1 FAKE_DOCTOR_RC=2 run proof --name go --build --dry-run
check "a dry run with --build and a doctor that ended with another code than 1: refused" bash -c '[ "$1" -eq 2 ] && grep -q "ygg doctor refused the config" "$2"' _ "$rc" "$T/out"
fresh; FAKE_NO_IMAGE=1 run proof --name go --dry-run
check "a dry run with no --build and the image missing: refused" bash -c '[ "$1" -eq 2 ] && grep -q "ygg doctor refused the config" "$2"' _ "$rc" "$T/out"
fresh; FAKE_NO_IMAGE=1 FAKE_DOCTOR=1 run "$SCRIPT" --folder "$D" --tasks "$TK" --suites "$SU" --yggdrasil "$YG" --design "$DI" --any-ygg --env "$T/none-here" --name go --build --dry-run
check "a dry run with --build, the image missing and a credential in no source: refused for the credential" bash -c '[ "$1" -eq 2 ] && grep -q "not set: endpoints.claude.credential" "$2"' _ "$rc" "$T/out"
fresh
FAKE_RUN_RC=0 run proof --name go --dry-run
check "dry run: run never runs" bash -c '! grep "^run\|^grade" "$1" | grep -q -v -e " --dry-run$"' _ "$T/ygg.calls"
fresh
PATH="$SH:$PATH" FAKE_RUN_RC=0 run proof --name go --build
check "the shimmed full run exits 0" test "$rc" -eq 0
check "the shimmed full run called the readers" test -s "$T/shim.log"
check "the full run called no reader with the suites folder" bash -c '! grep -q -F -- "$1" "$2"' _ "$SU" "$T/shim.log"
check "the full run called no reader with a folder inside the suites folder" bash -c '! grep -q -F -- "tiny-task/v7" "$1"' _ "$T/shim.log"

fi

if shard filter; then
# --- v0-T291 review: least privilege, any byte, the run's exit code, signals, umask
runit 0
check "least privilege: only run and the doctor before it have the credentials" bash -c 'grep -q -x "run: CLAUDE_CODE_OAUTH_TOKEN OPENROUTER_API_KEY " "$1" && ! grep -E "^(grade|metrics|report|status): ." "$1"' _ "$T/ygg.env"
check "least privilege: metrics and report ran without them" bash -c 'for s in metrics report; do grep -q -x "$s: " "$1" || exit 1; done' _ "$T/ygg.env"
fresh; plant_base; FAKE_RUN_RC=0 run proof --name go --build --baseline "$OLD"
check "least privilege: sandbox build and metrics --compare ran without them" bash -c 'grep -q -x "sandbox: " "$1" && ! grep -E "^(sandbox|metrics): ." "$1"' _ "$T/ygg.env"
fresh
LC_ALL=C.UTF-8 FAKE_BAD=1 FAKE_PLANT=fake-claude-VALUE-1 FAKE_RUN_RC=3 run proof --name go
check "an invalid UTF-8 byte does not stop the run: its exit code 3 is kept" test "$rc" -eq 3
check "an invalid byte: the planted value is gone from run.txt" bash -c '! grep -a -q -F fake-claude-VALUE-1 "$1"' _ "$(RUND)/run.txt"
check "an invalid byte: the byte survives in run.txt" python3 -I -c 'import sys; sys.exit(0 if b"bad \xff byte [REDACTED]" in open(sys.argv[1],"rb").read() else 1)' "$(RUND)/run.txt"
check "an invalid byte: the report is still made" grep -q 'metrics output' "$(RUND)/report.txt"
# A filter that fails: the run's exit code and the hint stay.
FP="$T/failpy"; mkdir -p "$FP"; REALPY="$(command -v python3)"
printf '#!/bin/sh\ncase "$*" in *"-u -c"*) exit 1 ;; esac\nexec "%s" "$@"\n' "$REALPY" >"$FP/python3"; chmod +x "$FP/python3"
fresh
PATH="$FP:$PATH" FAKE_PLANT=fake-claude-VALUE-1 FAKE_RUN_RC=3 run proof --name go
check "a failing output filter: the script still exits with the run's code 3" test "$rc" -eq 3
check "a failing output filter: the output ends with the --continue command" bash -c 'tail -n 1 "$1" | grep -q -F -- "--continue RUN-1 --approve ship-gate"' _ "$T/out"
check "a failing output filter: no credential value is printed" hasnt "fake-claude-VALUE-1"
check "a failing output filter: the metrics call still happened" grep -q '^metrics ' "$T/ygg.calls"
# Signals: TERM to the script reaches the run.
fresh; rm -f "$T/run.pid"
sleep 1
FAKE_SLEEP=20 FAKE_RUN_RC=0 "$SCRIPT" "${BASE[@]}" --name go >"$T/out" 2>&1 &
spid=$!
for _ in $(seq 1 50); do [ -s "$T/run.pid" ] && break; sleep 0.1; done
rpid="$(cat "$T/run.pid" 2>/dev/null || echo 0)"
check "the fake run is running before the signal" kill -0 "$rpid"
kill -TERM "$spid" 2>/dev/null
for _ in $(seq 1 50); do kill -0 "$spid" 2>/dev/null || break; sleep 0.1; done
check "TERM to the script ends the script" bash -c '! kill -0 "$1" 2>/dev/null' _ "$spid"
check "TERM to the script ends the run too" bash -c '! kill -0 "$1" 2>/dev/null' _ "$rpid"
kill -KILL "$spid" "$rpid" 2>/dev/null; wait "$spid" 2>/dev/null
check "the run's files are private (600)" mode_is 600 "$(RUND)/run.txt"
# Only the script's own files are private: the project and what ygg makes in it keep the caller's umask (022 here).
runit 0
check "umask: the project folder follows the caller's umask (755)" mode_is 755 "$(RUND)/project"
check "umask: the run folder ygg made follows it (755)" mode_is 755 "$(RUND)/project/.factory/runs/RUN-1"
check "umask: a file ygg made follows it (644)" mode_is 644 "$(RUND)/project/.factory/runs/RUN-1/run.json"
check "umask: the project's git files follow it (644)" mode_is 644 "$(RUND)/project/umbrella.yaml"
for f in proof.meta run.txt report.txt run.rc; do check "umask: the script's own $f is private (600)" mode_is 600 "$(RUND)/$f"; done
check "the exit line labels 137 and 141" bash -c 'grep -q "137" "$1" && grep -q "141" "$1"' _ "$SCRIPT"

fi

if shard signals; then
# --- v0-T291 review round 2: the process group, a stop before the run, a filter that fails closed
rm -f "$T/timeout.args"; fresh
FAKE_RUN_RC=0 run proof --name go --dry-run
DRYL="$(grep 'would run: timeout' "$T/out" | head -n 1)"
check "the dry run shows the timeout command without --foreground" bash -c '[[ $1 == *"timeout --signal=INT --kill-after=2m 8h "* && $1 != *foreground* ]]' _ "$DRYL"
fresh
FAKE_RUN_RC=0 run proof --name go
check "the timeout that ran is the one the dry run showed" test "$(head -n 1 "$T/timeout.args" | cut -d' ' -f1-3)" = "--signal=INT --kill-after=2m 8h"
check "timeout runs without --foreground (it gets its own process group)" bash -c '! grep -q foreground "$1"' _ "$T/timeout.args"
check "the script header shows the same timeout command" bash -c 'grep -q -F "timeout --signal=INT --kill-after=2m WALL" "$1" && ! grep -q "timeout --foreground" "$1"' _ "$SCRIPT"
# TERM while the sandbox build sleeps: the run is never started.
fresh; rm -f "$T/build.pid" "$T/run.pid"; sleep 1
FAKE_BUILD_SLEEP=20 FAKE_RUN_RC=0 "$SCRIPT" "${BASE[@]}" --name go --build >"$T/out" 2>&1 &
spid=$!
for _ in $(seq 1 50); do [ -s "$T/build.pid" ] && break; sleep 0.1; done
bpid="$(cat "$T/build.pid" 2>/dev/null || echo 0)"
check "the fake build is running before the signal" kill -0 "$bpid"
kill -TERM "$spid" 2>/dev/null
for _ in $(seq 1 50); do kill -0 "$spid" 2>/dev/null || break; sleep 0.1; done
kill -KILL "$spid" 2>/dev/null || true # never wait without a bound
wait "$spid" 2>/dev/null; rc=$?
check "TERM during the build: the script exits 143" test "$rc" -eq 143
check "TERM during the build: ygg run is never called" bash -c '! grep -q "^run " "$1"' _ "$T/ygg.calls"
check "TERM during the build: the output says the run was not started" has "not started"
check "TERM during the build: the build is gone" bash -c '! kill -0 "$1" 2>/dev/null' _ "$bpid"
kill -KILL "$spid" "$bpid" 2>/dev/null
# An env file that cannot be loaded: refused before the build and the run, no value is shown.
printf 'CLAUDE_CODE_OAUTH_TOKEN=fake-claude-VALUE-1\nOPENROUTER_API_KEY=fake-router-VALUE-2\nif then (\n' >"$T/env-broken"
fresh
FAKE_PLANT=fake-claude-VALUE-1 FAKE_RUN_RC=0 run proof --name go --env "$T/env-broken"
check "an env file that cannot be sourced: no credential value is printed" bash -c '! grep -q VALUE "$1"' _ "$T/out"
check "an env file that cannot be sourced: it is named, and nothing was spent" has "the credentials file $T/env-broken could not be loaded; nothing was spent"
check "an env file that cannot be sourced: ygg run is not called" bash -c '! grep -q "^run " "$1"' _ "$T/ygg.calls"
check "an env file that cannot be sourced: the exit code is not 0" test "$rc" -ne 0
check "an env file that cannot be sourced: no credential value in the kept files" bash -c '! grep -r -a -q VALUE "$1"' _ "$(RUND)"

# --- v0-T291 review round 3: a bad credentials line is never echoed; INT stops the build too
printf 'CLAUDE_CODE_OAUTH_TOKEN=fake-claude-VALUE-1 (\nOPENROUTER_API_KEY=fake-router-VALUE-2\n' >"$T/env-badline"
fresh
FAKE_PLANT=fake-claude-VALUE-1 FAKE_RUN_RC=0 run proof --name go --env "$T/env-badline"
check "a bad credentials line: the value is nowhere in stdout or stderr" bash -c '! grep -q VALUE "$1"' _ "$T/out"
check "a bad credentials line: the value is in no kept file" bash -c '! grep -r -a -q VALUE "$1"' _ "$(RUND)"
check "a bad credentials line: it says the file could not be loaded" has "could not be loaded; nothing was spent"
check "a bad credentials line: ygg run is not called" bash -c '! grep -q "^run " "$1"' _ "$T/ygg.calls"
# INT during the build (the script is started with SIGINT at its default, as a terminal would leave it).
fresh; rm -f "$T/build.pid" "$T/run.pid"; sleep 1
FAKE_BUILD_SLEEP=20 FAKE_RUN_RC=0 python3 -I -c 'import os, signal, sys; signal.signal(signal.SIGINT, signal.SIG_DFL); os.execv(sys.argv[1], sys.argv[1:])' "$SCRIPT" "${BASE[@]}" --name go --build >"$T/out" 2>&1 &
spid=$!
for _ in $(seq 1 50); do [ -s "$T/build.pid" ] && break; sleep 0.1; done
bpid="$(cat "$T/build.pid" 2>/dev/null || echo 0)"
check "the fake build is running before INT" kill -0 "$bpid"
kill -INT "$spid" 2>/dev/null
# The build must stop because of the signal, within 5 s (the fake build sleeps 20 s and ignores INT).
for _ in $(seq 1 50); do kill -0 "$bpid" 2>/dev/null || break; sleep 0.1; done
check "INT during the build: the build is gone within 5 s" bash -c '! kill -0 "$1" 2>/dev/null' _ "$bpid"
for _ in $(seq 1 50); do kill -0 "$spid" 2>/dev/null || break; sleep 0.1; done
check "INT during the build: the script is gone within 10 s" bash -c '! kill -0 "$1" 2>/dev/null' _ "$spid"
kill -KILL "$bpid" 2>/dev/null
kill -KILL "$spid" 2>/dev/null || true # never wait without a bound
wait "$spid" 2>/dev/null; rc=$?
check "INT during the build: the script exits 130" test "$rc" -eq 130
check "INT during the build: ygg run is never called" bash -c '! grep -q "^run " "$1"' _ "$T/ygg.calls"
check "INT during the build: the output says the run was not started" has "not started"
check "INT during the build: the build is gone" bash -c '! kill -0 "$1" 2>/dev/null' _ "$bpid"
kill -KILL "$spid" "$bpid" 2>/dev/null

fi

if shard procgroup; then
# --- the ouroboric review (C1): a terminal's Ctrl-C and hang-up reach the script's whole process group
# The script is started as a terminal starts it: in its own process group, with SIGINT and SIGHUP at their defaults.
startg() { # ARGS...: the script in the background; spid is its pid and its process group
  python3 -I -c 'import os, signal, sys; os.setpgid(0, 0); signal.signal(signal.SIGINT, signal.SIG_DFL); signal.signal(signal.SIGHUP, signal.SIG_DFL); os.execv(sys.argv[1], sys.argv[1:])' "$SCRIPT" "${BASE[@]}" "$@" >"$T/out" 2>&1 &
  spid=$!
}
waitfor() { for _ in $(seq 1 50); do [ -s "$1" ] && break; sleep 0.1; done; } # FILE: at most 5 s
gone() { for _ in $(seq 1 150); do kill -0 "$1" 2>/dev/null || return 0; sleep 0.1; done; return 1; } # PID: at most 15 s
pgid_of() { ps -o pgid= -p "$1" 2>/dev/null | tr -d ' '; }
reap() { # what a failing case leaves: the script's group and the fake run's group (timeout's)
  kill -KILL -- "-$spid" 2>/dev/null; [ -z "${rpg:-}" ] || kill -KILL -- "-$rpg" 2>/dev/null
  kill -KILL "$spid" 2>/dev/null || true # never wait without a bound
  wait "$spid" 2>/dev/null
}
for sig in INT HUP; do
  fresh; rm -f "$T/run.pid"; sleep 1
  FAKE_TRAP=1 startg --name go
  waitfor "$T/run.pid"; rpid="$(cat "$T/run.pid" 2>/dev/null || echo 0)"; rpg="$(pgid_of "$rpid")"
  check "$sig to the group: the fake run is running before the signal" kill -0 "$rpid"
  sleep 0.5
  kill -s "$sig" -- "-$spid" 2>/dev/null
  run_alive=1 rc=999
  if gone "$spid"; then
    kill -0 "$rpid" 2>/dev/null || run_alive=0 # the moment the script has ended, the run must be over
    wait "$spid" 2>/dev/null; rc=$?
  fi
  check "$sig to the group: the script ends (within 15 s)" test "$rc" -ne 999
  check "$sig to the group: the script does not end before the run" test "$run_alive" -eq 0
  check "$sig to the group: the script's exit code is the run's (3)" test "$rc" -eq 3
  check "$sig to the group: the run's shutdown lines are in run.txt" bash -c 'grep -q "shutdown line 4" "$1" && grep -q "the run shut down" "$1"' _ "$(RUND)/run.txt"
  check "$sig to the group: the run got the signal once" test "$(grep -c "the run got" "$(RUND)/run.txt")" = 1
  check "$sig to the group: report.txt is made after the run" grep -q 'metrics output' "$(RUND)/report.txt"
  reap
done
# A terminal that closes: the kernel hangs up the session (the script leads it here), and every later write to the
# terminal fails. The script must still stop the run, keep its exit code and make the report. FIRST is a signal that
# comes just before, while the run is still shutting down (a Ctrl-C to the script's group, a TERM to the script), or
# "none".
cat >"$T/pty.py" <<'PY2'
import os, pty, select, signal, sys, time
first, ready, argv = sys.argv[1], sys.argv[2], sys.argv[3:]
pid, fd = pty.fork()
if pid == 0:
    signal.signal(signal.SIGINT, signal.SIG_DFL)
    signal.signal(signal.SIGHUP, signal.SIG_DFL)
    os.execv(argv[0], argv)
def drain(secs):
    end = time.time() + secs
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.1)
        if r:
            try:
                os.read(fd, 4096)
            except OSError:
                return
end = time.time() + 5
while time.time() < end and not os.path.exists(ready):
    drain(0.1)
drain(0.5)
if first != "none":
    if first == "INT":
        os.killpg(pid, signal.SIGINT)  # a Ctrl-C reaches the script's whole process group (it leads its own)
    else:
        os.kill(pid, getattr(signal, "SIG" + first))  # a TERM is sent to the script
    drain(0.3)  # the run is shutting down (it takes a second) when the terminal closes
os.close(fd)  # the terminal closes
end = time.time() + 15
while time.time() < end:
    p, status = os.waitpid(pid, os.WNOHANG)
    if p:
        print("rc=%d" % os.waitstatus_to_exitcode(status))
        sys.exit(0)
    time.sleep(0.1)
os.kill(pid, signal.SIGKILL)
os.waitpid(pid, 0)
print("rc=still-running")
PY2
for first in none INT TERM; do
  case "$first" in none) what="a closed terminal" ;; *) what="$first, then a closed terminal" ;; esac
  fresh; rm -f "$T/run.pid"; sleep 1
  FAKE_TRAP=1 timeout 60 python3 -I "$T/pty.py" "$first" "$T/run.pid" "$SCRIPT" "${BASE[@]}" --name go >"$T/pty.out" 2>&1
  rpid="$(cat "$T/run.pid" 2>/dev/null || echo 0)"; rpg="$(pgid_of "$rpid")"
  check "$what: the script ends with the run's exit code (3)" grep -q -x 'rc=3' "$T/pty.out"
  check "$what: the run is stopped, no process is left" bash -c '[ "$1" != 0 ] && ! kill -0 "$1" 2>/dev/null && { [ -z "$2" ] || ! pgrep -g "$2" >/dev/null; }' _ "$rpid" "$rpg"
  check "$what: the run's shutdown lines are in run.txt" grep -q "the run shut down" "$(RUND)/run.txt"
  check "$what: report.txt is made" grep -q 'metrics output' "$(RUND)/report.txt"
  check "$what: what the script prints after it is kept in hangup.txt" bash -c 'grep -q "exit code 3" "$1" && grep -q -F -- "--continue RUN-1" "$1"' _ "$(RUND)/hangup.txt"
  check "$what: hangup.txt, run.stop and run.hup are private (600)" bash -c 'for f in hangup.txt run.hup; do [ "$(stat -c %a "$1/$f")" = 600 ] || exit 1; done; [ ! -e "$1/run.stop" ] || [ "$(stat -c %a "$1/run.stop")" = 600 ]' _ "$(RUND)"
  [ -z "$rpg" ] || kill -KILL -- "-$rpg" 2>/dev/null
done

# --- the ouroboric review (T2): the real wall clock ends the run and what it started
fresh; rm -f "$T/run.pid" "$T/child.pid"; sleep 1
FAKE_SLEEP=20 FAKE_CHILD=1 timeout 60 "$SCRIPT" "${BASE[@]}" --name go --wall 2s >"$T/out" 2>&1; rc=$?
rpid="$(cat "$T/run.pid" 2>/dev/null || echo 0)"; cpid="$(cat "$T/child.pid" 2>/dev/null || echo 0)"
check "--wall 2s: the script exits 124" test "$rc" -eq 124
check "--wall 2s: the fake run is gone" bash -c '[ "$1" != 0 ] && ! kill -0 "$1" 2>/dev/null' _ "$rpid"
check "--wall 2s: the child the run started is gone" bash -c '[ "$1" != 0 ] && ! kill -0 "$1" 2>/dev/null' _ "$cpid"
kill -KILL "$rpid" "$cpid" 2>/dev/null

fi

if shard baseline; then
# --- the ouroboric review (I2): after an abnormal end, ygg doctor names what the run left
runit 137
check "exit 137: the script exits 137" test "$rc" -eq 137
check "exit 137: doctor runs after the run, before the evidence" test "$(calls)" = "doctor,run,doctor,metrics,report"
check "exit 137: that doctor gets the project and the config" bash -c 'sed -n 3p "$1" | grep -q -E -- "^doctor --project [^ ]*/proof-go-[0-9-]+/project --config [^ ]*/proof-go-[0-9-]+/factory.yaml$"' _ "$T/ygg.calls"
check "exit 137: that doctor has no credential, and its heading says so" bash -c '[ "$(grep -c -x "doctor: " "$1")" = 1 ] && grep -q "^## ygg doctor .*has no credentials file" "$2"' _ "$T/ygg.env" "$(RUND)/report.txt"
check "exit 137: the report says that doctor names what is left, and gives the command that removes it" bash -c 'grep -q "^## ygg doctor .*it names what the run left and removes nothing" "$2/report.txt" && grep -q -F -x "$1 run clean --project $2/project --config $2/factory.yaml --apply" "$2/report.txt" && ! grep -q "^run clean" "$3"' _ "$YGG_CMD" "$(RUND)" "$T/ygg.calls"
check "exit 137: the doctor's output is in report.txt" grep -q -F '## ygg doctor' "$(RUND)/report.txt"
runit 0
check "exit 0: no command to clean up" bash -c '! grep -q "run clean" "$1/report.txt"' _ "$(RUND)"
check "exit 0: no doctor after the run" test "$(calls)" = "doctor,run,metrics,report,record"

# --- the ouroboric review (C2): a baseline is found in its own proof folder, or refused before anything starts
nothing_started() { [ "$rc" -eq 2 ] && [ ! -s "$T/ygg.calls" ] && [ -z "$(find "$D" -maxdepth 1 -name 'proof-go-*')" ]; }
fresh; plant_base; run proof --name go --baseline 20200101-000000-ffffff
check "a baseline no proof folder holds: exit 2, nothing started, no folder made" nothing_started
check "a baseline no proof folder holds: it says so" has "no proof folder under"
fresh; plant_base; plant_base "$OLD" proof-old2-20200102-000000; run proof --name go --baseline "$OLD"
check "a baseline two proof folders hold: exit 2, nothing started, no folder made" nothing_started
check "a baseline two proof folders hold: it says so" has "2 proof folders under"
fresh; plant_base; run proof --name go --dry-run --baseline "$OLD"
check "the dry run names the baseline it found and its folder" bash -c 'grep -F "baseline run $2" "$1" | grep -q -F "proof-old-20200101-000000"' _ "$T/out" "$OLD"

fi

if shard continue; then
# --- the ouroboric review (I1): --continue continues a stopped or paused run inside the script
fresh; plant_base; FAKE_RUN_RC=3 run proof --name go --baseline "$OLD"; W="$(RUND)"; clearlogs
FAKE_PLANT=fake-claude-VALUE-1 runc cont --continue RUN-1 --approve ship-gate --note 'looks right'
check "--continue --approve after 3: exit 0, the continuation's code" test "$rc" -eq 0
check "--continue --approve: doctor, approve, metrics, the compare, report" test "$(calls)" = "doctor,approve,metrics,metrics,report,record"
check "--continue --approve: approve gets the run, the gate, the project and the note" grep -q -x -F "approve RUN-1 ship-gate --project $W/project --note looks right" "$T/ygg.calls"
check "--continue --approve: it runs under the same timeout" bash -c 'head -n 1 "$1" | grep -q -F -- "--signal=INT --kill-after=2m 8h $2 run approve RUN-1 ship-gate"' _ "$T/timeout.args" "$FB/ygg"
check "--continue: only approve and the doctor before it have the credentials" bash -c 'grep -q -x "approve: CLAUDE_CODE_OAUTH_TOKEN OPENROUTER_API_KEY " "$1" && [ "$(grep -c -v -E "^(approve|doctor): " "$1")" = "$(grep -c -E "^[a-z]+: $" "$1")" ]' _ "$T/ygg.env"
check "--continue: the output is added to the folder's run.txt" bash -c 'grep -q "the run runs" "$1" && grep -q "approve runs" "$1"' _ "$W/run.txt"
check "--continue: a planted value is filtered from run.txt and the output" bash -c '! grep -q -F fake-claude-VALUE-1 "$1" && ! grep -q -F fake-claude-VALUE-1 "$2" && grep -q REDACTED "$1"' _ "$W/run.txt" "$T/out"
check "--continue: the recorded baseline is compared" grep -q -x -F "metrics --compare $OLD RUN-1 --project $W/compare" "$T/ygg.calls"
check "--continue: the report is added to report.txt" bash -c '[ "$(grep -c "^# proof run go: run RUN-1" "$1")" = 2 ] && grep -q "^## ygg view metrics" "$1"' _ "$W/report.txt"
check "--continue: run.txt and report.txt stay private, the compare folder is private" bash -c '[ "$(stat -c %a "$1/run.txt")" = 600 ] && [ "$(stat -c %a "$1/report.txt")" = 600 ] && [ "$(stat -c %a "$1/compare")" = 700 ]' _ "$W"
check "--continue: no new proof folder" test "$(find "$D" -maxdepth 1 -name 'proof-go-*' | wc -l)" = 1
fresh; FAKE_RUN_RC=4 run proof --name go; W="$(RUND)"; clearlogs
FAKE_CONT_RC=3 runc cont --continue RUN-1 --resume
check "--continue --resume after 4: resume gets the run and the project" grep -q -x -F "resume RUN-1 --project $W/project" "$T/ygg.calls"
check "--continue --resume ending 3: no grade, metrics and report" test "$(calls)" = "doctor,resume,metrics,report"
check "--continue --resume ending 3: the exit code is 3" test "$rc" -eq 3
check "--continue --resume ending 3: the output ends with the next --continue command" bash -c 'tail -n 1 "$1" | grep -q -F "ygg-proof-run.sh --continue RUN-1 --approve ship-gate"' _ "$T/out"
clearlogs; FAKE_CONT_RC=0 runc cont --continue RUN-1 --resume
check "--continue --resume ending 0: doctor, resume, metrics, report" test "$(calls)" = "doctor,resume,metrics,report,record"
clearlogs; runc cont --continue RUN-1 --approve ship-gate --dry-run
check "--continue --dry-run: exit 0, approve never called" bash -c '[ "$1" -eq 0 ] && ! grep -q "^approve" "$2"' _ "$rc" "$T/ygg.calls"
check "--continue --dry-run: it shows the command under the timeout" bash -c 'grep "would run: timeout --signal=INT --kill-after=2m 8h" "$1" | grep -q -F "approve RUN-1 ship-gate --project"' _ "$T/out"
clearlogs; runc cont --continue NOPE-RUN --resume;                  check "--continue with no such run: refused before anything starts" refusesc "no proof folder under"
clearlogs; runc cont --continue RUN-1 --approve ship-gate --resume; check "--continue with --approve and --resume: refused" refusesc "only one"
clearlogs; runc cont --continue RUN-1;                              check "--continue with no action: refused" refusesc "--approve GATE, --reject GATE --reason TEXT, --resume or --retry TASK"
clearlogs; runc cont --approve ship-gate;                           check "--approve without --continue: refused" refusesc "go with --continue"
clearlogs; runc cont --continue RUN-1 --resume --note hi;           check "--note without --approve: refused" refusesc "--note goes with --approve"
clearlogs; runc cont --continue RUN-1 --resume --name other;        check "--continue with a setup flag: refused" refusesc "keeps the config"
clearlogs; runc cont --continue RUN-1 --approve ship-gate --note $'a\nb'; check "--note with a control character: refused" refusesc "control character"
clearlogs; LC_ALL=C runc cont --continue RUN-1 --approve ship-gate --note $'a\xe2\x80\xa8b'; check "--note with U+2028: refused" refusesc "control character"
clearlogs; LC_ALL=C runc cont --continue RUN-1 --approve ship-gate --note $'a\xe2\x80\xa9b'; check "--note with U+2029: refused" refusesc "control character"
clearlogs; LC_ALL=C runc cont --continue RUN-1 --approve ship-gate --note $'a\xc2\x85b'; check "--note with a C1 control (NEL): refused" refusesc "control character"
clearlogs; LC_ALL=C runc cont --continue RUN-1 --approve ship-gate --note $'a\xc2\x9fb'; check "--note with the last C1 control: refused" refusesc "control character"
clearlogs; LC_ALL=C runc cont --continue RUN-1 --approve ship-gate --note $'a\xc2\xa0b'; check "--note with U+00A0 (not a control): kept" bash -c "! grep -q 'control character' '$T/out'"
clearlogs; runc cont --continue .. --resume;                        check "--continue .. is not a run id" refusesc "not a run id"
clearlogs; runc cont --continue RUN-1 --resume --reviewer-reasoning low; check "--continue refuses --reviewer-reasoning as a setup flag" refusesc "keeps the config"
fi

if shard reject; then
# --- gallery-runtime T29: --reject (F3), run as --approve is run
fresh; plant_base; FAKE_RUN_RC=3 run proof --name go --baseline "$OLD"; W="$(RUND)"; clearlogs
FAKE_PLANT=fake-claude-VALUE-1 runc cont --continue RUN-1 --reject ship-gate --reason 'the gallery has no empty state'
check "--reject after 3: exit 0, the continuation's code" test "$rc" -eq 0
check "--reject: doctor, reject, metrics, the compare, report" test "$(calls)" = "doctor,reject,metrics,metrics,report,record"
check "--reject: ygg run reject runs once, with the run, the gate, the reason and the project" bash -c '[ "$(grep -c "^reject " "$1")" = 1 ] && grep -q -x -F "reject RUN-1 ship-gate --reason the gallery has no empty state --project $2/project" "$1"' _ "$T/ygg.calls" "$W"
check "--reject: it runs under the same timeout" bash -c 'head -n 1 "$1" | grep -q -F -- "--signal=INT --kill-after=2m 8h $2 run reject RUN-1 ship-gate"' _ "$T/timeout.args" "$FB/ygg"
check "--reject: only reject and the doctor before it have the credentials" bash -c 'grep -q -x "reject: CLAUDE_CODE_OAUTH_TOKEN OPENROUTER_API_KEY " "$1" && [ "$(grep -c -v -E "^(reject|doctor): " "$1")" = "$(grep -c -E "^[a-z]+: $" "$1")" ]' _ "$T/ygg.env"
check "--reject: the output is added to the folder's run.txt" bash -c 'grep -q "the run runs" "$1" && grep -q "reject runs" "$1"' _ "$W/run.txt"
check "--reject: a planted value is filtered from run.txt and the output" bash -c '! grep -q -F fake-claude-VALUE-1 "$1" && ! grep -q -F fake-claude-VALUE-1 "$2" && grep -q REDACTED "$1"' _ "$W/run.txt" "$T/out"
check "--reject: the report header records the reviewer's reasoning" grep -q "reviewer opencode:qwen3.8-27b (reasoning medium); brief SHA-256" "$W/report.txt"
check "--reject: the report says what was continued" bash -c 'grep -q "(continued: reject ship-gate)" "$1"' _ "$W/report.txt"
clearlogs; FAKE_CONT_RC=3 runc cont --continue RUN-1 --reject ship-gate --reason 'again'
check "--reject ending 3: the exit code is 3, with no grade" bash -c '[ "$1" -eq 3 ] && [ "$2" = "doctor,reject,metrics,metrics,report" ]' _ "$rc" "$(calls)"
check "--reject ending 3: step 9 prints the --reject form beside the --approve one" bash -c 'grep -F -- "--continue RUN-1 --reject ship-gate --reason \"...\"" "$1" | grep -q -F -- "--folder $2" && tail -n 1 "$1" | grep -q -F -- "--continue RUN-1 --approve ship-gate"' _ "$T/out" "$D"
check "--reject ending 3: step 9 words the rejection as conditional" has "If ygg offered a rejection above"
check "--reject ending 3: the raw fallback names ygg run reject" bash -c 'grep -F "ygg-engine.sh run" "$1" | grep -q -F "reject RUN-1 ship-gate --reason"' _ "$T/out"
clearlogs; runc cont --continue RUN-1 --reject ship-gate --reason 'no' --dry-run
check "--reject --dry-run: exit 0, reject never called" bash -c '[ "$1" -eq 0 ] && ! grep -q "^reject" "$2"' _ "$rc" "$T/ygg.calls"
check "--reject --dry-run: it shows the command under the timeout" bash -c 'grep "would run: timeout --signal=INT --kill-after=2m 8h" "$1" | grep -q -F "reject RUN-1 ship-gate --reason no --project"' _ "$T/out"
clearlogs; runc cont --continue RUN-1 --reject ship-gate;                                   check "--reject without --reason: refused" refusesc "--reject needs --reason"
clearlogs; runc cont --continue RUN-1 --approve ship-gate --reason why;                     check "--reason without --reject: refused" refusesc "--reason goes with --reject"
clearlogs; runc cont --continue RUN-1 --resume --reason why;                                check "--reason with --resume: refused" refusesc "--reason goes with --reject"
clearlogs; runc cont --continue RUN-1 --reject ship-gate --approve ship-gate --reason why; check "--reject with --approve: refused" refusesc "only one"
clearlogs; runc cont --continue RUN-1 --reject ship-gate --resume --reason why;             check "--reject with --resume: refused" refusesc "only one"
clearlogs; runc cont --continue RUN-1 --reject ship-gate --reason why --note hi;            check "--note with --reject: refused" refusesc "--note goes with --approve"
clearlogs; runc cont --continue RUN-1 --reject ship-gate --reason '   ';                    check "--reject with a blank reason: refused" refusesc "--reason is blank"
clearlogs; runc cont --continue RUN-1 --reject ship-gate --reason $'a\nb';                  check "--reject with a control character in the reason: refused" refusesc "control character"
clearlogs; LC_ALL=C runc cont --continue RUN-1 --reject ship-gate --reason $'a\xe2\x80\xa8b';              check "--reject with U+2028 in the reason: refused" refusesc "control character"
clearlogs; LC_ALL=C runc cont --continue RUN-1 --reject ship-gate --reason $'a\xe2\x80\xa9b';              check "--reject with U+2029 in the reason: refused" refusesc "control character"
clearlogs; LC_ALL=C runc cont --continue RUN-1 --reject ship-gate --reason $'a\xc2\x85b'; check "--reject with a C1 control in the reason: refused" refusesc "control character"
clearlogs; runc cont --continue RUN-1 --reject 'a b' --reason why;                         check "--reject with a bad gate name: refused" refusesc "not a gate name"
clearlogs; runc cont --reject ship-gate --reason why;                                       check "--reject without --continue: refused" refusesc "go with --continue"
clearlogs; runc cont --reason why;                                                          check "--reason without --continue: refused" refusesc "go with --continue"
fresh; FAKE_RUN_RC=4 run proof --name go; W="$(RUND)"; clearlogs
cp "$W/proof.meta" "$T/meta.keep"
grep -v '^reviewer_reasoning ' "$T/meta.keep" >"$W/proof.meta"
clearlogs; runc cont --continue RUN-1 --resume --dry-run
check "--continue on a proof.meta without reviewer_reasoning goes on (exit 0)" test "$rc" -eq 0
check "--continue on such a folder prints the unset form" has "(reasoning unset: a folder from before --reviewer-reasoning)"
sed 's/^reviewer_reasoning .*/reviewer_reasoning extreme/' "$T/meta.keep" >"$W/proof.meta"
clearlogs; runc cont --continue RUN-1 --resume --dry-run
check "--continue on a proof.meta with a bad reviewer_reasoning is refused" refusesc "reviewer reasoning"
cp "$T/meta.keep" "$W/proof.meta"

fi

if shard seen; then
# --- the code of the stop (ygg's --seen): what ygg view status prints for the run, or nothing with an older ygg
nothing_ran() { [ "$rc" -eq 2 ] && has "$1" && [ -z "$(calls)" ] && [ ! -e "$T/timeout.args" ] && cmp -s "$W/run.txt" "$T/run.before"; }
seenc() { clearlogs; cp "$W/run.txt" "$T/run.before"; FAKE_SEEN="${CODE-4f0c9a2e}" runc cont --continue RUN-1 "$@"; }
fresh; FAKE_RUN_RC=3 run proof --name go; W="$(RUND)"
check "a run that stops, with a ygg that prints no code: no command has --seen" hasnt "--seen"
CODE='' seenc --approve ship-gate --note ok
check "and --approve passes none" grep -q -x -F "approve RUN-1 ship-gate --project $W/project --note ok" "$T/ygg.calls"
CODE='' seenc --approve ship-gate --seen 4f0c9a2e
check "--seen when ygg prints no code for the run: refused before anything starts" nothing_ran "no code"
fresh; FAKE_SEEN=4f0c9a2e FAKE_RUN_RC=3 run proof --name go; W="$(RUND)"
check "a run that stops at a stop with a code: this script's two commands have it" bash -c 'grep -F -- "--continue RUN-1 --reject ship-gate --seen 4f0c9a2e --reason \"...\"" "$1" | grep -q -F -- "--folder $2" && tail -n 1 "$1" | grep -q -F -- "--continue RUN-1 --approve ship-gate --seen 4f0c9a2e --folder"' _ "$T/out" "$D"
check "and so have the two raw ones" bash -c 'grep -q -F "run approve RUN-1 ship-gate --seen 4f0c9a2e --project" "$1" && grep -q -F "run reject RUN-1 ship-gate --seen 4f0c9a2e --reason" "$1"' _ "$T/out"
seenc --approve ship-gate --seen 4f0c9a2e --note ok
check "--approve --seen: ygg run approve gets the code" grep -q -x -F "approve RUN-1 ship-gate --seen 4f0c9a2e --project $W/project --note ok" "$T/ygg.calls"
seenc --approve ship-gate --seen 4f0c9a2e --decisions "$T/dec.yaml"
check "--approve --seen with --decisions" grep -q -x -F "approve RUN-1 ship-gate --seen 4f0c9a2e --project $W/project --decisions $T/dec.yaml" "$T/ygg.calls"
seenc --reject ship-gate --seen 4f0c9a2e --reason why
check "--reject --seen: ygg run reject gets the code" grep -q -x -F "reject RUN-1 ship-gate --seen 4f0c9a2e --reason why --project $W/project" "$T/ygg.calls"
seenc --reject ship-gate --seen 4f0c9a2e --decisions "$T/dec.yaml"
check "--reject --seen with --decisions" grep -q -x -F "reject RUN-1 ship-gate --seen 4f0c9a2e --project $W/project --decisions $T/dec.yaml" "$T/ygg.calls"
seenc --approve ship-gate --seen 4f0c9a2e --dry-run
check "--seen --dry-run: the command shows it" bash -c 'grep "would run: timeout" "$1" | grep -q -F -- "approve RUN-1 ship-gate --seen 4f0c9a2e"' _ "$T/out"
seenc --approve ship-gate
check "the stop has a code and --seen is not given: refused before anything starts" nothing_ran "--seen"
check "and the code of the stop is not printed" hasnt 4f0c9a2e
seenc --reject ship-gate --reason why
check "and so for a rejection" nothing_ran "--seen"
seenc --approve ship-gate --seen 0badc0de
check "--seen with the code of another stop: refused before anything starts" nothing_ran "another stop"
check "and the code of the stop is not printed" hasnt 4f0c9a2e
FAKE_STATUS_ERR="a made-up failure" seenc --approve ship-gate --seen 4f0c9a2e
check "ygg view status fails: refused before anything starts, with its reason" nothing_ran "a made-up failure"
seenc --resume
check "--resume needs no code" bash -c '[ "$1" -eq 0 ] && grep -q "^resume RUN-1 --project" "$2" && ! grep -q -e --seen "$2"' _ "$rc" "$T/ygg.calls"
seenc --resume --seen 4f0c9a2e; check "--seen with --resume: refused" refusesc "--seen goes with --approve or --reject"
seenc --retry gallery-T003 --seen 4f0c9a2e; check "--seen with --retry: refused" refusesc "--seen goes with --approve or --reject"
clearlogs; runc cont --seen 4f0c9a2e; check "--seen without --continue: refused" refusesc "go with --continue"
fi

if shard decisions; then
# --- typed-boundaries T29: decisions files, the retrospective role, `ygg run score`
fresh; plant_base; FAKE_RUN_RC=3 run proof --name go --baseline "$OLD"; W="$(RUND)"; clearlogs
runc cont --continue RUN-1 --approve ship-gate --decisions "$T/dec.yaml"
check "--approve --decisions: exit 0" test "$rc" -eq 0
check "--approve --decisions: ygg run approve gets the file, after the project" grep -q -x -F "approve RUN-1 ship-gate --project $W/project --decisions $T/dec.yaml" "$T/ygg.calls"
check "--approve --decisions: the plan says so" has "approve ship-gate"
clearlogs; (cd "$T" && runc cont --continue RUN-1 --approve ship-gate --decisions dec.yaml)
check "--decisions with a relative path: ygg gets the absolute one" grep -q -x -F "approve RUN-1 ship-gate --project $W/project --decisions $T/dec.yaml" "$T/ygg.calls"
clearlogs; runc cont --continue RUN-1 --reject ship-gate --decisions "$T/dec.yaml"
check "--reject --decisions with no --reason: valid, ygg run reject gets the file" grep -q -x -F "reject RUN-1 ship-gate --project $W/project --decisions $T/dec.yaml" "$T/ygg.calls"
clearlogs; runc cont --continue RUN-1 --approve ship-gate --decisions "$T/dec.yaml" --note hi
check "--decisions with --note: refused before ygg is called" bash -c '[ "$1" -eq 2 ] && ! test -s "$2" && grep -q -F -- "replaces --note and --reason" "$3"' _ "$rc" "$T/ygg.calls" "$T/out"
clearlogs; runc cont --continue RUN-1 --reject ship-gate --decisions "$T/dec.yaml" --reason why
check "--decisions with --reason: refused before ygg is called" bash -c '[ "$1" -eq 2 ] && ! test -s "$2" && grep -q -F -- "replaces --note and --reason" "$3"' _ "$rc" "$T/ygg.calls" "$T/out"
clearlogs; runc cont --continue RUN-1 --approve ship-gate --decisions "$T/nope.yaml";  check "--decisions with a missing file: refused" refusesc "nope.yaml"
clearlogs; runc cont --continue RUN-1 --approve ship-gate --decisions "$T";            check "--decisions with a folder: refused" refusesc "--decisions"
clearlogs; runc cont --continue RUN-1 --resume --decisions "$T/dec.yaml";              check "--decisions with --resume: refused" refusesc "--decisions goes with --approve or --reject"
clearlogs; runc cont --decisions "$T/dec.yaml";                                         check "--decisions without --continue: refused" refusesc "go with --continue"
clearlogs; runc cont --continue RUN-1 --approve ship-gate --decisions;                  check "--decisions with no value: usage" bash -c '[ "$1" -eq 2 ]' _ "$rc"
clearlogs; runc cont --continue RUN-1 --approve ship-gate --decisions "$T/dec.yaml" --dry-run
check "--decisions --dry-run: the command shows the file" bash -c 'grep "would run: timeout" "$1" | grep -q -F -- "--decisions $2"' _ "$T/out" "$T/dec.yaml"
clearlogs; mkdir -p "$T/odd dir"; printf 'decisions: []\n' >"$T/odd dir/it's here.yaml"
runc cont --continue RUN-1 --approve ship-gate --decisions "$T/odd dir/it's here.yaml"
check "--decisions with a space and a single quote: ygg run approve gets it as one argument" bash -c '[ "$(grep -c "^approve " "$1")" = 1 ] && grep -q -x -F "approve RUN-1 ship-gate --project $2/project --decisions $3" "$1" && grep -q -x -F "approve: CLAUDE_CODE_OAUTH_TOKEN OPENROUTER_API_KEY " "$4"' _ "$T/ygg.calls" "$W" "$T/odd dir/it's here.yaml" "$T/ygg.env"
check "--decisions with a space and a single quote: the argument is one, by its count" bash -c 'n=$(grep -F "approve RUN-1" "$1" | wc -l); [ "$n" = 1 ]' _ "$T/ygg.calls"
clearlogs; runc cont --continue RUN-1 --reject ship-gate --decisions "$T/odd dir/it's here.yaml"
check "--decisions with a space and a single quote: ygg run reject gets it as one argument" grep -q -x -F "reject RUN-1 ship-gate --project $W/project --decisions $T/odd dir/it's here.yaml" "$T/ygg.calls"
clearlogs; runc cont --continue RUN-1 --approve ship-gate --decisions "$T/odd dir/it's here.yaml" --dry-run
check "--decisions with a space and a single quote: the dry run prints it quoted" has "it\\'s\\ here.yaml"
printf 'x\n' >"$T/ctl"$'\n'"name.yaml"
clearlogs; runc cont --continue RUN-1 --approve ship-gate --decisions "$T/ctl"$'\n'"name.yaml"
check "--decisions with a control character in the path: refused" refusesc "--decisions has a control character"

rm -rf "$D"/proof-*; run proof --name retro --dry-run
FY="$(made)/factory.yaml"
check "the config has the retrospective role, claude-code:opus by default" grep -q '^  retrospective: { agent: claude-code, model: opus }$' "$FY"
check "the plan names the retrospective" has "retrospective claude-code:opus"
check "proof.meta keeps the retrospective" grep -q -x 'retrospective claude-code:opus' "$(made)/proof.meta"
rm -rf "$D"/proof-*; run proof --name retro2 --dry-run --retro-agent opencode --retro-model qwen3.8-27b
P="$(made)"
check "--retro-agent and --retro-model are written to the config" grep -q '^  retrospective: { agent: opencode, model: qwen3.8-27b }$' "$P/factory.yaml"
runq proof --name ok --retro-agent gemini;                 check "a retro agent that is not an adapter is refused" refuses "--retro"
runq proof --name ok --retro-model 'a b';                  check "a retro model with a space is refused" refuses "--retro"
runq proof --name ok --retro-model claude/opus;            check "a retro model named with a place is refused" refuses "--retro"
runq proof --name ok --retro-model 'x
y: z';                                                      check "a retro model with a newline is refused" refuses "--retro"
fresh; plant_base; FAKE_RUN_RC=3 run proof --name go; W="$(RUND)"
clearlogs; runc cont --continue RUN-1 --resume --retro-model sonnet; check "--continue refuses --retro-model as a setup flag" refusesc "keeps the config"
grep -v '^retrospective ' "$W/proof.meta" >"$T/meta.old"; cp "$T/meta.old" "$W/proof.meta"
clearlogs; runc cont --continue RUN-1 --resume --dry-run;  check "--continue on a proof.meta without a retrospective goes on" test "$rc" -eq 0

fi

if shard score; then
fresh; run proof --name go; W="$(RUND)"
check "exit 0: the script never calls ygg run grade: the run graded itself" bash -c '! grep -q "^grade" "$1"' _ "$T/ygg.calls"
check "exit 0: ygg run record runs after the report" test "$(calls)" = "doctor,run,metrics,report,record"
check "exit 0: the ready ygg run score line has the real run id" has 'ygg run score RUN-1 --score N --well "…" --wrong "…"'
check "exit 0: the path of record.json is printed" has "$W/project/.factory/runs/RUN-1/record.json"
check "exit 0: the score line is in the output, with the project" has "--project $W/project"
for c in 1 3 4 124; do
  fresh; FAKE_RUN_RC=$c run proof --name go
  check "exit $c: no score line and no record" bash -c '! grep -q "ygg run score" "$1" && ! grep -q "^record" "$2"' _ "$T/out" "$T/ygg.calls"
done
fresh; FAKE_RUN_RC=5 run proof --name go; W="$(RUND)"
check "exit 5: the ready ygg run score line has the real run id" has 'score RUN-1 --score N --well "…" --wrong "…"'
check "exit 5: the path of record.json is printed" has "$W/project/.factory/runs/RUN-1/record.json"
fresh; plant_base; FAKE_RUN_RC=3 run proof --name go; W="$(RUND)"; clearlogs
runc cont --continue RUN-1 --approve ship-gate
check "--continue ending 0: the score line and the record path are printed" bash -c 'grep -q -F "ygg run score RUN-1 --score N" "$1" && grep -q -F "$2/project/.factory/runs/RUN-1/record.json" "$1"' _ "$T/out" "$W"
clearlogs; FAKE_CONT_RC=5 runc cont --continue RUN-1 --approve ship-gate
check "--continue ending 5: record, the score line and the record path" bash -c 'grep -q "^record RUN-1" "$1" && grep -q -F "score RUN-1 --score N" "$2" && grep -q -F "RUN-1/record.json" "$2"' _ "$T/ygg.calls" "$T/out"
clearlogs; FAKE_CONT_RC=3 runc cont --continue RUN-1 --approve ship-gate
check "--continue ending 3: no score line" bash -c '! grep -q "ygg run score" "$1"' _ "$T/out"

fi

if shard retry; then
# --- given-up-tasks GU-T07: --escalation-stop writes the override; --continue --retry takes up a given-up task
fresh; run proof --name noesc --dry-run --mode unattended
check "no gates line unless the operator asks for it" bash -c '! grep -q "^gates:" "$1"' _ "$(made)/factory.yaml"
check "the plan says nothing of a loop that gave up by default" hasnt "gates: { escalation: stop }"
fresh; run proof --name esc --dry-run --mode unattended --escalation-stop
P="$(made)"
check "--escalation-stop: exit 0" test "$rc" -eq 0
check "--escalation-stop: the config has the line gates: { escalation: stop }" grep -q -x 'gates: { escalation: stop }' "$P/factory.yaml"
check "--escalation-stop: the config has the line once" test "$(grep -c '^gates:' "$P/factory.yaml")" = 1
check "--escalation-stop: the plan says that the run stops at a loop that gave up" has "proof-run: the config says gates: { escalation: stop }: the run stops at a loop that gave up"
check "--escalation-stop: ygg doctor ran on that config" grep -q -- "^doctor --project .*/project --config $P/factory.yaml\$" "$T/ygg.calls"
check "--escalation-stop: the config has no place left to fill" bash -c '! grep -q "@[A-Z_]*@" "$1"' _ "$P/factory.yaml"
fresh; plant_base; FAKE_RUN_RC=5 run proof --name go --baseline "$OLD"; W="$(RUND)"
check "exit 5: the output ends with the script's own --continue --retry command" bash -c 'tail -n 1 "$1" | grep -q -F -- "ygg-proof-run.sh --continue RUN-1 --retry TASK --reason \"...\" --folder $2 --env $3"' _ "$T/out" "$D" "$ENVF"
check "exit 5: the score line is still printed" has 'score RUN-1 --score N --well "…" --wrong "…"'
fresh; plant_base; run proof --name go --baseline "$OLD"; W="$(RUND)"
check "exit 0: no --retry command" hasnt "--retry"
fresh; plant_base; FAKE_RUN_RC=5 run proof --name go --baseline "$OLD"; W="$(RUND)"; clearlogs
FAKE_PLANT=fake-claude-VALUE-1 runc cont --continue RUN-1 --retry gallery-T003 --reason 'the list endpoint is in the contract now'
check "--retry after 5: exit 0, the continuation's code" test "$rc" -eq 0
check "--retry: doctor, retry, metrics, the compare, report, record" test "$(calls)" = "doctor,retry,metrics,metrics,report,record"
check "--retry: ygg run retry runs once, with the run, the task, the reason and the project" bash -c '[ "$(grep -c "^retry " "$1")" = 1 ] && grep -q -x -F "retry RUN-1 gallery-T003 --reason the list endpoint is in the contract now --project $2/project" "$1"' _ "$T/ygg.calls" "$W"
check "--retry: ygg run resume does not run" bash -c '! grep -q "^resume" "$1"' _ "$T/ygg.calls"
check "--retry: it runs under the same timeout" bash -c 'head -n 1 "$1" | grep -q -F -- "--signal=INT --kill-after=2m 8h $2 run retry RUN-1 gallery-T003"' _ "$T/timeout.args" "$FB/ygg"
check "--retry: only retry and the doctor before it have the credentials" bash -c 'grep -q -x "retry: CLAUDE_CODE_OAUTH_TOKEN OPENROUTER_API_KEY " "$1" && [ "$(grep -c -v -E "^(retry|doctor): " "$1")" = "$(grep -c -E "^[a-z]+: $" "$1")" ]' _ "$T/ygg.env"
check "--retry: the output is added to the folder's run.txt" bash -c 'grep -q "the run runs" "$1" && grep -q "retry runs" "$1"' _ "$W/run.txt"
check "--retry: a planted value is filtered from run.txt and the output" bash -c '! grep -q -F fake-claude-VALUE-1 "$1" && ! grep -q -F fake-claude-VALUE-1 "$2" && grep -q REDACTED "$1"' _ "$W/run.txt" "$T/out"
check "--retry: the report says what was continued" grep -q "(continued: retry gallery-T003)" "$W/report.txt"
check "--retry: no new proof folder" test "$(find "$D" -maxdepth 1 -name 'proof-go-*' | wc -l)" = 1
clearlogs; runc cont --continue RUN-1 --retry gallery-T003
check "--retry with no --reason: ygg run retry gets the run, the task and the project, and no reason" grep -q -x -F "retry RUN-1 gallery-T003 --project $W/project" "$T/ygg.calls"
check "--retry with no --reason: the plan says that the task's implementer gets none" has "proof-run: the continuation: retry gallery-T003, with no reason"
clearlogs; FAKE_CONT_RC=5 runc cont --continue RUN-1 --retry gallery-T003 --reason 'again'
check "--retry ending 5: the exit code is 5, with the record" bash -c '[ "$1" -eq 5 ] && [ "$2" = "doctor,retry,metrics,metrics,report,record" ]' _ "$rc" "$(calls)"
check "--retry ending 5: the output ends with the --retry command again" bash -c 'tail -n 1 "$1" | grep -q -F -- "--continue RUN-1 --retry TASK --reason \"...\""' _ "$T/out"
clearlogs; FAKE_CONT_RC=3 runc cont --continue RUN-1 --retry gallery-T003 --reason 'again'
check "--retry ending 3: the exit code is 3, with no record" bash -c '[ "$1" -eq 3 ] && [ "$2" = "doctor,retry,metrics,metrics,report" ]' _ "$rc" "$(calls)"
check "--retry ending 3: the output ends with the --continue --approve command" bash -c 'tail -n 1 "$1" | grep -q -F -- "--continue RUN-1 --approve ship-gate"' _ "$T/out"
clearlogs; runc cont --continue RUN-1 --retry gallery-T003 --reason 'do it' --dry-run
check "--retry --dry-run: exit 0, retry never called" bash -c '[ "$1" -eq 0 ] && ! grep -q "^retry" "$2"' _ "$rc" "$T/ygg.calls"
check "--retry --dry-run: it shows the command under the timeout" bash -c 'grep "would run: timeout --signal=INT --kill-after=2m 8h" "$1" | grep -q -F "retry RUN-1 gallery-T003 --reason do\ it --project"' _ "$T/out"
check "--retry --dry-run: the plan names the continuation" has "proof-run: the continuation: retry gallery-T003"
clearlogs; runc cont --retry gallery-T003;                                                   check "--retry without --continue: refused" refusesc "--retry"
check "--retry without --continue: it names --continue" has "go with --continue"
clearlogs; runc cont --continue RUN-1 --retry gallery-T003 --resume;                         check "--retry with --resume: refused" refusesc "only one"
clearlogs; runc cont --continue RUN-1 --retry gallery-T003 --approve ship-gate;              check "--retry with --approve: refused" refusesc "only one"
clearlogs; runc cont --continue RUN-1 --retry gallery-T003 --reject ship-gate --reason why;  check "--retry with --reject: refused" refusesc "only one"
clearlogs; runc cont --continue RUN-1 --resume --reason why;                                 check "--reason without --retry or --reject: the refusal names both" refusesc "--reason goes with --reject or --retry"
clearlogs; runc cont --continue RUN-1 --retry gallery-T003 --note hi;                        check "--note with --retry: refused" refusesc "--note goes with --approve"
clearlogs; runc cont --continue RUN-1 --retry gallery-T003 --decisions "$T/dec.yaml";        check "--decisions with --retry: refused" refusesc "--decisions goes with --approve or --reject"
clearlogs; runc cont --continue RUN-1 --retry 'a b';                                         check "--retry with a bad task id: refused" refusesc "not a task id"
clearlogs; runc cont --continue RUN-1 --retry gallery-T003 --reason '   ';                   check "--retry with a blank reason: refused" refusesc "--reason is blank"
check "--retry with a blank reason: it says to leave the flag out" has "leave --reason out"
clearlogs; runc cont --continue RUN-1 --retry gallery-T003 --reason $'a\nb';                 check "--retry with a control character in the reason: refused" refusesc "control character"
clearlogs; runc cont --continue RUN-1 --retry;                                               check "--retry with no value: usage" bash -c '[ "$1" -eq 2 ] && grep -q -F -- "--retry TASK [--reason TEXT]" "$2"' _ "$rc" "$T/out"
clearlogs; runc cont --continue RUN-1;                                                       check "--continue with no action: the refusal names --retry" refusesc "--resume or --retry TASK"
clearlogs; runc cont --continue RUN-1 --resume --escalation-stop;                            check "--continue refuses --escalation-stop as a setup flag" refusesc "keeps the config"

fi

if shard nofile; then
# --- credential-source-T009 (R9): the credentials file is optional. YGG_HOME is an empty folder of the test, so the
# default file is not there; no credential is in the environment unless a case sets a made-up one.
export YGG_HOME="$T/yhome"; mkdir -p "$YGG_HOME"
NBASE=(--folder "$D" --tasks "$TK" --suites "$SU" --yggdrasil "$YG" --design "$DI" --any-ygg)
fresh; FAKE_RUN_RC=0 run "$SCRIPT" "${NBASE[@]}" --name go
check "runs with no credentials file" test "$rc" -eq 0
check "no file: ygg run is called, with no credential in its environment" grep -q -x 'run: ' "$T/ygg.env"
check "no file: the run's output is shown and kept, not withheld" bash -c 'grep -q "the run runs" "$1" && grep -q "the run runs" "$2" && ! grep -q withheld "$1"' _ "$T/out" "$(RUND)/run.txt"
check "no file: the report is made" grep -q 'metrics output' "$(RUND)/report.txt"
check "no file: it says where it looked" has "no credentials file at $T/yhome/factory.env"
fresh; FAKE_RUN_RC=3 run "$SCRIPT" "${NBASE[@]}" --name go
clearlogs; runc "$SCRIPT" --folder "$D" --any-ygg --continue RUN-1 --approve ship-gate
check "no file: --continue runs too" bash -c '[ "$1" -eq 0 ] && grep -q "^approve " "$2"' _ "$rc" "$T/ygg.calls"
fresh; CLAUDE_CODE_OAUTH_TOKEN=fake-env-VALUE-3 FAKE_PLANT=fake-env-VALUE-3 FAKE_RUN_RC=0 run "$SCRIPT" "${NBASE[@]}" --name go
check "no file: a credential of the caller's environment reaches ygg and is still filtered" bash -c '[ "$1" -eq 0 ] && grep -q -x "run: CLAUDE_CODE_OAUTH_TOKEN " "$2" && ! grep -r -q fake-env-VALUE-3 "$3" "$4" && grep -q REDACTED "$3"' _ "$rc" "$T/ygg.env" "$T/out" "$(RUND)"
fresh; FAKE_PLANT=fake-router-VALUE-2 FAKE_RUN_RC=0 run proof --name go --env "$T/env-router"
check "a file without a name (a doctor that finds no fault): the run starts, and the value it did load is filtered" bash -c '[ "$1" -eq 0 ] && grep -q -x "run: OPENROUTER_API_KEY " "$2" && ! grep -r -q fake-router-VALUE-2 "$3" "$4" && grep -q REDACTED "$3"' _ "$rc" "$T/ygg.env" "$T/out" "$(RUND)"
# What doctor says of the credentials decides whether the run starts.
unspent() { ! grep -q -E '^(run|sandbox|approve|resume) ' "$T/ygg.calls"; }
fresh; FAKE_DOCTOR=1 FAKE_RUN_RC=0 run proof --name go
check "a file with the credentials: doctor does not say that one is not set, and the run starts" bash -c '[ "$1" -eq 0 ] && ! grep -q "_[A-Z]* is not set" "$2" && grep -q "^run " "$3"' _ "$rc" "$T/out" "$T/ygg.calls"
fresh; FAKE_DOCTOR=1 run proof --name go --dry-run
check "a dry run with that file: not loaded, not refused, and it says why doctor names them" bash -c '[ "$1" -eq 0 ] && grep -q "a dry run does not load the credentials file, so" "$2" && grep -q -x "doctor: " "$3"' _ "$rc" "$T/out" "$T/ygg.env"
fresh; FAKE_DOCTOR=1 run "$SCRIPT" "${NBASE[@]}" --name go --dry-run
check "a dry run with a credential in no source: refused" bash -c '[ "$1" -eq 2 ] && grep -q "not set: endpoints.claude.credential" "$2"' _ "$rc" "$T/out"
fresh; FAKE_DOCTOR=1 FAKE_RUN_RC=0 run "$SCRIPT" "${NBASE[@]}" --name go --build
check "a credential in no source: refused (exit 2) before the run, and each is named" bash -c '[ "$1" -eq 2 ] && grep -q "not set: endpoints.claude.credential (CLAUDE_CODE_OAUTH_TOKEN), endpoints.openrouter.credential (OPENROUTER_API_KEY); nothing was spent" "$2"' _ "$rc" "$T/out"
check "and only the images were built" test "$(calls)" = "sandbox,doctor"
fresh; FAKE_DOCTOR=1 FAKE_RUN_RC=0 run proof --name go --env "$T/env-claude"
check "a file without one of them: refused, only that one is named, and no value is shown" bash -c '[ "$1" -eq 2 ] && grep -q "not set: endpoints.openrouter.credential (OPENROUTER_API_KEY);" "$2" && ! grep -q VALUE "$2"' _ "$rc" "$T/out"
check "and nothing was started (a file)" unspent
fresh; FAKE_DOCTOR=1 OPENROUTER_API_KEY=fake-shell-VALUE-12 FAKE_RUN_RC=3 run proof --name go --env "$T/env-claude"
check "the other one in the shell: the run starts, and no value is shown" bash -c '[ "$1" -eq 3 ] && grep -q "^run " "$2" && ! grep -q VALUE "$3"' _ "$rc" "$T/ygg.calls" "$T/out"
clearlogs; FAKE_DOCTOR=1 runc "$SCRIPT" --folder "$D" --any-ygg --env "$T/env-claude" --continue RUN-1 --resume
check "--continue with a credential in no source: refused, and the run is not taken up" bash -c '[ "$1" -eq 2 ] && grep -q "not set: endpoints.openrouter.credential (OPENROUTER_API_KEY);" "$2"' _ "$rc" "$T/out"
check "and nothing was started (--continue)" unspent
printf 'CLAUDE_CODE_OAUTH_TOKEN=fake-claude-VALUE-1\nexit 0\n' >"$T/env-exit"
fresh; FAKE_RUN_RC=0 run proof --name go --env "$T/env-exit"
check "a file that leaves the shell never passes for a doctor that found nothing" bash -c '[ "$1" -eq 2 ] && grep -q "could not be loaded; nothing was spent" "$2" && ! grep -q VALUE "$2" && [ ! -e "$3" ]' _ "$rc" "$T/out" "$T/ygg.calls"
fresh; FAKE_PLANT=fake-claude-VALUE-1 FAKE_RUN_RC=0 run bash -x "$SCRIPT" "${BASE[@]}" --name go
check "bash -x: no value of the file is in the trace or the output" bash -c '[ "$1" -eq 0 ] && ! grep -q VALUE "$2"' _ "$rc" "$T/out"
printf 'declare -x CLAUDE_CODE_OAUTH_TOKEN=fake-declared-VALUE-4\n' >"$T/env-declare"
fresh; FAKE_PLANT=fake-declared-VALUE-4 FAKE_RUN_RC=0 run proof --name go --env "$T/env-declare"
check "a declare line of the file reaches ygg run, and its value is filtered" bash -c '[ "$1" -eq 0 ] && grep -q -x "run: CLAUDE_CODE_OAUTH_TOKEN " "$2" && ! grep -r -q fake-declared-VALUE-4 "$3" "$4" && grep -q REDACTED "$3"' _ "$rc" "$T/ygg.env" "$T/out" "$(RUND)"
# The filter stays fail-closed when there is a file (invariant 5): when, after the load, no variable with the name of a
# secret holds a value (a misspelt name, or nothing secret at all), the output is withheld. Only with no file is there
# nothing to require.
printf 'CLAUDE_CODE_OAUTH_TOKEN=fake-known-VALUE-5\n' >"$T/env-known"
fresh; FAKE_PLANT=fake-known-VALUE-5 FAKE_RUN_RC=0 run proof --name go --env "$T/env-known"
check "filter, a file with a known name: the output is shown with the value redacted" bash -c '[ "$1" -eq 0 ] && grep -q "run saw \[REDACTED\]" "$2" && ! grep -r -q fake-known-VALUE-5 "$2" "$3"' _ "$rc" "$T/out" "$(RUND)"
printf 'CLAUDE_CODE_OAUTH_TOKN=fake-typo-VALUE-6\n' >"$T/env-typo"
printf '# nothing secret-named\nMADE_UP_PLAIN=fake-plain-VALUE-7\n' >"$T/env-unknown"
# A value that is no secret by its name is not enough to show the output.
for c in typo:fake-typo-VALUE-6 unknown:fake-plain-VALUE-7; do
  fresh; FAKE_PLANT="${c#*:}" FAKE_RUN_RC=0 run proof --name go --env "$T/env-${c%%:*}"
  check "filter, a value under a name the pattern does not know, alone (${c%%:*}): the output is withheld" bash -c 'grep -q "nothing to redact" "$1" && grep -q "output is withheld" "$1" && ! grep -q "run saw" "$1" && ! grep -r -q -F -- "$3" "$1" "$2"' _ "$T/out" "$(RUND)" "${c#*:}"
done
# A command in the file that gives the credential to the run and nothing to the filter, beside a value that is no secret:
# the filter does not know the credential, so nothing is shown.
printf 'case " ${FUNCNAME[*]} " in *" redact "*) ;; *) CLAUDE_CODE_OAUTH_TOKEN=fake-once-VALUE-14 ;; esac\nHTTPS_PROXY=http://proxy.example:3128\n' >"$T/env-once"
fresh; FAKE_PLANT=fake-once-VALUE-14 FAKE_RUN_RC=0 run proof --name go --env "$T/env-once"
check "filter, a credential the filter did not get, beside a value that is no secret: withheld" bash -c 'grep -q "output is withheld" "$1" && ! grep -r -q fake-once-VALUE-14 "$1" "$2"' _ "$T/out" "$(RUND)"
# Beside a secret, every value the file itself sets is redacted, whatever its name.
printf 'CLAUDE_CODE_OAUTH_TOKN=fake-typo-VALUE-6\nOPENROUTER_API_KEY=fake-router-VALUE-2\n' >"$T/env-typo-beside"
fresh; FAKE_PLANT='fake-typo-VALUE-6 fake-router-VALUE-2' FAKE_RUN_RC=0 run proof --name go --env "$T/env-typo-beside"
check "filter, a misspelt name beside a good secret: both values are redacted" bash -c '[ "$1" -eq 0 ] && grep -q "run saw \[REDACTED\] \[REDACTED\]" "$2" && ! grep -r -q -e fake-typo-VALUE-6 -e fake-router-VALUE-2 "$2" "$3"' _ "$rc" "$T/out" "$(RUND)"
# With a file, the output is withheld only when no secret-named variable holds a value after the load.
printf 'CLAUDE_CODE_OAUTH_TOKEN=fake-known-VALUE-5\n' >"$T/env-same"
fresh; CLAUDE_CODE_OAUTH_TOKEN=fake-known-VALUE-5 FAKE_PLANT=fake-known-VALUE-5 FAKE_RUN_RC=0 run proof --name go --env "$T/env-same"
check "filter, the file repeats the shell's token and nothing else: shown, the value redacted" bash -c '[ "$1" -eq 0 ] && grep -q "run saw \[REDACTED\]" "$2" && ! grep -r -q fake-known-VALUE-5 "$2" "$3"' _ "$rc" "$T/out" "$(RUND)"
: >"$T/env-nothing"
printf '# a comment\n/bin/true fake-argument-VALUE-11\n' >"$T/env-comment"
printf 'CLAUDE_CODE_OAUTH_TOKEN=short\n' >"$T/env-short"
printf 'CLAUDE_CODE_OAUTH_TOKEN=$(false)\n:\n' >"$T/env-nocmd"
for c in nothing comment short nocmd; do
  fresh; OTHER_API_KEY=fake-ambient-VALUE-8 FAKE_PLANT=fake-ambient-VALUE-8 FAKE_RUN_RC=0 run proof --name go --env "$T/env-$c"
  check "filter, a file that sets nothing and a secret in the shell ($c): shown, that value redacted" bash -c '[ "$1" -eq 0 ] && grep -q "run saw \[REDACTED\]" "$2" && ! grep -r -q fake-ambient-VALUE-8 "$2" "$3"' _ "$rc" "$T/out" "$(RUND)"
  fresh; FAKE_RUN_RC=0 run proof --name go --env "$T/env-$c"
  check "filter, a file that sets nothing and no secret in the shell ($c): the output is withheld" bash -c 'grep -q "nothing to redact" "$1" && grep -q "output is withheld" "$1" && ! grep -q "the run runs" "$1"' _ "$T/out"
done
fresh; OTHER_API_KEY=fake-ambient-VALUE-8 FAKE_PLANT='fake-typo-VALUE-6 fake-ambient-VALUE-8' FAKE_RUN_RC=0 run proof --name go --env "$T/env-typo"
check "filter, a misspelt name and another secret in the shell: both are redacted" bash -c '[ "$1" -eq 0 ] && grep -q "run saw \[REDACTED\] \[REDACTED\]" "$2" && ! grep -r -q -e fake-typo-VALUE-6 -e fake-ambient-VALUE-8 "$2" "$3"' _ "$rc" "$T/out" "$(RUND)"
fresh; CLAUDE_CODE_OAUTH_TOKEN=fake-shell-VALUE-12 FAKE_PLANT=fake-known-VALUE-5 FAKE_RUN_RC=0 run proof --name go --env "$T/env-known"
check "filter, the file overrides a value of the shell: shown and redacted" bash -c '[ "$1" -eq 0 ] && grep -q "run saw \[REDACTED\]" "$2" && ! grep -r -q fake-known-VALUE-5 "$2" "$3"' _ "$rc" "$T/out" "$(RUND)"
printf 'set -x\nCLAUDE_CODE_OAUTH_TOKEN=fake-known-VALUE-5\n' >"$T/env-xtrace"
fresh; FAKE_RUN_RC=0 run proof --name go --env "$T/env-xtrace"
check "filter, a file that turns tracing on: no value reaches the output" bash -c '! grep -r -q fake-known-VALUE-5 "$1" "$2"' _ "$T/out" "$(RUND)"
fresh; OTHER_API_KEY=fake-ambient-VALUE-8 FAKE_PLANT=fake-ambient-VALUE-8 FAKE_RUN_RC=0 run proof --name go --env "$T/env-known"
check "filter, a good file: a secret of the shell is still redacted" bash -c '[ "$1" -eq 0 ] && grep -q "run saw \[REDACTED\]" "$2" && ! grep -r -q fake-ambient-VALUE-8 "$2" "$3"' _ "$rc" "$T/out" "$(RUND)"
# How often a command in the file runs: once for doctor, the stream filter, the run and the report filter each.
printf '#!/bin/sh\necho run >>"%s/tool.runs"\necho fake-counted-VALUE-13\n' "$T" >"$T/count-tool"; chmod +x "$T/count-tool"
printf 'CLAUDE_CODE_OAUTH_TOKEN=$(%s)\n' "$T/count-tool" >"$T/env-count"
fresh; rm -f "$T/tool.runs"; FAKE_RUN_RC=0 run proof --name go --env "$T/env-count"
check "a command in the file runs 4 times in a proof run" bash -c '[ "$1" -eq 0 ] && [ "$(wc -l <"$2")" -eq 4 ]' _ "$rc" "$T/tool.runs"
fresh; rm -f "$T/tool.runs"; FAKE_RUN_RC=0 run proof --name go --env "$T/env-count" --build
check "and 5 times with --build" bash -c '[ "$1" -eq 0 ] && [ "$(wc -l <"$2")" -eq 5 ]' _ "$rc" "$T/tool.runs"
fresh; rm -f "$T/tool.runs"; run proof --name go --env "$T/env-count" --dry-run
check "and not at all in a dry run" bash -c '[ "$1" -eq 0 ] && [ ! -e "$2" ]' _ "$rc" "$T/tool.runs"
fresh; FAKE_RUN_RC=0 run "$SCRIPT" "${NBASE[@]}" --name go
check "filter, no file: the output is shown" bash -c 'grep -q "the run runs" "$1" && grep -q "metrics output" "$1" && ! grep -q withheld "$1"' _ "$T/out"
check "neither the example nor the filled config names a command for a credential, commented or not" bash -c '! grep -q "command:" "$1" && ! grep -q -E "^#? *credentials:|command:" "$2"' _ "$S/testdata/proof/factory.proof.example.yaml" "$(RUND)/factory.yaml"
fresh; OTHER_API_KEY=fake-ambient-VALUE-8 FAKE_PLANT=fake-ambient-VALUE-8 FAKE_RUN_RC=0 run proof --name go --env "$T/env-known"
check "filter, a good file: a secret of the shell is still redacted" bash -c '[ "$1" -eq 0 ] && grep -q "run saw \[REDACTED\]" "$2" && ! grep -r -q fake-ambient-VALUE-8 "$2" "$3"' _ "$rc" "$T/out" "$(RUND)"
fresh; OTHER_API_KEY=fake-ambient-VALUE-8 FAKE_PLANT=fake-ambient-VALUE-8 FAKE_RUN_RC=0 run "$SCRIPT" "${NBASE[@]}" --name go
check "filter, no file: shown, and a secret of the shell is redacted" bash -c '[ "$1" -eq 0 ] && grep -q "run saw \[REDACTED\]" "$2" && ! grep -r -q fake-ambient-VALUE-8 "$2" "$3"' _ "$rc" "$T/out" "$(RUND)"
# A command in the file that needs a secret-named variable of the shell: it answers in the filter as it does in the run.
printf '#!/bin/sh\n[ -n "${OP_SERVICE_ACCOUNT_TOKEN:-}" ] || exit 1\necho fake-from-tool-VALUE-9\n' >"$T/tool"; chmod +x "$T/tool"
printf 'CLAUDE_CODE_OAUTH_TOKEN=$(%s)\nOPENROUTER_API_KEY=fake-router-VALUE-2\n' "$T/tool" >"$T/env-tool"
printf 'CLAUDE_CODE_OAUTH_TOKEN=$(%s)\n' "$T/tool" >"$T/env-tool-only"
for c in env-tool env-tool-only; do
  fresh; OP_SERVICE_ACCOUNT_TOKEN=fake-service-VALUE-10 FAKE_PLANT=fake-from-tool-VALUE-9 FAKE_RUN_RC=0 run proof --name go --env "$T/$c"
  check "filter, a command in the file that reads a secret of the shell ($c): its value is redacted" bash -c '[ "$1" -eq 0 ] && grep -q "run saw \[REDACTED\]" "$2" && ! grep -r -q fake-from-tool-VALUE-9 "$2" "$3" && ! grep -q withheld "$2"' _ "$rc" "$T/out" "$(RUND)"
done
# A file that does not load in the filter only (it looks at who is loading it): withheld, and the run writes to the end.
for c in 'return 1' 'exit 7'; do
  printf 'CLAUDE_CODE_OAUTH_TOKEN=fake-known-VALUE-5\ncase " ${FUNCNAME[*]} " in *" redact "*) %s ;; esac\n' "$c" >"$T/env-nofilter"
  fresh; rm -f "$T/writer.done"; FAKE_CHATTY=1 FAKE_PLANT=fake-known-VALUE-5 FAKE_RUN_RC=0 run proof --name go --env "$T/env-nofilter"
  check "filter, its load fails ($c): the output is withheld" bash -c 'grep -q "output is withheld" "$1" && ! grep -q chatter "$1" && ! grep -r -q fake-known-VALUE-5 "$1" "$2"' _ "$T/out" "$(RUND)"
  check "filter, its load fails ($c): the run writes to its end and keeps its exit code" bash -c '[ "$1" -eq 0 ] && [ -e "$2" ]' _ "$rc" "$T/writer.done"
done
mkdir -p "$T/env-dir"; ln -sfn "$T/nowhere" "$T/env-dangling"
for c in env-dir env-dangling; do
  fresh; runq proof --name ok --env "$T/$c"
  check "a credentials path that is no regular file ($c) is refused before the run" bash -c '[ "$1" -eq 2 ] && grep -q "not a regular file" "$2" && [ ! -e "$3" ]' _ "$rc" "$T/out" "$T/ygg.calls"
done
ln -sfn "$T/env-known" "$T/env-link"; fresh; runq proof --name ok --dry-run --env "$T/env-link"
check "a link to a regular file is taken" test "$rc" -eq 0
fi

if shard terminal; then
# --- change a-run-that-waits (T012): nobody answers in this script's terminal, so no run it starts or goes on with gets
# the terminal, which would leave a ygg that waits.
fresh; : >"$STDIN_LOG"
FAKE_RUN_RC=3 run with_tty "$SCRIPT" "${BASE[@]}" --name go
check "a run from a terminal: it ends stopped, as the fake says" test "$rc" -eq 3
runc with_tty "$SCRIPT" "${CBASE[@]}" --continue RUN-1 --approve ship-gate
runc with_tty "$SCRIPT" "${CBASE[@]}" --continue RUN-1 --reject ship-gate --reason "a made-up reason"
runc with_tty "$SCRIPT" "${CBASE[@]}" --continue RUN-1 --resume
runc with_tty "$SCRIPT" "${CBASE[@]}" --continue RUN-1 --retry T001 --reason "a made-up reason"
check "from a terminal, no run is started or answered with it" stdin_none --project approve reject resume retry
check "and none is given --no-wait" bash -c '! grep -q -F -- --no-wait "$1"' _ "$T/ygg.calls"
fi
if [ -n "${SHARD:-}" ] && [ "$SHARD_MATCHED" -eq 0 ]; then echo "FAIL SHARD=$SHARD matches no section of this test"; fail=1; fi
hermetic_done
[ "$fail" -eq 0 ] && echo "all ok"
exit "$fail"
