#!/usr/bin/env bash
# Tests for the plan-* scripts, which author and execute implementation plans.   scripts/tests/plan-tools.test.sh
# Needs git, python3 and go on PATH. A tiny Go module (no dependencies, so no network) stands in for a
# plan's component repo, and a stub stands in for the reuse linter.
# SHARD=<name>[,<name>…] runs only that section; unset runs all. A selection matching nothing fails at the end.
# Sections: generate files replay blocks task land states red defences.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/.."
T="$(mktemp -d)"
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
# run CMD...: run it, keep its output in $T/out and its exit code in $rc.
run() { "$@" >"$T/out" 2>&1; rc=$?; }
# shellcheck disable=SC2329  # has runs through check
has() { grep -q -- "$1" "$T/out"; }
g() { git -C "$1" -c user.name=Test -c user.email=test@example.invalid "${@:2}"; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset GOWORK

# --- A reference workspace: a repo `app` with a base commit and two task commits, as plan authors keep it.
REF="$T/ref"
mkdir -p "$REF/app" "$REF/notes"
git init -q "$REF/app"
printf 'module example.test/app\n\ngo 1.21\n' > "$REF/app/go.mod"
g "$REF/app" add -A && g "$REF/app" commit -qm base
B0=$(git -C "$REF/app" rev-parse HEAD)
put() { # put FILE VERSION: write the greeting package's file in its v1 or v2 state
  local want='hello'; [ "$2" = v2 ] && want='hello, world'
  case "$1" in
    greet.go) printf 'package app\n\nfunc Greeting() string { return "%s" }\n' "$want" > "$REF/app/greet.go" ;;
    greet_test.go) printf 'package app\n\nimport "testing"\n\nfunc TestGreeting(t *testing.T) {\n\tif got := Greeting(); got != "%s" {\n\t\tt.Errorf("Greeting() = %%q", got)\n\t}\n}\n' "$want" > "$REF/app/greet_test.go" ;;
  esac
}
put greet.go v1; put greet_test.go v1
g "$REF/app" add -A && g "$REF/app" commit -qm "fx-T001 add the greeting"
C1=$(git -C "$REF/app" rev-parse HEAD)
put greet.go v2; put greet_test.go v2
g "$REF/app" add -A && g "$REF/app" commit -qm "fx-T002 greet the world"
C2=$(git -C "$REF/app" rev-parse HEAD)
git -C "$REF/app" branch -q good
g "$REF/app" switch -q -c bad
printf 'package app\n\nimport "testing"\n\nfunc TestGreeting(t *testing.T) { t.Fatal("broken on purpose") }\n' > "$REF/app/greet_test.go"
g "$REF/app" commit -qam "fx-T003 break the test"
g "$REF/app" switch -q good
printf 'app %s fx-T001\napp %s fx-T002\n' "$C1" "$C2" > "$REF/tasks.map"

# The plan's template: text around directives that pull code from the task commits.
cat > "$T/part1.md" <<'EOF'
# Plan

### Task fx-T001: add the greeting

**Files (in `app`):**
- Create: `greet.go`, `greet_test.go`

Write `greet_test.go`:

@@file fx-T001 greet_test.go go@@

and `greet.go`:

@@file fx-T001 greet.go go@@

### Task fx-T002: greet the world

**Files (in `app`):**
- Modify: `greet.go`, `greet_test.go`

Apply to `greet.go`:

@@diff fx-T002 greet.go@@

and to `greet_test.go`:

@@diff fx-T002 greet_test.go@@

Then run:

```bash
go test ./...
```
EOF

