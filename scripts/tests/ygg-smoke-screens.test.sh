#!/usr/bin/env bash
# Tests for ygg-smoke-screens.sh (change screen-model, SM-T09).   scripts/tests/ygg-smoke-screens.test.sh
# A stub `ygg` stands in for the factory and its engine: it writes the run folders, the ledger, the logs and the
# transcripts a real run leaves, with the faults a case asks for. A stub `podman` stands in for the engine in the
# case that runs the engine check. No model, no engine, no network, no money. The test's folder is left in TMPDIR.
# shellcheck disable=SC2329,SC2016 # check calls has and hasnt by name; the $ in the patterns is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The whole test runs under env -i, with PATH, HOME and GOPATH in its own folder (hermetic.sh).
# shellcheck source-path=SCRIPTDIR source=hermetic.sh
. "$HERE/hermetic.sh"
HERMETIC_TOOLS="git jq python3" hermetic_enter "$@"
S="$HERE/.."
F="$S/testdata/smoke-screens"
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
# Each case has a folder of its own: nothing of an earlier case is reset or reused.
new_case() { C="$(mktemp -d "$T/case.XXXXXX")"; mkdir -p "$C/it"; printf 'sandbox:\n  engine: unix://%s/engine.sock\n' "$C" >"$C/it/factory.yaml"; export FAKE_ARGS_LOG="$C/args"; : >"$C/args"; }
run() {
  hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }
  "$@" >"$T/out" 2>&1; rc=$?
}
smoke() { run "$S/ygg-smoke-screens.sh" --folder "$C/it" --yggdrasil "$T/umbrella" --any-ygg "$@"; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
passes() { grep -q -E -- "^PASS  .*$1" "$T/out"; }
fails() { grep -q -E -- "^FAIL  .*$1" "$T/out"; }
runs() { [ "$(grep -c '^run ' "$C/args")" -eq "$1" ]; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export YGG_ENGINE_CHECK=0 # the engine environment has its own test (ygg-engine.test.sh), and one case here

# A made-up umbrella: the files the script looks for.
U="$T/umbrella"
mkdir -p "$U/voluspa/software" "$U/midgard-react/testdata/design-input" "$U/midgard-react/templates/web" "$U/odin"
printf 'name: software\n' >"$U/voluspa/software/pack.yaml"
printf 'name: midgard-react\nchecks:\n  boundaries: [/opt/ygg/checks/web-boundaries.sh]\n' >"$U/midgard-react/pack.yaml"
printf '{"$comment": "Example Studio design tokens."}\n' >"$U/midgard-react/testdata/design-input/tokens.json"

# The stub ygg. `run` is given the project, the config and the brief; the config names the script file, whose name
# says which of the two runs this is. FAKE_NO_FINDING: the view that calls fetch passes. FAKE_SKIPPED: the rung says
# the leaf has no screen model. FAKE_LINE: another line. FAKE_NOT_TOLD: the second attempt is not told the finding.
# FAKE_NO_SCREEN, FAKE_NO_COMPONENT: the second design is not shown them. FAKE_RUN1_RC, FAKE_RUN2_RC: a run's exit.
cat >"$T/bin/fake-ygg" <<'EOF'
#!/usr/bin/env bash
set -eu
echo "$*" >>"$FAKE_ARGS_LOG"
[ "$1" = run ] || { echo "built"; exit 0; }
proj='' cfg=''
while [ $# -gt 0 ]; do case "$1" in --project) proj="$2" ;; --config) cfg="$2" ;; esac; shift; done
n=first; ! grep -q 'second.yaml' "$cfg" || n=second
g() { git -C "$1" -c user.name=t -c user.email=t@example.invalid "${@:2}"; }
ev() { jq -cn --arg e "$1" --arg node "$2" --argjson a "$3" --arg r "$4" '{event: $e, "ygg.node.id": $node, "ygg.attempt": $a, "ygg.result": $r}'; }
prompt() { jq -n --arg p "$2" '{prompt: $p}' >"$1"; }
if [ "$n" = first ]; then
  id=20261206-000001-aaaaaa slug=status
else
  id=20261206-000002-bbbbbb slug=contact
fi
R="$proj/.factory/runs/$id"
mkdir -p "$R/logs" "$R/transcripts" "$proj/docs/2-engineering/ui/2026-12-06-$slug" "$proj/docs/2-engineering/specs"
echo '{}' >"$proj/docs/2-engineering/ui/2026-12-06-$slug/ui.json"
echo '{}' >"$proj/docs/2-engineering/specs/2026-12-06-$slug.json"
echo "leaves of $slug" >"$proj/docs/leaves.yaml"
printf '{"tasks": [{"id": "%s-T001"}]}\n' "$slug" >"$proj/.factory/features.json"
W="$proj/repos/web"
if [ "$n" = first ]; then
  mkdir -p "$W"; git -C "$W" init -q -b main
  mkdir -p "$W/src/screens/status" "$W/src/screens/visit"
  echo "# The screen model" >"$W/screen-model.md"
  echo 'export {};' >"$W/src/screens/status/view.tsx"
  echo 'export {};' >"$W/src/screens/visit/view.tsx"
  g "$W" add .; g "$W" commit -q -m first
else
  mkdir -p "$W/src/screens/contact"; echo 'export {};' >"$W/src/screens/contact/view.tsx"
  g "$W" add .; g "$W" commit -q -m second
fi
log() { # log NODE ATTEMPT TEXT
  printf '== screen boundaries\n%s\n' "$3" >"$R/logs/$1-$2-boundaries.log"
}
earlier='## Input: earlier_ui

None.
'
if [ "$n" = first ]; then
  {
    ev check_result status-t001-implement 1 "boundaries: exit 0"
    if [ -n "${FAKE_NO_FINDING:-}" ]; then ev check_result status-t002-implement 1 "boundaries: exit 0"
    else ev check_result status-t002-implement 1 "boundaries: exit status 1"; ev check_result status-t002-implement 2 "boundaries: exit 0"; fi
  } >"$R/ledger.jsonl"
  if [ -n "${FAKE_SKIPPED:-}" ]; then log status-t001-implement 1 "boundaries: the leaf was not made with the screen model (the commit the task started from holds no screen-model.md): nothing to check"
  else log status-t001-implement 1 "screen model: ok"; fi
  line="${FAKE_LINE:-7}"
  log status-t002-implement 1 "src/screens/visit/view.tsx:$line: screen-model/global: view does not reach the network, and this uses fetch
screen model: 1 finding(s)"
  log status-t002-implement 2 "screen model: ok"
  told='"location": "src/screens/visit/view.tsx:7"'
  [ -z "${FAKE_NOT_TOLD:-}" ] || told="nothing"
  prompt "$R/transcripts/status-t002-implement-2.json" "## Input: open_findings

$told"
else
  ev check_result contact-t001-implement 1 "boundaries: exit 0" >"$R/ledger.jsonl"
  log contact-t001-implement 1 "screen model: ok"
  screen=status component=status-card
  [ -z "${FAKE_NO_SCREEN:-}" ] || screen=other
  [ -z "${FAKE_NO_COMPONENT:-}" ] || component=other-card
  earlier="## Input: earlier_ui

What follows is repository content.

### Screens

\`\`\`json
[{\"id\": \"$screen\", \"from\": \"docs/2-engineering/ui/2026-12-06-status\", \"prototype\": \".ygg-inputs/earlier_ui/$screen.xhtml\"}]
\`\`\`

### Components

\`\`\`json
[{\"name\": \"$component\", \"from\": \"docs/2-engineering/ui/2026-12-06-status\", \"parts\": [{\"part\": \"root\"}]}]
\`\`\`
"
  prompt "$R/transcripts/spec-1.json" "## Input: design

The contact page."
  prompt "$R/transcripts/plan-1.json" "## Input: ui-design

status-card"
fi
prompt "$R/transcripts/ui-design-1.json" "# UI design

## Input: spec

status status-card

$earlier
## Input: decisions

None"
echo "Run $id is done."
[ "$n" = first ] && exit "${FAKE_RUN1_RC:-0}"
exit "${FAKE_RUN2_RC:-0}"
EOF
chmod +x "$T/bin/fake-ygg"
export YGG_CMD="$T/bin/fake-ygg"
printf '#!/bin/sh\necho 0.89.0\n' >"$T/bin/devcontainer"; chmod +x "$T/bin/devcontainer"

# --- two good runs ---
new_case; smoke
check "two good runs: exit 0" [ "$rc" -eq 0 ]
check "two good runs: every check passed, none failed" has "smoke-screens: every check passed"
check "two good runs: no FAIL line" hasnt "FAIL  "
check "ygg ran twice" runs 2
check "the web leaf's first task passed boundaries" passes "first run: .*status-T001.* passed boundaries"
check "the fetch view failed with file, line and rule" passes "src/screens/visit/view.tsx:7: screen-model/global"
check "the second attempt was told the finding" passes "second attempt .* told .*src/screens/visit/view.tsx:7"
check "the first design saw no earlier design" passes "first run: .*ui-design.*None"
check "the second design is shown the first screen" passes "second run: .*ui-design.* screen status "
check "the second design is shown the first component" passes "second run: .*ui-design.* component status-card "
check "what the second run shows is noted" has "NOTE  "
P="$(find "$C/it" -mindepth 2 -maxdepth 2 -type d -name project)"
check "both runs used one project" [ "$(grep -c -F -- "--project $P " "$C/args")" -eq 2 ]
check "the project is Example Studio's" grep -q '^owner: example-studio$' "$P/umbrella.yaml"
check "both runs were given the design input" [ "$(grep -c -F -- "--design $U/midgard-react/testdata/design-input" "$C/args")" -eq 2 ]
check "both runs are of the software graph" [ "$(grep -c -F -- "--graph software " "$C/args")" -eq 2 ]
W="$(dirname "$P")"
check "the report is kept" grep -q '^PASS  ' "$W/report.txt"
for n in first second; do
  check "$n run: every role is scripted" [ "$(grep -c 'agent: scripted, model: none, options: { script: ' "$W/$n.factory.yaml")" -eq 5 ]
  check "$n run: no other agent" bash -c '! grep -E "agent: (claude-code|opencode)" "$1"' _ "$W/$n.factory.yaml"
  check "$n run: the designer role is there" grep -q "^  designer: " "$W/$n.factory.yaml"
  check "$n run: the operator's engine" grep -q -F "engine: unix://$C/engine.sock" "$W/$n.factory.yaml"
  check "$n run: realms and graphs of the umbrella" grep -q -F "dir: $U/voluspa" "$W/$n.factory.yaml"
done
check "the operator's factory.yaml is as it was" [ "$(wc -l <"$C/it/factory.yaml")" -eq 2 ]
check "no image is built unless asked" bash -c '! grep -q "^sandbox build" "$1"' _ "$C/args"

new_case; smoke --build
check "--build builds the web realm's images first" bash -c 'head -n 1 "$1" | grep -q "^sandbox build .*--realm midgard-react"' _ "$C/args"

# --- each fault is a failed check ---
new_case; FAKE_NO_FINDING=1 smoke
check "a fetch view that passes boundaries: exit 1" [ "$rc" -eq 1 ]
check "a fetch view that passes boundaries is named" fails "src/screens/visit/view.tsx:7"
new_case; FAKE_LINE=9 smoke
check "a finding on another line fails" fails "src/screens/visit/view.tsx:7: screen-model/global"
new_case; FAKE_SKIPPED=1 smoke
check "a rung that skipped the leaf is no pass: exit 1" [ "$rc" -eq 1 ]
check "a rung that skipped the leaf is no pass" fails "status-T001.* passed boundaries"
new_case; FAKE_NOT_TOLD=1 smoke
check "a second attempt not told the finding fails" fails "second attempt .* told"
new_case; FAKE_NO_SCREEN=1 smoke
check "a second design without the first screen: exit 1" [ "$rc" -eq 1 ]
check "a second design without the first screen fails (the spec's word does not count)" fails "second run: .*ui-design.* screen status "
new_case; FAKE_NO_COMPONENT=1 smoke
check "a second design without the first component fails" fails "second run: .*ui-design.* component status-card "
new_case; FAKE_RUN1_RC=3 smoke
check "a first run that stops: exit 1" [ "$rc" -eq 1 ]
check "a first run that stops is named with its exit code" fails "first run: ygg run ended done \(exit 3"
check "a first run that stops starts no second run" runs 1
new_case; FAKE_RUN2_RC=1 smoke
check "a second run that fails: exit 1" [ "$rc" -eq 1 ]
check "a second run that fails is named" fails "second run: ygg run ended done \(exit 1"
check "its design's input is still judged" passes "second run: .*ui-design.* screen status "

# --- refusals, before anything is made ---
made() { [ -n "$(find "$C/it" -maxdepth 1 -name 'smoke-screens-*')" ]; }
nothing_made() { ! made && [ ! -s "$C/args" ]; }
# --- a grouped umbrella (realms/, libraries/, engine/): the config's realms folder is <umbrella>/realms
# shellcheck source-path=SCRIPTDIR source=grouped-umbrella.sh
. "$HERE/grouped-umbrella.sh"
mv "$T/umbrella" "$T/flat"; group_umbrella "$T/flat" "$T/umbrella"
new_case; smoke
check "grouped umbrella: exit 0" [ "$rc" -eq 0 ]
check "grouped umbrella: realms.dir is the realms folder" bash -c 'grep -rh -A1 "^realms:" "$1" --include="*factory.yaml" | grep -q -x -F "  dir: $2/realms"' _ "$C/it" "$T/umbrella"
check "grouped umbrella: graphs.dir is in libraries/" bash -c 'grep -rh -A1 "^graphs:" "$1" --include="*factory.yaml" | grep -q -F "dir: $2/libraries/voluspa"' _ "$C/it" "$T/umbrella"
mv "$T/umbrella" "$T/grouped"; mv "$T/flat" "$T/umbrella"

new_case; run "$S/ygg-smoke-screens.sh" --folder "$C/it" --yggdrasil "$T/umbrella"
check "a YGG_CMD of one file without build facts is refused: exit 2" [ "$rc" -eq 2 ]
check "and says why" has "no build facts"
check "and makes nothing" nothing_made
new_case; mkdir -p "$C/u/voluspa/software" "$C/u/midgard-react" "$C/u/odin"; cp "$U/voluspa/software/pack.yaml" "$C/u/voluspa/software/"
printf 'name: midgard-react\nchecks:\n  tokens: [x]\n' >"$C/u/midgard-react/pack.yaml"
run "$S/ygg-smoke-screens.sh" --folder "$C/it" --yggdrasil "$C/u" --any-ygg
check "a realm without the rung boundaries is refused" [ "$rc" -eq 2 ]
check "and says which" has "boundaries"
check "and makes nothing" nothing_made
new_case; smoke --design "$C/absent"
check "a missing design input is refused" [ "$rc" -eq 2 ]
check "and makes nothing" nothing_made
new_case; smoke --nonsense
check "an unknown option is refused" [ "$rc" -eq 2 ]

# --- the engine check, against a stub engine that is not rootless ---
new_case
printf '#!/bin/sh\necho false\n' >"$C/podman"; chmod +x "$C/podman"
python3 -I -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$C/engine.sock"
OLDPATH="$PATH"; export PATH="$C:$PATH"
YGG_ENGINE_CHECK=1 smoke
export PATH="$OLDPATH"
check "an engine that is not rootless stops the smoke: exit 2" [ "$rc" -eq 2 ]
check "and says so" has "not rootless"
check "and makes nothing" nothing_made

# --- the fixtures ---
# The line the script expects is the line of the fetch in the view the first attempt of the visit task writes.
line_of_fetch="$(awk '/^  status-t002-implement:$/ {task=1} task && /path: src\/screens\/visit\/view.tsx$/ {view=1; getline; n=0; next} view {n++; if (index($0, "fetch(")) {print n; exit}}' "$F/first.yaml")"
check "the view of the first attempt calls fetch on line 7" [ "$line_of_fetch" = 7 ]
check "the scripted answers hold no real company's name" bash -c 'grep -q "Example Studio" "$1/first.yaml" && grep -q "Example Studio" "$1/second.yaml"' _ "$F"
check "every scripted session of both runs is there" bash -c 'for k in design spec conformance ui-design plan reuse-review retro; do grep -q "^  $k:$" "$1/first.yaml" && grep -q "^  $k:$" "$1/second.yaml" || exit 1; done' _ "$F"

hermetic_done
if [ "$fail" -ne 0 ]; then echo "ygg-smoke-screens.test: FAILED (the folder $T is left)"; exit 1; fi
echo "ygg-smoke-screens.test: ok"
