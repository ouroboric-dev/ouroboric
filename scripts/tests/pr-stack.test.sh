#!/usr/bin/env bash
# Tests for pr-stack.sh against a fake as-bot.sh.   scripts/tests/pr-stack.test.sh
# A check's program is single-quoted on purpose (its own bash expands it), and helpers are called through check.
# shellcheck disable=SC2016,SC2329
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }

# The script runs from a copy next to a fake as-bot.sh, which logs each call and plays GitHub from the files of $G:
# default, setting (the project's file), pr-N.json, view-N.json, stack-N.json; a file of fail/ makes a call fail.
mkdir -p "$T/s" "$T/home"
cp "$HERE/../pr-stack.sh" "$HERE/../yggdrasil-scripts.sh" "$T/s/"
cat > "$T/s/as-bot.sh" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_LOG"
[ "$1" != --read ] || shift
shift # the repo
notfound() { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
broken() { [ ! -e "$G/fail/$1" ] || { cat "$G/fail/$1" >&2; exit 1; }; }
file() { [ -e "$1" ] || notfound; cat "$1"; }
args="$*"
case "$args" in
  "gh repo view "*) echo main ;;
  *contents/.github/pull-requests.json*) broken setting; file "$G/setting" ;;
  *"-X POST"*/stacks/*/add*) broken add ;;
  *"-X POST"*/stacks*) broken create; echo '{"number":9}' ;;
  *'stacks?'*) broken stacks; if [ -e "$G/stacks.json" ]; then cat "$G/stacks.json"; else echo '[]'; fi ;;
  */stacks/*) n="${args##*/stacks/}"; file "$G/stack-${n%% *}.json" ;;
  */pulls/*) broken pulls; n="${args##*/pulls/}"; file "$G/pr-${n%% *}.json" ;;
  "gh pr view "*) broken view; file "$G/view-$4.json" ;;
  "gh pr merge "*) broken "disable-$4" ;;
  *) echo "fake: unexpected: $args" >&2; exit 1 ;;
esac
FAKE
chmod +x "$T/s/pr-stack.sh" "$T/s/as-bot.sh"
export FAKE_LOG="$T/log" G="$T/g" OUROBORIC_HOME="$T/home"
export YGG_SCRIPTS_FROM="$HERE/.."

# pr N BASE HEAD [STATE] [AUTO: true (the bot armed it) | person | false] [STACK] [HEADREPO]
pr() {
  jq -n --argjson n "$1" --arg b "$2" --arg h "$3" --arg s "${4:-open}" --arg a "${5:-false}" \
    --arg st "${6:-}" --arg hr "${7:-ouroboric-dev/odin}" \
    '{number: $n, title: "title \($n)", state: $s, base: {ref: $b}, head: {ref: $h, repo: {full_name: $hr}},
      auto_merge: (if $a == "false" then null else {merge_method: "squash",
        enabled_by: (if $a == "person" then {login: "someone", type: "User"}
                     else {login: "ouroboric-pr-bot[bot]", type: "Bot"} end)} end)}
     + (if $st == "" then {} else {stack: {number: ($st | tonumber)}} end)' > "$G/pr-$1.json"
}
# stack N NUMBER:STATE...
stack() {
  local n="$1" p; shift
  for p in "$@"; do jq -n --argjson n "${p%:*}" --arg s "${p#*:}" '{number: $n, state: $s}'; done \
    | jq -s --argjson n "$n" '{number: $n, open: true, pull_requests: .}' > "$G/stack-$n.json"
}
# A fresh GitHub with the project's setting on and three pull requests in a chain, the bottom one armed.
fresh() {
  rm -rf -- "$G" "$T/home/pull-requests.json"; mkdir -p "$G/fail"; : > "$FAKE_LOG"
  echo '{"stacked": true}' > "$G/setting"
  pr 1 main a open true; pr 2 a b; pr 3 b c
}
run() { out="$("$T/s/pr-stack.sh" "$@" 2>"$T/err")"; rc=$?; }
said() { grep -q -- "$1" <<<"$out$(cat "$T/err")"; }
logged() { grep -q -- "$1" "$FAKE_LOG"; }
writes() { grep -c -e '-X POST' -e 'pr merge' "$FAKE_LOG"; }
no_writes() { [ "$(writes)" = 0 ]; }