# Shared scaffold, made before any section so a section can run alone: the plan generated from part1.md (the
# replay and executor sections read it; the generate section regenerates it for its own checks), a plan whose
# code holds a heading-looking line, and the SDD workspace the executor sections run in.
run python3 -I "$S/plan-generate.py" "$REF" "$T/plan.md" "$T/part1.md"
# A heading-looking line inside a code block is the code's, not a new task (a test of a plan reader has them).
# shellcheck disable=SC2016  # the printf format holds literal backticks and $, not expansions
printf '### Task fx-T031: a task whose code holds a heading\n\n**Files (in `app`):**\n- Create: `inner.txt`\n\nWrite `inner.txt`:\n\n````text\nfirst\n### Task fx-T032: not a task\nlast\n````\n\n### Task fx-T033: the next task\n\n**Files (in `app`):**\n- Create: `next.txt`\n\nWrite `next.txt`:\n\n```text\nnext\n```\n' > "$T/fenced-heading.md"
# --- An SDD workspace for the executor scripts: <root>/.superpowers/sdd/<slug>/plan-path names the plan.
U="$T/umbrella"
WS="$U/.superpowers/sdd/tasks-p"
mkdir -p "$WS" "$U/docs/plans/p"
cp "$T/plan.md" "$U/docs/plans/p/tasks.md"
printf 'docs/plans/p/tasks.md\n' > "$WS/plan-path"
fresh_app() { rm -rf -- "$U/app"; git clone -q "$REF/app" "$U/app" && git -C "$U/app" checkout -q "$B0"; }
fresh_app

if shard generate; then
# --- plan-generate.py
run python3 -I "$S/plan-generate.py" "$REF" "$T/plan.md" "$T/part1.md"
check "generate expands file and diff directives from the task commits" \
  bash -c "[ $rc = 0 ] && grep -q 'func Greeting() string { return \"hello\" }' '$T/plan.md' && grep -q '^+func Greeting() string { return \"hello, world\" }' '$T/plan.md' && ! grep -qE '^@@(file|diff) ' '$T/plan.md'"
check "generate fences a diff as diff and a file with its language" \
  bash -c "grep -q '^\`\`\`diff' '$T/plan.md' && grep -q '^\`\`\`go' '$T/plan.md'"
head -n 11 "$T/part1.md" > "$T/short.md"
run python3 -I "$S/plan-generate.py" "$REF" "$T/short-plan.md" "$T/short.md"
check "generate refuses a plan that leaves out a file a task commit changes, and writes nothing" \
  bash -c "[ $rc != 0 ] && grep -q 'files missing from the plan' '$T/out' && [ ! -e '$T/short-plan.md' ]"
printf '### Task zz-T009: nothing\n\n@@file zz-T009 greet.go go@@\n' > "$T/unknown.md"
run python3 -I "$S/plan-generate.py" "$REF" "$T/unknown-plan.md" "$T/unknown.md"
check "generate names an unknown task id instead of crashing" \
  bash -c "[ $rc != 0 ] && grep -q 'unknown task zz-T009' '$T/out' && ! grep -q Traceback '$T/out'"

fi
if shard files; then
# --- plan-generate.py: the files, size and steps directives
mkdir -p "$REF/big" && git init -q "$REF/big"
printf 'module example.test/big\n\ngo 1.21\n' > "$REF/big/go.mod"
g "$REF/big" add -A && g "$REF/big" commit -qm base
seq 1 450 | sed 's/^/\/\/ line /' > "$REF/big/lines.go"
g "$REF/big" add -A && g "$REF/big" commit -qm "fx-T009 a big file"
BIG=$(git -C "$REF/big" rev-parse HEAD)
printf '== fx-T002 (app) pkgs: ./\n# example.test/app\n./greet_test.go:9:5: expected failure line\n' > "$REF/red.txt"
cat > "$T/part2.md" <<'PART'
### Task fx-T001: add the greeting

@@files fx-T001@@

Size: @@size fx-T001@@

@@steps fx-T001@@

### Task fx-T002: greet the world

@@files fx-T002@@

@@steps fx-T002@@
PART
run python3 -I "$S/plan-generate.py" "$REF" "$T/plan2.md" "$T/part2.md"
check "generate expands files, size and steps from the task commits" \
  bash -c "[ $rc = 0 ] && grep -q '^\*\*Files (in \`app\`):\*\*' '$T/plan2.md' && grep -q '^- Create: \`greet.go\`, \`greet_test.go\`' '$T/plan2.md' && [ -z \"\$(grep -A1 '^\*\*Files (in \`app\`):\*\*' '$T/plan2.md' | sed -n 2p)\" ] && grep -q '^- Modify: \`greet.go\`, \`greet_test.go\`' '$T/plan2.md' && grep -q '^Size: S (' '$T/plan2.md'"
