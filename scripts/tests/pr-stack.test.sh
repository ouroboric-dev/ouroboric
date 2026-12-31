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
printf '%s\n' "$*" >> "$FAKE_LOG.all"
[ "$1" != --read ] || shift
shift # the repo
notfound() { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
broken() { [ ! -e "$G/fail/$1" ] || { cat "$G/fail/$1" >&2; exit 1; }; }
file() { [ -e "$1" ] || notfound; cat "$1"; }
args="$*"
case "$args" in
  "gh repo view "*) echo main ;;
  *contents/.github/pull-requests.json*) broken setting; file "$G/setting" ;;
  *"-X POST"*/stacks/*/add*) broken add; cat "$G/add.json" 2>/dev/null || echo '{"number":9}' ;;
  *"-X POST"*/stacks*) broken create; cat "$G/create.json" 2>/dev/null || echo '{"number":9}' ;;
  */rules/branches/*) broken rules; cat "$G/rules.json" 2>/dev/null || echo '[]' ;;
  *'stacks?'*) broken stacks; if [ -e "$G/stacks.json" ]; then cat "$G/stacks.json"; else echo '[]'; fi ;;
  */stacks/*) n="${args##*/stacks/}"; file "$G/stack-${n%% *}.json" ;;
  */compare/*) broken compare; n="${args##*...}"; n="${n%%\?*}"; cat "$G/compare-$n.json" 2>/dev/null || echo '{"behind_by": 0}' ;;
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
    | jq -s --argjson n "$n" '{number: $n, open: true, base: {ref: "main"}, pull_requests: .}' > "$G/stack-$n.json"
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
fresh; echo '{"behind_by": 1}' > "$G/compare-b.json"; refused "a branch lacks a commit of the one below" '#2 lacks 1 commit of a, the branch of the one below' 1 2 3
check "and it prints the rebase command" said 'git fetch origin && git rebase origin/a'
fresh; pr 1 main 'x/a;b' open true; pr 2 'x/a;b' b; echo '{"behind_by": 1}' > "$G/compare-b.json"; refused "a branch name with special characters" 'git rebase origin/x/a\\;b' 1 2 3
check "and it is one part of the address" logged 'compare/x%2Fa%3Bb\.\.\.b?'
evil_ref=$'a\u202ez'; fresh; pr 1 main "$evil_ref"; pr 2 "$evil_ref" b; echo '{"behind_by": 1}' > "$G/compare-b.json"; run link odin 1 2 3
check "and a direction character of a branch name is not printed" bash -c '[ "$1" = 2 ] && ! LC_ALL=C.UTF-8 grep -qP "[\x{202e}]" "$2" && ! grep -q "202" "$2"' _ "$rc" "$T/err"
fresh; echo '{"behind_by": 3}' > "$G/compare-c.json"; refused "the top one lacks commits" '#3 lacks 3 commits of b' 1 2 3
fresh; pr 1 main a open true 9; pr 2 a b open true 9; stack 9 1:open 2:open; echo '{"behind_by": 1}' > "$G/compare-b.json"; refused "one of a stack that is there lacks a commit" '#2 lacks' 1 2 3
fresh; echo '{"behind_by": 4}' > "$G/compare-a.json"; run link odin 1 2 3
check "the bottom one behind the default branch: linked" bash -c '[ "$1" = 0 ]' _ "$rc"
check "and it is not compared" bash -c "! grep -q 'compare/main' '$FAKE_LOG'"
for odd in '{}' '{"behind_by": "1"}' 'x' '[]'; do
  fresh; echo "$odd" > "$G/compare-b.json"; refused "a comparison of another shape ($odd)" 'cannot compare #2' 1 2 3
done
fresh; echo "gh: Not Found (HTTP 404)" > "$G/fail/compare"; refused "the branches cannot be compared" 'cannot compare #2' 1 2 3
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
check "making fails: says what holds" bash -c 'grep -q "auto-merge is off on all" "$1" && grep -q "did not confirm.*run this again" "$1" && grep -q 422 "$1"' _ "$T/err"
fresh; pr 1 main a open false 9; pr 2 a b open false 9; stack 9 1:open 2:open; echo x > "$G/fail/add"; run link odin 1 2 3
check "adding fails: exit 1, nothing is claimed about the stack" bash -c '[ "$1" = 1 ] && grep -q "did not confirm.*run this again" "$2" && ! grep -q "as it was" "$2"' _ "$rc" "$T/err"

# status
fresh; stack 9 1:closed 2:open 3:open
jq -s . "$G/stack-9.json" > "$G/stacks.json"
# view N STATE REVIEW CHECKS [BASE]: its branch is hN, on main unless BASE is given
view() {
  jq -n --arg n "$1" --arg s "$2" --arg d "$3" --argjson c "$4" --arg b "${5:-main}" '{title: "title", state: $s,
    reviewDecision: $d, statusCheckRollup: $c, baseRefName: $b, headRefName: ("h" + $n)}' > "$G/view-$1.json"
}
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
fresh; stack 9 1:open 2:open 3:open; view 1 OPEN APPROVED '[]'; view 2 OPEN APPROVED '[]' h1; view 3 OPEN APPROVED '[]' h2
echo '{"behind_by": 2}' > "$G/compare-h2.json"; echo '{"behind_by": 5}' > "$G/compare-h1.json"; run status odin 9
check "status: the one that lacks commits of the one below needs a rebase" bash -c 'grep -qx "  #2 open approved, no checks, needs a rebase onto h1: title" <<<"$1"' _ "$out"
check "status: only that one; behind the default branch is fine" bash -c '[ "$1" = 0 ] && [ "$(grep -c "needs a rebase" <<<"$2")" = 1 ]' _ "$rc" "$out"
fresh; stack 9 1:open 2:open 3:open; view 1 OPEN APPROVED '[]'; view 2 OPEN APPROVED '[]' h1; view 3 OPEN APPROVED '[]'; echo x > "$G/fail/compare"; run status odin 9
check "status: branches that cannot be compared: exit 2, and it is named" bash -c '[ "$1" = 2 ] && grep -q "cannot compare #2" "$2"' _ "$rc" "$T/err"
check "status: its line says so, and the rest is shown" bash -c 'grep -q "#2 open .*cannot tell whether it needs a rebase: title" <<<"$1" && grep -q "#3 open" <<<"$1"' _ "$out"
fresh; stack 9 1:merged; view 1 MERGED APPROVED '[]' gone; echo x > "$G/fail/compare"; run status odin 9
check "status: a merged one is not compared" bash -c '[ "$1" = 0 ]' _ "$rc"
fresh; run status odin
check "status with no open stack: says so, exit 0" bash -c '[ "$1" = 0 ] && grep -q "no open stack" <<<"$2"' _ "$rc" "$out"
fresh; run status odin 77
check "status of a stack that is not there: exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"

# use
fresh; run; check "no argument: usage, exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
fresh; run check 'a/b'; check "a bad repo: exit 2, no call" bash -c '[ "$1" = 2 ] && [ ! -s "$2" ]' _ "$rc" "$FAKE_LOG"
# Text of others never reaches the terminal with control or direction characters.
dirty() { LC_ALL=C.UTF-8 grep -qP '[\x{1b}\x{7}\x{9b}\x{202e}\x{2066}\x{200f}]' <<<"$out$(cat "$T/err")"; }
clean() { if dirty; then check "$1" false; else check "$1" true; fi; }
evil=$'e\e[31mvil \u202etxt\u2066\a'
fresh; jq --arg t "$evil" '.title = $t' "$G/pr-2.json" > "$G/v" && mv "$G/v" "$G/pr-2.json"; run link odin 1 2 3
check "link: a title is printed" bash -c '[ "$1" = 0 ] && grep -q "#2 .*vil" <<<"$2"' _ "$rc" "$out"
clean "link: no control or direction character"
fresh; stack 9 1:open; view 1 OPEN '' '[{"name":"x","status":"COMPLETED","conclusion":"FAILURE"}]'
jq --arg t "$evil" '.title = $t | .statusCheckRollup[0].name = $t' "$G/view-1.json" > "$G/v" && mv "$G/v" "$G/view-1.json"; run status odin 9
check "status: title and check name are printed" said 'checks failed: e .*vil'
clean "status: title and check name are clean"
fresh; printf 'gh: \e[2Jboom \u202e (HTTP 500)\n' > "$G/fail/stacks"; run check odin
check "an error text is printed" said boom
clean "an error text is clean"

# status: pages, conclusions, reruns, required checks
fresh; stack 9 1:open; stack 8 2:open; view 1 OPEN APPROVED '[]'; view 2 OPEN APPROVED '[]'
{ jq -s . "$G/stack-9.json"; jq -s . "$G/stack-8.json"; } > "$G/stacks.json"; run status odin
check "status: every page of the stacks" bash -c 'grep -q "stack 9" <<<"$1" && grep -q "stack 8" <<<"$1"' _ "$out"
check "status: asks for all pages" logged '[-][-]paginate'
fresh; stack 9 1:open 2:closed; jq -s '.[0].open = false | .' "$G/stack-9.json" > "$G/stacks.json"; run status odin
check "status: a closed stack is not shown" said 'no open stack'
checks() { # DESCRIPTION WANTED ROLLUP-JSON
  view 1 OPEN APPROVED "$3"; run status odin 9
  check "$1" bash -c '[ "$1" = 0 ] && grep -qxF "  #1 open approved, $2: title" <<<"$3"' _ "$rc" "$2" "$out"
}
done_() { printf '{"name":"%s","workflowName":"%s","status":"COMPLETED","conclusion":"%s","startedAt":"2026-01-0%sT00:00:00Z"}' "$1" "${4:-ci}" "$2" "${3:-1}"; }
fresh; stack 9 1:open
checks "skipped and neutral pass" 'checks passed' "[$(done_ a SUCCESS),$(done_ b SKIPPED),$(done_ c NEUTRAL)]"
for c in STALE CANCELLED SOMETHING_NEW; do checks "$c does not pass" 'checks failed: a' "[$(done_ a $c)]"; done
checks "a later run of a check counts" 'checks passed' "[$(done_ a FAILURE 1),$(done_ a SUCCESS 2)]"
checks "a later run that failed counts" 'checks failed: a' "[$(done_ a FAILURE 2),$(done_ a SUCCESS 1)]"
checks "a queued rerun counts, though it has no time" 'checks running' "[$(done_ a SUCCESS),{\"name\":\"a\",\"workflowName\":\"ci\",\"status\":\"QUEUED\",\"startedAt\":\"0001-01-01T00:00:00Z\"}]"
checks "one name in two workflows is two checks" 'checks failed: a' "[$(done_ a FAILURE),$(done_ a SUCCESS 2 other)]"
echo '[{"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"lint"},{"context":"test"}]}}]' > "$G/rules.json"
checks "a required check that is not there: not passed" 'required checks not reported: test' "[$(done_ lint SUCCESS)]"
checks "all required ones there" 'checks passed' "[$(done_ lint SUCCESS),{\"context\":\"test\",\"state\":\"SUCCESS\"}]"
check "status: the rules of the stack's base are read" logged 'repos/ouroboric-dev/odin/rules/branches/main'
echo x > "$G/fail/rules"; run status odin 9
check "status: rules that cannot be read: exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
fresh; stack 9 1:open 2:open; view 2 OPEN APPROVED '[]'; run status odin 9
check "status: a pull request that cannot be read: exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
check "and it is named" said '#1'

# an answer of another shape is an error
fresh; echo '{"message":"odd"}' > "$G/pr-2.json"; refused "a pull request of another shape" '#2' 1 2 3
fresh; pr 1 main a open false 9; echo '{}' > "$G/stack-9.json"; refused "a stack of another shape" 'stack 9' 1 2 3
for f in create add; do
  fresh; [ $f = create ] || { pr 1 main a open false 9; pr 2 a b open false 9; stack 9 1:open 2:open; }
  echo '{}' > "$G/$f.json"; run link odin 1 2 3
  check "$f answers another shape: exit 1, not confirmed" bash -c '[ "$1" = 1 ] && ! grep -q "stack null" <<<"$2" && grep -q "did not confirm" "$3"' _ "$rc" "$out" "$T/err"
done
fresh; echo '{}' > "$G/stacks.json"; run check odin
check "check: another shape of the stacks: exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
run status odin
check "status: another shape of the stacks: exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
fresh; stack 9 1:open; echo '{}' > "$G/view-1.json"; run status odin 9
check "status: another shape of a pull request: exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
fresh; echo '{}' > "$G/stack-9.json"; run status odin 9
check "status: another shape of one stack: exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"

# an armer that is not known, and the settings
for e in 'del(.auto_merge.enabled_by)' '.auto_merge.enabled_by.type = "Organization"'; do
  fresh; jq "$e" "$G/pr-1.json" > "$G/v" && mv "$G/v" "$G/pr-1.json"; run link odin 1 2 3
  check "armer unknown ($e): left on, and said as such" bash -c '[ "$1" = 0 ] && grep -q "#1 .*left on: not armed by a bot" <<<"$2" && ! grep -q "pr merge" "$3"' _ "$rc" "$out" "$FAKE_LOG"
done
for bad in '{"stacked": false, "stacked": true}' '{"stacked": {}, "stacked": true}'; do
  fresh; printf '%s' "$bad" > "$G/setting"; run check odin
  check "a repeated key ($bad): exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
done
fresh; rm "$G/setting"; ln -s "$T/nowhere" "$T/home/pull-requests.json"; run check odin
check "a dangling link in the operator's folder: exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
fresh; rm "$G/setting"; mkdir "$T/home/pull-requests.json"; run check odin
check "an operator's file that cannot be read: exit 2" bash -c '[ "$1" = 2 ]' _ "$rc"
rmdir "$T/home/pull-requests.json"
for a in 'check odin x' 'status odin 1 2' 'status odin x' 'status' 'link odin' 'frob odin'; do
  fresh; read -ra w <<<"$a"; run "${w[@]}"
  check "arguments '$a': usage, exit 2, no call" bash -c '[ "$1" = 2 ] && [ ! -s "$2" ] && grep -q usage "$3"' _ "$rc" "$FAKE_LOG" "$T/err"
done

# What the script must never do: over every call of every case above, what is not a read is one of three writes.
V='-H X-GitHub-Api-Version: 2026-03-10'
allowed="^odin gh (pr merge [0-9]+ --repo ouroboric-dev/odin --disable-auto|api $V -X POST repos/ouroboric-dev/odin/stacks(/[0-9]+/add)?( -F pull_requests\[\]=[0-9]+)+)\$"
check "every write is one of the three allowed" bash -c '! grep -v "^--read " "$1" | grep -Ev "$2"' _ "$FAKE_LOG.all" "$allowed"
check "and there were writes to judge" grep -qv '^--read ' "$FAKE_LOG.all"
exit "$fail"