# check: the setting
fresh; run check odin
check "on by the project: exit 0 and one line that says why" bash -c '[ "$1" = 0 ] && [ "$(wc -l <<<"$2")" = 1 ] && grep -q project <<<"$2"' _ "$rc" "$out"
check "check reads with --read only" bash -c "! grep -v '^--read ' '$FAKE_LOG'"
fresh; echo '{"stacked": false}' > "$G/setting"; echo '{"stacked": true}' > "$T/home/pull-requests.json"; run check odin
check "the project's off wins over the user's on" bash -c '[ "$1" = 3 ]' _ "$rc"
check "the project's off is named" said project
fresh; rm "$G/setting"; echo '{"stacked": true}' > "$T/home/pull-requests.json"; run check odin
check "no project file: the user's on" bash -c '[ "$1" = 0 ]' _ "$rc"
check "the user's setting is named" said 'your setting'
fresh; echo '{}' > "$G/setting"; echo '{"stacked": true}' > "$T/home/pull-requests.json"; run check odin
check "a project file that says nothing: the user's" bash -c '[ "$1" = 0 ]' _ "$rc"
fresh; rm "$G/setting"; run check odin
check "no setting anywhere: off" bash -c '[ "$1" = 3 ]' _ "$rc"
check "off by default: GitHub's stacks are not asked" bash -c "! grep -q 'stacks?' '$FAKE_LOG'"
for bad in 'not json' '{"stacked": "yes"}' '{"stacked": null}' '[true]' ''; do
  fresh; printf '%s' "$bad" > "$G/setting"; echo '{"stacked": true}' > "$T/home/pull-requests.json"; run check odin
  check "project file '$bad': cannot tell, exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
done
fresh; rm "$G/setting"; echo '{"stacked": 1}' > "$T/home/pull-requests.json"; run check odin
check "the user's file of another type: exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
fresh; echo "gh: Server Error (HTTP 500)" > "$G/fail/setting"; run check odin
check "the project's file cannot be read: exit 2, not off" bash -c '[ "$1" = 2 ]' _ "$rc"

# check: enabled on GitHub
fresh; echo "gh: Not Found (HTTP 404)" > "$G/fail/stacks"; run check odin
check "404 on stacks: exit 3" bash -c '[ "$1" = 3 ]' _ "$rc"
check "404 on stacks: says not supported or not enabled" said 'not supported or not enabled'
fresh; echo "as-bot: POST /x: HTTP 404: Not Found" > "$G/fail/stacks"; run check odin
check "a 404 that is not the stacks' own answer: cannot tell, exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
fresh; echo "gh: Forbidden (HTTP 403)" > "$G/fail/stacks"; run check odin
check "another failure: cannot tell, exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"

# link
fresh; run link odin 1 2 3
check "link: exit 0" bash -c '[ "$1" = 0 ]' _ "$rc"
check "link: auto-merge off on the one that had it" logged 'gh pr merge 1 --repo ouroboric-dev/odin --disable-auto'
check "link: only that one" bash -c "[ \"\$(grep -c 'pr merge' '$FAKE_LOG')\" = 1 ]"
check "link: the stack made, bottom to top" logged '-X POST repos/ouroboric-dev/odin/stacks -F pull_requests\[\]=1 -F pull_requests\[\]=2 -F pull_requests\[\]=3$'
check "link: with the API version" logged 'X-GitHub-Api-Version: 2026-03-10'
check "link: auto-merge goes off before the stack is made" bash -c '[ "$(grep -n "pr merge" "$1" | cut -d: -f1)" -lt "$(grep -n -e "-X POST" "$1" | cut -d: -f1)" ]' _ "$FAKE_LOG"
check "link: prints the stack" bash -c 'grep -q "stack 9" <<<"$1" && grep -q "#1 .*title 1" <<<"$1" && grep -q "#3 .*title 3" <<<"$1"' _ "$out"