check "steps write the tests first, show the first failure, then write the code" \
  bash -c "sed -n '/^### Task fx-T002/,\$p' '$T/plan2.md' > '$T/t2.md'; a=\$(grep -n 'Step 1:\*\* write the tests' '$T/t2.md' | head -1 | cut -d: -f1); b=\$(grep -n 'expected failure line' '$T/t2.md' | head -1 | cut -d: -f1); c=\$(grep -n 'Step 3:\*\* write the code' '$T/t2.md' | head -1 | cut -d: -f1); [ -n \"\$a\" ] && [ -n \"\$b\" ] && [ -n \"\$c\" ] && [ \"\$a\" -lt \"\$b\" ] && [ \"\$b\" -lt \"\$c\" ]"
check "steps show a changed file as a patch and a new file whole" \
  bash -c "grep -q 'Write \`greet_test.go\`:' '$T/plan2.md' && grep -q 'Apply to \`greet_test.go\`:' '$T/plan2.md' && grep -q '^\`\`\`diff' '$T/plan2.md'"
check "a task with no red.txt entry still gets a step that expects a failure" \
  bash -c "grep -q 'Expect it to fail\.' '$T/plan2.md'"
cp "$REF/red.txt" "$T/red.keep"
printf '== fx-T001 (app) pkgs: ./\n\n' >> "$REF/red.txt"
run python3 -I "$S/plan-generate.py" "$REF" "$T/plan2b.md" "$T/part2.md"
check "a task whose tests passed before its code says so, and does not claim a failure" \
  bash -c "[ $rc = 0 ] && sed -n '/^### Task fx-T001/,/^### Task fx-T002/p' '$T/plan2b.md' | grep -q 'passes at once' && ! sed -n '/^### Task fx-T001/,/^### Task fx-T002/p' '$T/plan2b.md' | grep -q 'Expect it to fail'"
cp "$T/red.keep" "$REF/red.txt"
printf 'big %s fx-T009\n' "$BIG" > "$REF/tasks.map"
check "steps fence what a failing test prints as an output block" \
  bash -c "grep -q '^\`\`\`output' '$T/plan2.md'"
WORK2="$T/work2"; mkdir "$WORK2"
git clone -q "$REF/app" "$WORK2/app" && git -C "$WORK2/app" checkout -q "$B0"
run python3 -I "$S/plan-replay.py" "$T/plan2.md" "$WORK2"
check "replay leaves output blocks alone, and applies the rest of a generated plan" \
  bash -c "[ $rc = 0 ] && grep -q 'fx-T002: 2 blocks applied to app' '$T/out' && git -C '$REF/app' show $C2:greet.go | cmp -s - '$WORK2/app/greet.go'"
printf '### Task fx-T009: too big\n\n@@size fx-T009@@\n' > "$T/big.md"
run python3 -I "$S/plan-generate.py" "$REF" "$T/big-plan.md" "$T/big.md"
check "size refuses an L task, and writes nothing" \
  bash -c "[ $rc != 0 ] && grep -q 'must be split' '$T/out' && [ ! -e '$T/big-plan.md' ]"
# A lock file is generated, not authored: it counts for no size and the plan needs no block for it.
mkdir -p "$REF/web" && git init -q "$REF/web"
printf 'module example.test/web\n\ngo 1.21\n' > "$REF/web/go.mod"
g "$REF/web" add -A && g "$REF/web" commit -qm base
mkdir -p "$REF/web/ui"
printf 'package ui\n' > "$REF/web/ui/a.go"
printf '// spec\n' > "$REF/web/ui/a.test.ts"
printf '#!/bin/sh\necho run\n' > "$REF/web/ui/run.sh"; chmod +x "$REF/web/ui/run.sh"
seq 1 800 | sed 's/^/ "dep": "1.0.0", \/\/ /' > "$REF/web/package-lock.json"
g "$REF/web" add -A && g "$REF/web" commit -qm "fx-T010 a lock file and a little code"
LOCK=$(git -C "$REF/web" rev-parse HEAD)
printf 'web %s fx-T010\n' "$LOCK" > "$REF/tasks.map"
printf '### Task fx-T010: a lock\n\n@@files fx-T010@@\n\nSize: @@size fx-T010@@\n\n@@steps fx-T010@@\n' > "$T/lock.md"
run python3 -I "$S/plan-generate.py" "$REF" "$T/lock-plan.md" "$T/lock.md"
check "a lock file counts for no size and needs no block in the plan" \
  bash -c "[ $rc = 0 ] && grep -q '^Size: S (' '$T/lock-plan.md' && ! grep -q 'package-lock' '$T/lock-plan.md'"
