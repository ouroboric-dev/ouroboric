#!/usr/bin/env bash
# Tests for ygg-evidence.sh, ygg-smoke-loop.sh and ygg-smoke-realms.sh.   scripts/tests/ygg-evidence.test.sh
# A fake `ygg` and a fake `devcontainer` stand in for the real tools: no model, no engine, no network.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/.."
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
run() { "$@" >"$T/out" 2>&1; rc=$?; }
# shellcheck disable=SC2329  # has and hasnt run through check
has() { grep -q -F -- "$1" "$T/out"; }
# shellcheck disable=SC2329  # has and hasnt run through check
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
export HOME="$T/home"; mkdir -p "$HOME"
export YGG_ENGINE_CHECK=0 # the engine environment has its own test (ygg-engine.test.sh)

SECRET='sekret-value-0123456789'
# A fake ygg: `run` writes a ledger (with a retry line and a line that leaks the secret) and exits with
# $FAKE_RUN_RC; `status` and `doctor` print one line each; `sandbox build` prints one line.
mkdir -p "$T/bin"
cat > "$T/bin/ygg" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  status) echo "run:      $2"; echo "status:   done" ;;
  doctor) echo "OK    config: fake" ;;
  sandbox) echo "built" ;;
  run)
    if [ "$2" = report ]; then # `ygg run report RUN --redact [--config FILE] --project DIR`: what odin prints (B-522)
      echo "$*" >"$FAKE_REPORT_ARGS"; run_id="$3"
      echo "# ygg evidence: run $3"; echo; echo "status:   done"
      echo "leaked: $SOME_API_KEY"
      while [ $# -gt 0 ]; do [ "$1" = --project ] && proj="$2"; shift; done
      grep '"event":"retry"' "$proj/.factory/runs/$run_id/ledger.jsonl" 2>/dev/null || true
      exit 0
    fi
    echo "$*" >> "${FAKE_ARGS_LOG:-/dev/null}"
    while [ $# -gt 0 ]; do [ "$1" = --project ] && proj="$2"; shift; done
    id=20261017-000000-000001
    mkdir -p "$proj/.factory/runs/$id"
    {
      echo '{"seq":1,"ygg.run.id":"'$id'","event":"node_started","ygg.node.id":"hello"}'
      echo '{"seq":2,"ygg.run.id":"'$id'","event":"retry","ygg.note":"overloaded, key '"$CLAUDE_CODE_OAUTH_TOKEN"'"}'
      echo '{"seq":3,"ygg.run.id":"'$id'","event":"node_finished","ygg.node.id":"hello","gen_ai.usage.input_tokens":10}'
    } > "$proj/.factory/runs/$id/ledger.jsonl"
    echo "token is $CLAUDE_CODE_OAUTH_TOKEN and sk-or-v1-abcdefghijklmnopqrstuvwx"
    exit "${FAKE_RUN_RC:-0}" ;;
esac
EOF
# shellcheck disable=SC2016  # the printf format holds a literal ${...}, not an expansion
printf '#!/usr/bin/env bash\necho "${FAKE_CLI_VERSION:-0.89.0}"\n' > "$T/bin/devcontainer"
chmod +x "$T/bin/ygg" "$T/bin/devcontainer"
export PATH="$T/bin:$PATH"

# --- ygg-evidence.sh on a project with a ledger.
P="$T/proj"; mkdir -p "$P/.factory/runs/r1" "$P/.factory/runs/r2"
cat > "$P/.factory/runs/r2/ledger.jsonl" <<EOF
{"seq":1,"event":"node_started","ygg.node.id":"a"}
{"seq":2,"event":"node_finished","ygg.node.id":"a","gen_ai.usage.input_tokens":7}
{"seq":3,"event":"run_paused","ygg.note":"usage limit reached, key $SECRET"}
{"seq":4,"event":"retry","ygg.note":"Bearer abcdefghijklmnopqrstuvwxyz0123"}
{"seq":5,"event":"task_blocked","ygg.task.id":"gallery-t2","ygg.note":"its loop gave up"}
{"seq":6,"event":"realm_loaded","ygg.realm.name":"smoke-api"}
{"seq":7,"event":"docs_published","ygg.node.id":"spec-docs"}
{"seq":8,"event":"node_returned","ygg.node.id":"ready"}
EOF
echo '{"seq":1,"event":"node_finished"}' > "$P/.factory/runs/r1/ledger.jsonl"
: > "$T/cfg.yaml"
export SOME_API_KEY="$SECRET" FAKE_REPORT_ARGS="$T/report-args"
run "$S/ygg-evidence.sh" --config "$T/cfg.yaml" "$P"
check "the newest run is the default" has "# ygg evidence: run r2"
mkdir -p "$T/clip"; printf '#!/bin/sh\ncat >"%s"\n' "$T/clipped" >"$T/clip/wl-copy"; chmod +x "$T/clip/wl-copy"
WAYLAND_DISPLAY=wayland-0 PATH="$T/clip:$PATH" run "$S/ygg-evidence.sh" --config "$T/cfg.yaml" "$P" --clip
check "--clip copies the report with wl-copy" bash -c "grep -q -F '# ygg evidence: run r2' '$T/clipped' && grep -q 'copied to the clipboard' '$T/out'"
run env -u WAYLAND_DISPLAY -u DISPLAY "$S/ygg-evidence.sh" --config "$T/cfg.yaml" "$P" --clip
check "--clip with no desktop session says what it needs, and the report is still printed" bash -c "grep -q 'needs wl-copy or xclip' '$T/out' && grep -q '# ygg evidence: run r2' '$T/out'"
check "the report is ygg's: ygg run report --redact, with the run, the config and the project" test "$(cat "$FAKE_REPORT_ARGS")" = "run report r2 --redact --project $P --config $T/cfg.yaml"
check "what ygg prints is in the report" has "status:   done"
# What the report holds (status, doctor, the ledger lines that matter) is tested in odin (`ygg run report --redact`).
check "an environment secret is removed" hasnt "$SECRET"
check "a bearer token is removed" hasnt "abcdefghijklmnopqrstuvwxyz0123"
check "a marker shows what was removed" has "[REDACTED]"
run "$S/ygg-evidence.sh" "$P" r1
check "a named run is used" has "# ygg evidence: run r1"
run "$S/ygg-evidence.sh" "$T/nowhere"
check "a missing project is refused" test "$rc" -eq 2
mkdir -p "$T/empty"
run "$S/ygg-evidence.sh" "$T/empty"
check "a project with no run is refused" test "$rc" -eq 2
printf 'out line 1\nout line 2 %s\n' "$SECRET" > "$T/captured.txt"
run "$S/ygg-evidence.sh" --output "$T/captured.txt" "$P"
check "a captured output is in the report, redacted" has "out line 1"
check "a secret in the captured output is removed" hasnt "$SECRET"
unset SOME_API_KEY

# --- ygg-smoke-loop.sh.
D="$T/ygg-it"; mkdir -p "$D"
printf 'CLAUDE_CODE_OAUTH_TOKEN=%s\n' "$SECRET" > "$T/factory.env"
export YGG_ODIN="$T/odin" YGG_CMD="$T/bin/ygg"
args=(--folder "$D" --env "$T/factory.env" --graph "$T/realm")
run "$S/ygg-smoke-loop.sh" "${args[@]}"
check "a missing factory.yaml is refused" test "$rc" -eq 2
touch "$D/factory.yaml"
FAKE_CLI_VERSION=0.88.0 run "$S/ygg-smoke-loop.sh" "${args[@]}"
check "a wrong devcontainer version is refused" test "$rc" -eq 2
FAKE_RUN_RC=4 run "$S/ygg-smoke-loop.sh" --build "${args[@]}"
check "the exit code of the run is the script's" test "$rc" -eq 4
check "no bind mount is asked for (loop)" bash -c "! grep -q -i 'bind mount\|mountpoint' '$T/out'"
check "the project is made" test -f "$D/smoke-loop/umbrella.yaml"
check "the images are built on request" has "built"
check "the report is printed" has "# ygg evidence: run 20261017-000000-000001"
check "the retry line is in the report" has '"event":"retry"'
check "the credential is not in the saved report" test -z "$(grep -F -- "$SECRET" "$D/h11-report.txt")"
check "a token shape is removed from the saved report" test -z "$(grep -F -- sk-or-v1-abcdefghijklmnopqrstuvwx "$D/h11-report.txt")"
# The state a run leaves behind (.factory/ and a moved leaf pointer) is allowed; anything else is refused.
PR="$D/smoke-loop"
g() { git -C "$1" -c user.name=Test -c user.email=test@example.invalid -c protocol.file.allow=always "${@:2}"; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
git init -q -b main "$T/leaf" && g "$T/leaf" commit -q --allow-empty -m leaf
mkdir -p "$PR/repos" && g "$PR" submodule add -q "$T/leaf" repos/app && g "$PR" commit -qm "leaf repos/app"
g "$PR/repos/app" commit -q --allow-empty -m "the run's merge"
check "the test project shows the moved pointer" test "$(git -C "$PR" status --short | grep -c '^ M repos/app$')" -eq 1
FAKE_RUN_RC=0 run "$S/ygg-smoke-loop.sh" "${args[@]}"
check "the state an earlier run left (.factory/, a moved pointer) still runs" test "$rc" -eq 0
echo dirty > "$PR/dirty.txt"
run "$S/ygg-smoke-loop.sh" "${args[@]}"
check "another change is refused" test "$rc" -eq 2
check "and the refusal names the file" has "dirty.txt"

# --- ygg-smoke-realms.sh.
R="$T/ygg-realms"; mkdir -p "$R"
rargs=(--folder "$R" --env "$T/factory.env")
run "$S/ygg-smoke-realms.sh" "${rargs[@]}"
check "a missing factory.yaml is refused (realms)" test "$rc" -eq 2
printf 'mode: unattended\n' > "$R/factory.yaml"
run "$S/ygg-smoke-realms.sh" "${rargs[@]}"
check "a config with no realms section is refused" test "$rc" -eq 2
check "and the refusal says why" has "no realms section"
printf 'mode: unattended\nrealms:\n  dir: /somewhere\ngraphs:\n  dir: /somewhere\n' > "$R/factory.yaml"
FAKE_CLI_VERSION=0.88.0 run "$S/ygg-smoke-realms.sh" "${rargs[@]}"
check "a wrong devcontainer version is refused (realms)" test "$rc" -eq 2
FAKE_RUN_RC=5 run "$S/ygg-smoke-realms.sh" --build "${rargs[@]}"
check "the exit code of the run is the script's (realms)" test "$rc" -eq 5
check "no bind mount is asked for (realms)" bash -c "! grep -q -i 'bind mount\|mountpoint' '$T/out'"
projects=("$R"/smoke-realms-*/)
check "a project is made, with no leaf" test -f "${projects[0]}umbrella.yaml"
check "the images of every realm are built on request" has "built"
check "the report is printed (realms)" has "# ygg evidence: run 20261017-000000-000001"
check "the credential is not in the saved realms report" test -z "$(grep -F -- "$SECRET" "$R/h13-report.txt")"
sleep 1
FAKE_RUN_RC=0 run "$S/ygg-smoke-realms.sh" "${rargs[@]}"
projects=("$R"/smoke-realms-*/)
check "each run gets a project of its own" test "${#projects[@]}" -eq 2

# The same script runs the content smoke run: another graph, a brief, and a tag for its files.
printf 'a brief\n' > "$T/brief.md"
sleep 1 # a project is named by the second it is made in
FAKE_ARGS_LOG="$T/args.log" FAKE_RUN_RC=0 run "$S/ygg-smoke-realms.sh" "${rargs[@]}" --graph software --brief "$T/brief.md" --tag h15
check "the graph and the brief are given to the run" grep -q -- "--graph software --brief $T/brief.md" "$T/args.log"
check "no run argument holds --realm" bash -c "! grep -q -- '--realm' '$T/args.log'"
check "the files of the run carry the tag" test -f "$R/h15-run.txt" -a -f "$R/h15-report.txt"
mkdir -p "$T/identity"
sleep 1
FAKE_ARGS_LOG="$T/args3.log" FAKE_RUN_RC=0 run "$S/ygg-smoke-realms.sh" "${rargs[@]}" --graph software --brief "$T/brief.md" --design "$T/identity" --tag h15
check "the design input is given to the run" grep -q -- "--design $T/identity" "$T/args3.log"
check "without --design the run is given none" bash -c "! grep -q -- '--design' '$T/args.log'"
run "$S/ygg-smoke-realms.sh" "${rargs[@]}" --design "$T/nope"
check "a design input that is not a folder is refused" bash -c "[ $rc = 2 ] && grep -q 'design input' '$T/out'"
run "$S/ygg-smoke-realms.sh" "${rargs[@]}" --brief "$T/nope.md"
check "a brief that is not there is refused" test "$rc" -eq 2
sleep 1
FAKE_ARGS_LOG="$T/args2.log" run "$S/ygg-smoke-realms.sh" "${rargs[@]}"
check "without options the run is the smoke-lead graph folder of odin with no brief" bash -c "grep -q -- '--graph $T/odin/testdata/smoke-realms/smoke-lead' '$T/args2.log' && ! grep -q -- '--brief' '$T/args2.log' && ! grep -q -- '--realm' '$T/args2.log'"
printf 'mode: unattended\nrealms:\n  dir: /somewhere\n' > "$R/factory.yaml"
run "$S/ygg-smoke-realms.sh" "${rargs[@]}" --graph software
check "a graph given by name needs a config with a graphs section" test "$rc" -eq 2
check "and the refusal says why" has "no graphs section"
printf 'mode: unattended\nrealms:\n  dir: /somewhere\n# graphs:\n#   dir: /somewhere\n' > "$R/factory.yaml"
run "$S/ygg-smoke-realms.sh" "${rargs[@]}" --graph software
check "a commented-out graphs section does not count" bash -c "[ $rc = 2 ] && grep -q 'no graphs section' '$T/out'"
printf 'mode: unattended\nrealms:\n  dir: /somewhere\n  graphs:\n    dir: /somewhere\n' > "$R/factory.yaml"
run "$S/ygg-smoke-realms.sh" "${rargs[@]}" --graph software
check "a graphs key indented under another key does not count" bash -c "[ $rc = 2 ] && grep -q 'no graphs section' '$T/out'"

exit "$fail"