fresh; pr 1 main a open false 9; pr 2 a b open false 9; pr 3 b c open false 9; stack 9 1:open 2:open 3:open; run link odin 1 2 3
check "run again: exit 0, nothing written" bash -c '[ "$1" = 0 ]' _ "$rc"
check "run again: no write" no_writes

fresh; pr 1 main a open false 9; pr 2 a b open false 9; stack 9 1:open 2:open; run link odin 1 2 3
check "extend: exit 0" bash -c '[ "$1" = 0 ]' _ "$rc"
check "extend: only the new one is added" logged '-X POST repos/ouroboric-dev/odin/stacks/9/add -F pull_requests\[\]=3$'
fresh; pr 2 main b open false 9; pr 3 b c open false 9; pr 4 c d; stack 9 1:closed 2:open 3:open; run link odin 2 3 4
check "extend a stack whose bottom has merged: the new one only" logged '/stacks/9/add -F pull_requests\[\]=4$'

# link: a person's auto-merge is theirs
fresh; pr 2 a b open person; run link odin 1 2 3
check "a person's auto-merge: exit 0" bash -c '[ "$1" = 0 ]' _ "$rc"
check "a person's auto-merge is left: only the bot's goes off" bash -c '[ "$(grep "pr merge" "$1" | grep -o "pr merge [0-9]*" | tr "\n" " ")" = "pr merge 1 " ]' _ "$FAKE_LOG"
check "its line of the stack says so" bash -c 'grep -q "#2 .*auto-merge left on: a person armed it" <<<"$1" && [ "$(grep -c "left on" <<<"$1")" = 1 ]' _ "$out"
fresh; pr 1 main a open person 9; pr 2 a b open person 9; stack 9 1:open 2:open; run link odin 1 2 3
check "extending keeps a person's auto-merge" bash -c '[ "$1" = 0 ] && ! grep -q "pr merge" "$2"' _ "$rc" "$FAKE_LOG"
fresh; pr 2 a b open person; echo x > "$G/fail/create"; run link odin 1 2 3
check "making fails with a person's auto-merge on: it is named as left" bash -c 'grep -q "left on #2" "$1" && ! grep -q "off on all" "$1"' _ "$T/err"

# link: refuses before it changes anything
refused() { # DESCRIPTION WORDS PR...
  local d="$1" w="$2"; shift 2; run link odin "$@"
  check "$d: exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
  check "$d: says why" said "$w"
  check "$d: nothing changed" no_writes
}
fresh; pr 2 a b closed; refused "one is not open" 'not open' 1 2 3
fresh; pr 2 a b open false '' someone/odin; refused "from a fork" 'fork' 1 2 3
fresh; refused "not on the branch of the one below" 'stands on' 1 3 2
fresh; pr 1 other a; refused "the bottom is not on the default branch" 'default branch' 1 2 3
fresh; pr 2 a b open false 4; stack 4 7:open 2:open; refused "one in another stack" 'stack 4' 1 2 3
fresh; pr 1 main a open true 9; pr 2 a b open true 9; stack 9 1:open 2:open 8:open; refused "a stack that holds one not named" 'stack 9' 1 2 3
fresh; refused "one pull request" 'usage' 1
fresh; refused "not a number" 'usage' 1 https://github.com/x
fresh; rm "$G/pr-3.json"; refused "one cannot be read" '#3' 1 2 3
fresh; echo '{"stacked": false}' > "$G/setting"; run link odin 1 2 3
check "link while off: exit 3, nothing changed" bash -c '[ "$1" = 3 ]' _ "$rc"
check "link while off: no write" no_writes
check "link while off: names pr-open.sh" said 'pr-open.sh'