check "a .test.ts file is a test file: the steps write it first" \
  bash -c "a=\$(grep -n 'a.test.ts' '$T/lock-plan.md' | head -1 | cut -d: -f1); b=\$(grep -n 'ui/a.go' '$T/lock-plan.md' | tail -1 | cut -d: -f1); [ -n \"\$a\" ] && [ -n \"\$b\" ] && [ \"\$a\" -lt \"\$b\" ]"
check "a file the commit makes executable is written with the marker, and a plain one without" \
  bash -c "grep -q 'Write \`ui/run.sh\` (executable):' '$T/lock-plan.md' && grep -q 'Write \`ui/a.go\`:' '$T/lock-plan.md'"
WEBW="$T/webw"; mkdir "$WEBW"; git clone -q "$REF/web" "$WEBW/web" && git -C "$WEBW/web" checkout -q "$(git -C "$REF/web" rev-parse HEAD~1)"
run python3 -I "$S/plan-replay.py" "$T/lock-plan.md" "$WEBW"
check "replay sets the executable bit the marker asks for, and only that" \
  bash -c "[ $rc = 0 ] && [ -x '$WEBW/web/ui/run.sh' ] && [ ! -x '$WEBW/web/ui/a.go' ]"
printf 'app %s fx-T001\napp %s fx-T002\n' "$C1" "$C2" > "$REF/tasks.map"
rm -f "$REF/red.txt"

fi
if shard replay; then
# --- plan-replay.py
run python3 -I "$S/plan-generate.py" "$REF" "$T/plan.md" "$T/part1.md" # the plan the generate section would have made
WORK="$T/work"; mkdir "$WORK"
git clone -q "$REF/app" "$WORK/app" && git -C "$WORK/app" checkout -q "$B0"
run python3 -I "$S/plan-replay.py" "$T/plan.md" "$WORK"
check "replay applies each task's blocks to the repo the task names, bash blocks left out" \
  bash -c "[ $rc = 0 ] && grep -q 'fx-T001: 2 blocks applied to app' '$T/out' && grep -q 'fx-T002: 2 blocks applied to app' '$T/out'"
check "replay leaves the code the task commits left" \
  bash -c "git -C '$REF/app' show $C2:greet.go | cmp -s - '$WORK/app/greet.go' && git -C '$REF/app' show $C2:greet_test.go | cmp -s - '$WORK/app/greet_test.go'"
# shellcheck disable=SC2016  # the printf format holds literal backticks and $, not expansions
printf '### Task zz-T001: elsewhere\n\n**Files (in `other`):**\n- Create: `x.go`\n' > "$T/other.md"
run python3 -I "$S/plan-replay.py" "$T/other.md" "$WORK"
check "replay skips a task whose repo is not in the work directory" bash -c "[ $rc = 0 ] && grep -q 'zz-T001: skipped' '$T/out'"
WORK3="$T/work3"; mkdir "$WORK3"
git clone -q "$REF/app" "$WORK3/app" && git -C "$WORK3/app" checkout -q "$B0"
run python3 -I "$S/plan-replay.py" "$T/fenced-heading.md" "$WORK3"
check "replay keeps a heading inside a code block with its task" \
  bash -c "[ $rc = 0 ] && grep -q 'fx-T031: 1 blocks applied' '$T/out' && grep -q 'fx-T033: 1 blocks applied' '$T/out' && ! grep -q 'fx-T032' '$T/out' && grep -q '^### Task fx-T032: not a task\$' '$WORK3/app/inner.txt' && grep -q '^last\$' '$WORK3/app/inner.txt'"

fi
if shard blocks; then
# --- plan-blocks.py
run python3 -I "$S/plan-blocks.py" "$WS" fx-T001
check "blocks lists a task's blocks with kind and target" \
  bash -c "[ $rc = 0 ] && grep -q 'fx-T001 in app:' '$T/out' && grep -q '0: file greet_test.go' '$T/out' && grep -q '1: file greet.go' '$T/out'"
run python3 -I "$S/plan-blocks.py" "$WS" fx-T002
check "blocks lists diff and bash blocks" bash -c "grep -q '0: diff greet.go' '$T/out' && grep -q '2: bash' '$T/out'"
run python3 -I "$S/plan-blocks.py" "$WS" fx-T001 0 1
check "blocks writes file blocks to the task's repo" \
  bash -c "[ $rc = 0 ] && git -C '$REF/app' show $C1:greet.go | cmp -s - '$U/app/greet.go'"
run python3 -I "$S/plan-blocks.py" "$WS" fx-T002 0 1
check "blocks applies diff blocks with git apply" \
  bash -c "[ $rc = 0 ] && git -C '$REF/app' show $C2:greet.go | cmp -s - '$U/app/greet.go'"
run python3 -I "$S/plan-blocks.py" "$WS" fx-T002 0
check "blocks fails loudly on a diff that does not fit" bash -c "[ $rc != 0 ] && grep -q 'did not apply' '$T/out'"
run python3 -I "$S/plan-blocks.py" "$WS" fx-T002 2
check "blocks refuses to apply a bash block" bash -c "[ $rc != 0 ] && grep -q 'bash block' '$T/out'"
run python3 -I "$S/plan-blocks.py" "$WS" fx-T099
check "blocks names a task the plan lacks" bash -c "[ $rc != 0 ] && grep -q 'no task fx-T099' '$T/out'"
run python3 -I "$S/plan-blocks.py" "$T/not-a-workspace" fx-T001
check "blocks refuses a folder that is not an SDD workspace" bash -c "[ $rc != 0 ] && grep -q 'no plan-path' '$T/out'"
WS3="$U/.superpowers/sdd/tasks-heading"; mkdir -p "$WS3" "$U/docs/plans/h"
cp "$T/fenced-heading.md" "$U/docs/plans/h/tasks.md"; printf 'docs/plans/h/tasks.md\n' > "$WS3/plan-path"
run python3 -I "$S/plan-blocks.py" "$WS3" fx-T031
check "blocks lists a task whose code holds a heading, whole" \
  bash -c "[ $rc = 0 ] && grep -q '0: file inner.txt' '$T/out'"
run python3 -I "$S/plan-blocks.py" "$WS3" fx-T032
check "blocks does not take a heading inside a code block for a task" bash -c "[ $rc != 0 ] && grep -q 'no task fx-T032' '$T/out'"

WS4="$U/.superpowers/sdd/tasks-exec"; mkdir -p "$WS4" "$U/docs/plans/x"
# shellcheck disable=SC2016  # the printf format holds literal backticks and $, not expansions
printf '### Task fx-T033: a script\n\n**Files (in `app`):**\n- Create: `run.sh`\n\nWrite `run.sh` (executable):\n\n```sh\n#!/bin/sh\n```\n\nWrite `plain.txt`:\n\n```text\nx\n```\n' > "$U/docs/plans/x/tasks.md"; printf 'docs/plans/x/tasks.md\n' > "$WS4/plan-path"
run python3 -I "$S/plan-blocks.py" "$WS4" fx-T033 0 1
check "blocks makes a file executable when the plan marks it, and no other" \
  bash -c "[ $rc = 0 ] && [ -x '$U/app/run.sh' ] && [ ! -x '$U/app/plain.txt' ]"

fi
if shard task; then
# --- plan-task-start.sh
fresh_app
run "$S/plan-task-start.sh" "$WS" fx-T001 app
check "task-start writes the brief into the workspace and prints the repo's base" \
  bash -c "[ $rc = 0 ] && grep -q 'brief: $WS/task-fx-T001-brief.md' '$T/out' && grep -q \"base: $B0\" '$T/out'"
check "the brief holds its own task and no other" \
  bash -c "grep -q '^### Task fx-T001' '$WS/task-fx-T001-brief.md' && ! grep -q 'fx-T002' '$WS/task-fx-T001-brief.md'"