# link: a step fails half way
fresh; pr 2 a b open true; echo "boom" > "$G/fail/disable-2"; run link odin 1 2 3
check "disabling fails: exit 1" bash -c '[ "$1" = 1 ]' _ "$rc"
check "disabling fails: says what holds" bash -c 'grep -q "off on #1" "$1" && grep -q "still armed on #2" "$1" && grep -q "no stack" "$1" && grep -q boom "$1"' _ "$T/err"
check "disabling fails: no stack is made" bash -c "! grep -q -e '-X POST' '$FAKE_LOG'"
fresh; echo "gh: Validation Failed (HTTP 422)" > "$G/fail/create"; run link odin 1 2 3
check "making fails: exit 1" bash -c '[ "$1" = 1 ]' _ "$rc"
check "making fails: says what holds" bash -c 'grep -q "auto-merge is off on all" "$1" && grep -q "no stack was made" "$1" && grep -q 422 "$1"' _ "$T/err"
fresh; pr 1 main a open false 9; pr 2 a b open false 9; stack 9 1:open 2:open; echo x > "$G/fail/add"; run link odin 1 2 3
check "adding fails: exit 1, the stack is as it was" bash -c '[ "$1" = 1 ] && grep -q "stack 9 is as it was" "$2"' _ "$rc" "$T/err"

# status
fresh; stack 9 1:closed 2:open 3:open
jq -s . "$G/stack-9.json" > "$G/stacks.json"
view() { jq -n --arg s "$2" --arg d "$3" --argjson c "$4" '{title: "title", state: $s, reviewDecision: $d, statusCheckRollup: $c}' > "$G/view-$1.json"; }
view 1 MERGED APPROVED '[{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"},{"context":"ci","state":"SUCCESS"}]'
view 2 OPEN REVIEW_REQUIRED '[{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"unit","status":"IN_PROGRESS","conclusion":""}]'
view 3 OPEN '' '[{"name":"unit","status":"COMPLETED","conclusion":"FAILURE"},{"name":"lint","status":"QUEUED","conclusion":""}]'
run status odin
check "status: exit 0" bash -c '[ "$1" = 0 ]' _ "$rc"
check "status: bottom to top" bash -c '[ "$(grep -o "^ *#[0-9]*" <<<"$1" | tr -d " \n")" = "#1#2#3" ]' _ "$out"
check "status: a merged one says only that, whatever GitHub still says about its review" bash -c 'grep -qx "  #1 merged: title" <<<"$1"' _ "$out"
check "status: waiting for approval, checks running" bash -c 'grep -q "#2 open .*review required.*checks running" <<<"$1"' _ "$out"
check "status: a failed check is named" bash -c 'grep -q "#3 open .*checks failed: unit" <<<"$1"' _ "$out"
check "status writes nothing and reads with --read" bash -c "! grep -v '^--read ' '$FAKE_LOG'"
view 2 OPEN APPROVED '[]'; run status odin 9
check "status of one stack; no checks is said" bash -c 'grep -q "#2 open .*no checks" <<<"$1"' _ "$out"
fresh; run status odin
check "status with no open stack: says so, exit 0" bash -c '[ "$1" = 0 ] && grep -q "no open stack" <<<"$2"' _ "$rc" "$out"
fresh; run status odin 77
check "status of a stack that is not there: exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"

# use
fresh; run; check "no argument: usage, exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
fresh; run check 'a/b'; check "a bad repo: exit 2, no call" bash -c '[ "$1" = 2 ] && [ ! -s "$2" ]' _ "$rc" "$FAKE_LOG"
# What the script must never do.
check "no merge, approve, enqueue, admin, unstack, update-branch or force push" \
  bash -c '! grep -v "^ *#" "$1" | grep -E -e "--admin|--approve|enqueue|unstack|update-branch|--force|git push|/merge\b|--auto( |$)"' _ "$T/s/pr-stack.sh"
exit "$fail"