run "$S/plan-task-start.sh" "$WS" fx-T099 app
check "task-start exits 3 for a task the plan lacks" bash -c "[ $rc = 3 ]"
WS2="$U/.superpowers/sdd/tasks-fenced"; mkdir -p "$WS2" "$U/docs/plans/f"
printf 'docs/plans/f/tasks.md\n' > "$WS2/plan-path"
# shellcheck disable=SC2016  # the printf format holds literal backticks and $, not expansions
printf '### Task fx-T001: one\n\n```text\n### Task fx-T002: a heading inside a fence\n```\n\nmore of one\n\n### Task fx-T002: two\n\nsecond\n' > "$U/docs/plans/f/tasks.md"
run "$S/plan-task-start.sh" "$WS2" fx-T001 app
check "a heading inside a code fence does not end the task" \
  bash -c "grep -q 'more of one' '$WS2/task-fx-T001-brief.md' && ! grep -q '^second' '$WS2/task-fx-T001-brief.md'"

# --- plan-task-done.sh
run "$S/plan-task-done.sh" "$WS" fx-T001 app "$B0" -- echo result-line
check "task-done records a completion line when the command passes" \
  bash -c "[ $rc = 0 ] && grep -q '^Task fx-T001: complete (app commits ' '$WS/progress.md' && grep -q 'result-line' '$WS/progress.md'"
run "$S/plan-task-done.sh" "$WS" fx-T002 app "$B0" -- sh -c 'echo boom; exit 3'
check "task-done records nothing and passes the exit code on when the command fails" \
  bash -c "[ $rc = 3 ] && grep -q 'NOT recorded' '$T/out' && ! grep -q 'fx-T002' '$WS/progress.md'"
run "$S/plan-task-done.sh" "$WS" fx-T002 app "$B0" echo oops
check "task-done wants -- before the command" bash -c "[ $rc = 2 ]"

fi
if shard land; then
# --- plan-task-land.sh
mkdir -p "$T/bin"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/uvx"; chmod +x "$T/bin/uvx"
fresh_app
python3 -I "$S/plan-blocks.py" "$WS" fx-T001 0 1 >/dev/null && python3 -I "$S/plan-blocks.py" "$WS" fx-T002 0 1 >/dev/null
export PLAN_REFERENCE="$REF"
run env PATH="$T/bin:$PATH" "$S/plan-task-land.sh" "$WS" fx-T002 app
check "task-land reports clean checks and files equal to the reference commit" \
  bash -c "[ $rc = 0 ] && grep -q 'gofmt: clean' '$T/out' && grep -q 'test -race: ok' '$T/out' && grep -q 'reuse: ok' '$T/out' && grep -q 'same as reference $C2: 2 file(s)' '$T/out'"
printf '\n// a note\n' >> "$U/app/greet.go"
run env PATH="$T/bin:$PATH" "$S/plan-task-land.sh" "$WS" fx-T002 app
check "task-land shows a file that differs from the reference, without failing" \
  bash -c "[ $rc = 0 ] && grep -q 'DIFFERS from reference $C2: greet.go' '$T/out'"
echo 'func (' >> "$U/app/greet.go"
run env PATH="$T/bin:$PATH" "$S/plan-task-land.sh" "$WS" fx-T002 app
check "task-land exits 1 when the tests fail" bash -c "[ $rc = 1 ] && grep -q 'test -race: FAIL' '$T/out'"
fresh_app
python3 -I "$S/plan-blocks.py" "$WS" fx-T001 0 1 >/dev/null && python3 -I "$S/plan-blocks.py" "$WS" fx-T002 0 1 >/dev/null
printf '#!/bin/sh\necho "reuse: bad licence" >&2\nexit 1\n' > "$T/bin/uvx"
run env PATH="$T/bin:$PATH" "$S/plan-task-land.sh" "$WS" fx-T002 app
check "task-land exits 1 when the licence check fails" bash -c "[ $rc = 1 ] && grep -q 'reuse: FAIL' '$T/out'"
unset PLAN_REFERENCE

fi
if shard states; then
# --- plan-states.sh
run "$S/plan-states.sh" "$REF" app "$B0" good
check "states tests every task commit on its own" \
  bash -c "[ $rc = 0 ] && grep -q '^PASS fx-T001' '$T/out' && grep -q '^PASS fx-T002' '$T/out'"
run "$S/plan-states.sh" "$REF" app good bad
check "states reports a commit that fails and exits 1" bash -c "[ $rc = 1 ] && grep -q '^FAIL fx-T003' '$T/out'"
check "states leaves no worktree behind in the reference repo" \
  bash -c "[ \$(git -C '$REF/app' worktree list | wc -l) = 1 ]"

fi
if shard red; then
# --- plan-red.sh
run "$S/plan-red.sh" "$REF"
check "red shows the first failure of each task's tests against its parent commit" \
  bash -c "[ $rc = 0 ] && grep -q '== fx-T001 (app)' '$T/out' && grep -q 'undefined: Greeting' '$T/out' && grep -q '== fx-T002 (app)' '$T/out' && grep -q 'FAIL: TestGreeting' '$T/out'"
check "red leaves no worktree behind in the reference repo" \
  bash -c "[ \$(git -C '$REF/app' worktree list | wc -l) = 1 ]"

fi
if shard defences; then
# --- plan-defences.py: remove a defence, run the test that should catch it, put the code back
DW="$T/defw"; mkdir "$DW"
git clone -q "$REF/app" "$DW/app" && git -C "$DW/app" checkout -q "$C2"
cat > "$T/rows.json" <<'JSON'
[
  {"task": "fx-T001", "repo": "app", "file": "greet.go", "old": "return \"hello, world\"", "new": "return \"nope\"", "run": "TestGreeting", "what": "the greeting is checked"},
  {"task": "fx-T002", "repo": "app", "file": "greet.go", "old": "package app", "new": "package app // changed", "run": "TestGreeting", "what": "a comment"},
  {"task": "fx-T002", "repo": "app", "file": "greet.go", "old": "return \"hello, world\"", "new": "return", "run": "TestGreeting", "what": "a mutation that does not compile"},
  {"task": "fx-T003", "repo": "app", "file": "greet.go", "old": "this text is not in the file", "new": "x", "run": "TestGreeting", "what": "a defence that is not there"}
]
JSON
run python3 -I "$S/plan-defences.py" "$DW" "$T/rows.json" fx-T001
check "defences fails the test of a defence that is tested, prints it, and restores the file"   bash -c "[ $rc = 0 ] && grep -q '^| fx-T001 | the greeting is checked | \`TestGreeting\` |' '$T/out' && git -C '$DW/app' diff --quiet && ! grep -q fx-T002 '$T/out'"
run python3 -I "$S/plan-defences.py" "$DW" "$T/rows.json" fx-T002
check "defences exits 1 for a defence nothing tests, and for a mutation that does not compile"   bash -c "[ $rc = 1 ] && grep -q '^| fx-T002 | a comment | NOT FAILED |' '$T/out' && grep -q '^| fx-T002 | a mutation that does not compile | NOT FAILED |' '$T/out' && grep -q 'does the mutation compile' '$T/out' && git -C '$DW/app' diff --quiet"
run python3 -I "$S/plan-defences.py" "$DW" "$T/rows.json" fx-T003
check "defences exits 1 when the text to remove is not in the file"   bash -c "[ $rc = 1 ] && grep -q 'NOT RUN' '$T/out' && grep -q 'the text to remove is not in app/greet.go' '$T/out'"
run python3 -I "$S/plan-defences.py" "$DW" "$T/rows.json"
check "defences runs every task when none is named, and fails if any row failed"   bash -c "[ $rc = 1 ] && [ \$(grep -c '^| fx-' '$T/out') = 4 ]"
printf '\n// edited by hand\n' >> "$DW/app/greet.go"
run python3 -I "$S/plan-defences.py" "$DW" "$T/rows.json" fx-T001
check "defences refuses a file with changes that aren't committed, and leaves it as it is" \
  bash -c "[ $rc != 0 ] && grep -q \"aren't committed\" '$T/out' && grep -q 'edited by hand' '$DW/app/greet.go'"
git -C "$DW/app" checkout -q -- greet.go
fi
if [ -n "${SHARD:-}" ] && [ "$SHARD_MATCHED" -eq 0 ]; then echo "FAIL SHARD=$SHARD matches no section of this test"; fail=1; fi
exit $fail
