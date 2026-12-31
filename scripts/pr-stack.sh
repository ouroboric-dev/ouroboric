#!/usr/bin/env bash
# Stacked pull requests of one repository: is this way of working on, make a stack of open pull requests, and show one.
# The person approves each and merges the top one, which lands those below it too, each as its own squash commit.
# This script never merges, approves or enqueues. Everything runs through as-bot.sh. Agent-run.
#   pr-stack.sh check REPO              exit 0 on, 3 off or not supported, 2 cannot tell or wrong use; one line says why
#   pr-stack.sh link REPO PR PR...      numbers, bottom to top: auto-merge that a bot armed goes off on each (a
#                                       person's stays, and its line says so), then the stack is made, or extended
#                                       when the first ones are one already. Safe to run again. It refuses a branch
#                                       that lacks a commit of the one below. Exit 0 done,
#                                       3 off, 2 refused with nothing changed, 1 a step failed (it says what holds now)
#   pr-stack.sh status REPO [STACK]     each open stack, or STACK: state, approval, checks and whether one needs a rebase,
#                                       bottom to top
# The setting is {"stacked": true} or false in .github/pull-requests.json on the repository's default branch, else in
# pull-requests.json of the operator's folder (OUROBORIC_HOME, else ~/.ouroboric). The project's wins when it says
# anything; with neither it is off. Only GitHub has stacks, and as-bot.sh reaches nothing else, so no provider is
# looked up: GitHub's own answer on the repository's stacks says whether they are enabled there.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=yggdrasil-scripts.sh
. "$HERE/yggdrasil-scripts.sh"
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-home.sh"
ORG="ouroboric-dev"
API=(-H 'X-GitHub-Api-Version: 2026-03-10')
usage() { echo "usage: pr-stack.sh check REPO | link REPO PR PR... | status REPO [STACK]" >&2; exit 2; }
die() { echo "pr-stack: $*" >&2; exit 2; }
ERR="$(mktemp)"
trap 'rm -f -- "$ERR"' EXIT

[ $# -ge 2 ] || usage
cmd="$1" repo="$2"; shift 2
[[ "$repo" =~ ^[A-Za-z0-9._-]+$ ]] || die "bad repo: $repo"
BASE="repos/$ORG/$repo"

read_gh() { "$HERE/as-bot.sh" --read "$repo" gh "$@" 2>"$ERR"; }
write_gh() { "$HERE/as-bot.sh" "$repo" gh "$@" 2>"$ERR"; }
# Titles, check names, ref names and error texts are others' words: no control or direction character gets through.
CLEAN='def clean: gsub("[\\p{Cc}\\p{Cf}]"; " ");'
clean() { printf '%s' "$1" | jq -Rrs "$CLEAN clean"; } # no <<<: its newline would become a space
why() { jq -Rrs "$CLEAN clean" <"$ERR"; }
# shaped FILTER ANSWER: the answer is one JSON value and FILTER holds for it
shaped() { jq -es "length == 1 and (.[0] | $1)" >/dev/null 2>&1 <<<"$2"; }
# shellcheck disable=SC2016 # a jq program
IS_STACK='(.number | type) == "number" and (.base.ref | type) == "string" and (.pull_requests | type) == "array"
  and all(.pull_requests[]; (.number | type) == "number" and (.state | type) == "string")'
IS_PR='all(.state, .title, .head.ref, .base.ref; type == "string")' 
not_found() { grep -q '(HTTP 404)' "$ERR"; } # gh's own words: as-bot.sh's say "HTTP 404:" and are another failure

# says FILE-CONTENT WHERE: prints true, false or nothing (the key is absent); exit 2 for anything else
says() {
  [ "$(jq -c --stream 'select(length == 2 and .[0][0] == "stacked")' <<<"$1" 2>/dev/null | wc -l)" -le 1 ] \
    || die "$2 holds the key stacked more than once"
  jq -ers 'if length == 1 and (.[0] | type) == "object" then
      .[0] | if has("stacked") | not then "-" elif (.stacked | type) == "boolean" then (.stacked | tostring)
             else error("") end
    else error("") end' <<<"$1" 2>/dev/null | sed 's/^-$//' || die "$2 is not {\"stacked\": true} or false"
}

# Sets on (0 or 3) and line. Exits 2 when it cannot tell.
check_on() {
  local content value="" from="" file
  if content="$(read_gh api "${API[@]}" -H 'Accept: application/vnd.github.raw+json' "$BASE/contents/.github/pull-requests.json")"; then
    value="$(says "$content" ".github/pull-requests.json of $repo")" || exit 2
    from="the project's setting"
  else
    not_found || die "cannot tell: the project's setting could not be read: $(why)"
  fi
  if [ -z "$value" ]; then
    file="$(ouroboric_home)/pull-requests.json" || exit 2
    if [ -e "$file" ] || [ -L "$file" ]; then
      content="$(cat -- "$file")" || die "cannot tell: $file cannot be read"
      value="$(says "$content" "your pull-requests.json")" || exit 2
      from="your setting"
    fi
  fi
  on=3
  case "$value" in
    "") line="off: neither the project nor you turned stacked pull requests on for $repo"; return ;;
    false) line="off: $from says so for $repo"; return ;;
  esac
  if content="$(read_gh api "${API[@]}" "$BASE/stacks?per_page=1")"; then
    shaped 'type == "array"' "$content" || die "cannot tell whether GitHub has stacks for $repo: its answer is not a list"
    on=0 line="on: $from, and GitHub has stacks for $repo"
  else
    not_found || die "cannot tell whether GitHub has stacks for $repo: $(why)"
    line="off: stacks are not supported or not enabled here ($from asks for them; GitHub answers 404 for $repo)"
  fi
}

# behind PR BELOW HEAD: prints how many commits of BELOW the branch HEAD lacks, as GitHub has both
behind() {
  local path json
  path="$(jq -rn --arg r "$BASE" --arg b "$2" --arg h "$3" '"\($r)/compare/\($b | @uri)...\($h | @uri)?per_page=1"')"
  json="$(read_gh api "${API[@]}" "$path")" || die "cannot compare #$1 with the branch below it: $(why)"
  shaped 'type == "object" and (.behind_by | type) == "number"' "$json" \
    || die "cannot compare #$1 with the branch below it: GitHub's answer is not a comparison"
  jq -r .behind_by <<<"$json"
}

print_stack() { # NUMBER, then one "PR<TAB>head<TAB>base<TAB>title" line per argument, bottom to top
  local n="$1" i=0 pr head base title
  shift
  echo "stack $n of $repo, bottom to top:"
  for row in "$@"; do
    IFS=$'\t' read -r pr head base title <<<"$row"
    i=$((i + 1))
    echo "  $i. #$pr $head -> $base: $title"
  done
}

link() {
  local default pr json rows=() prev="" stack="" k=0 i=0 s armed=() off=() kept=() now held new=() fields=() out n note path lacks
  [ $# -ge 2 ] || usage
  for pr in "$@"; do [[ "$pr" =~ ^[0-9]+$ ]] || usage; done
  check_on
  if [ "$on" != 0 ]; then
    echo "$line"
    echo "Open them one at a time with scripts/pr-open.sh, each once the one below has merged."
    exit 3
  fi

  # Everything is read and judged before anything changes.
  default="$(read_gh repo view "$ORG/$repo" --json defaultBranchRef -q .defaultBranchRef.name)" && [ -n "$default" ] \
    || die "cannot read the default branch of $repo: $(why)"
  for pr in "$@"; do
    i=$((i + 1))
    json="$(read_gh api "${API[@]}" "$BASE/pulls/$pr")" || die "cannot read #$pr: $(why)"
    shaped "$IS_PR" "$json" || die "cannot read #$pr: GitHub's answer is not a pull request"
    [ "$(jq -r .state <<<"$json")" = open ] || die "#$pr is not open"
    [ "$(jq -r '.head.repo.full_name // ""' <<<"$json")" = "$ORG/$repo" ] \
      || die "#$pr comes from a fork, which a stack cannot hold"
    if [ "$i" = 1 ]; then
      [ "$(jq -r .base.ref <<<"$json")" = "$default" ] \
        || die "#$pr is the bottom one and is not on the default branch $default"
    else
      [ "$(jq -r .base.ref <<<"$json")" = "$prev" ] \
        || die "#$pr stands on $(clean "$(jq -r .base.ref <<<"$json")"), not on $(clean "$prev"), the branch of the one below"
      lacks="$(behind "$pr" "$prev" "$(jq -r .head.ref <<<"$json")")" || exit 2
      [ "$lacks" = 0 ] || die "#$pr lacks $lacks commit$([ "$lacks" = 1 ] || echo s) of $(clean "$prev"), the branch of the one below:" \
        "in its worktree, at the commit on origin, git fetch origin && git rebase origin/$(printf '%q' "$(clean "$prev")")." \
        "The skill stacked-prs says how it goes up: a new branch and pull request when it is in no stack yet"
    fi
    s="$(jq -r '.stack.number // empty' <<<"$json")"
    if [ -n "$s" ]; then
      [ -z "$stack" ] || [ "$stack" = "$s" ] || die "#$pr is in stack $s, and one below it in stack $stack"
      [ "$k" = $((i - 1)) ] || die "#$pr is in stack $s, and one below it is not"
      stack="$s" k="$i"
    fi
    note=""
    case "$(jq -r 'if .auto_merge == null then "off" else .auto_merge.enabled_by.type? // "unknown" end' <<<"$json")" in
      off) ;;
      Bot) armed+=("$pr") ;;
      User) kept+=("#$pr") note=" (auto-merge left on: a person armed it)" ;;
      *) kept+=("#$pr") note=" (auto-merge left on: not armed by a bot)" ;;
    esac
    rows+=("$(jq -r --arg n "$pr" --arg note "$note" \
      "$CLEAN"' [$n, (.head.ref | clean), (.base.ref | clean), (.title | clean) + $note] | @tsv' <<<"$json")")
    prev="$(jq -r .head.ref <<<"$json")"
  done
  if [ -n "$stack" ]; then
    json="$(read_gh api "${API[@]}" "$BASE/stacks/$stack")" || die "cannot read stack $stack: $(why)"
    shaped "$IS_STACK" "$json" || die "cannot read stack $stack: GitHub's answer is not a stack"
    held="$(jq -r '[.pull_requests[] | select(.state == "open") | .number] | join(" ")' <<<"$json")"
    [ "$held" = "${*:1:k}" ] \
      || die "stack $stack holds the open pull requests $held: name them all, in its order, then the new ones"
  fi

  for i in "${!armed[@]}"; do
    pr="${armed[$i]}"
    if ! write_gh pr merge "$pr" --repo "$ORG/$repo" --disable-auto >/dev/null; then
      echo "pr-stack: turning auto-merge off failed on #$pr: $(why)" >&2
      echo "pr-stack: now: auto-merge is off on ${off[*]:-none}, still armed on $(printf '#%s ' "${armed[@]:$i}")${kept[*]:+ ${kept[*]}}," >&2
      echo "pr-stack: and no stack was made or changed. Run this again." >&2
      exit 1
    fi
    off+=("#$pr")
  done

  now="auto-merge is off on all of them"
  [ "${#kept[@]}" = 0 ] || now="the bot's auto-merge is off; it is left on ${kept[*]}"
  new=("${@:k+1}")
  for pr in "${new[@]}"; do fields+=(-F "pull_requests[]=$pr"); done
  # GitHub's answer to a POST is the stack. Anything else leaves open what happened, and a second run finds out.
  path="$BASE/stacks${stack:+/$stack/add}"
  n="$stack"
  if [ -z "$stack" ] || [ "${#new[@]}" -gt 0 ]; then
    if ! out="$(write_gh api "${API[@]}" -X POST "$path" "${fields[@]}")" || ! shaped '(.number | type) == "number"' "$out"; then
      echo "pr-stack: GitHub did not confirm it; run this again. $(why)" >&2
      echo "pr-stack: now: $now." >&2
      exit 1
    fi
    n="$(jq -r .number <<<"$out")"
  fi
  print_stack "$n" "${rows[@]}"
}

# shellcheck disable=SC2016 # a jq program
VERDICT='
  def passes: if has("context") then .state == "SUCCESS" else .conclusion | IN("SUCCESS", "NEUTRAL", "SKIPPED") end;
  def running: if has("context") then .state | IN("PENDING", "EXPECTED") else .status != "COMPLETED" end;
  def named: .name // .context // "" | clean;
  if .state != "OPEN" then "  #\($n) \(.state | ascii_downcase): \(.title | clean)" else
    # The newest run of each check counts. One that has not ended is the newest, and may have no time yet.
    ([(.statusCheckRollup // []) | group_by([.workflowName // "", .name // .context])[]
      | max_by([(.status // "COMPLETED") != "COMPLETED", .startedAt // ""])]) as $c
    | ([$c[] | select((running or passes) | not) | named] | unique) as $failed
    | ($required - [$c[] | .name // .context]) as $missing
    | "  #\($n) open "
      + ({APPROVED: "approved", CHANGES_REQUESTED: "changes requested", REVIEW_REQUIRED: "review required"}[.reviewDecision // ""] // "no review asked")
      + ", "
      + (if ($failed | length) > 0 then "checks failed: " + ($failed | join(", "))
         elif any($c[]; running) then "checks running"
         elif ($missing | length) > 0 then "required checks not reported: " + ($missing | map(clean) | join(", "))
         elif ($c | length) == 0 then "no checks"
         else "checks passed" end)
      + (if $lacks == null then ", cannot tell whether it needs a rebase" elif $lacks > 0 then ", needs a rebase onto " + (.baseRefName | clean) else "" end)
      + ": " + (.title | clean)
  end'

status() {
  local json list n pr view base rules required lacks bad=0
  [ $# -le 1 ] || usage
  if [ $# = 1 ]; then
    [[ "$1" =~ ^[0-9]+$ ]] || usage
    json="$(read_gh api "${API[@]}" "$BASE/stacks/$1")" || die "cannot read stack $1 of $repo: $(why)"
    shaped "$IS_STACK" "$json" || die "cannot read stack $1 of $repo: GitHub's answer is not a stack"
    list="[$json]"
  else
    json="$(read_gh api "${API[@]}" --paginate "$BASE/stacks?per_page=100")" || die "cannot read the stacks of $repo: $(why)"
    list="$(jq -cs 'if length > 0 and all(.[]; type == "array") then add else error("") end
      | map(if (.open | type) == "boolean" then select(.open) else error("") end)' <<<"$json" 2>/dev/null)" \
      || die "cannot read the stacks of $repo: GitHub's answer is not a list of stacks"
    shaped "all(.[]; $IS_STACK)" "$list" || die "cannot read the stacks of $repo: GitHub's answer is not a list of stacks"
    [ "$list" != "[]" ] || { echo "no open stack in $repo"; return; }
  fi
  for n in $(jq -r '.[].number' <<<"$list"); do
    # What GitHub requires of a stack is what its base requires: a required check that has not reported is not in a
    # pull request's list of checks.
    base="$(jq -r --argjson n "$n" '.[] | select(.number == $n) | .base.ref' <<<"$list")"
    rules="$(read_gh api "${API[@]}" "$BASE/rules/branches/$base?per_page=100")" || die "cannot read the rules of $(clean "$base"): $(why)"
    required="$(jq -c '[.[] | select(.type == "required_status_checks") | .parameters.required_status_checks[].context]' \
      <<<"$rules" 2>/dev/null)" || die "cannot read the rules of $(clean "$base"): GitHub's answer is not a list of rules"
    echo "stack $n of $repo, bottom to top:"
    for pr in $(jq -r --argjson n "$n" '.[] | select(.number == $n) | .pull_requests[].number' <<<"$list"); do
      view="$(read_gh pr view "$pr" --repo "$ORG/$repo" --json title,state,reviewDecision,statusCheckRollup,baseRefName,headRefName)" \
        || die "cannot read #$pr: $(why)"
      shaped 'all(.state, .title, .baseRefName, .headRefName; type == "string")' "$view" || die "cannot read #$pr: GitHub's answer is not a pull request"
      # Behind the stack's own base is fine: the merge of the stack takes care of it.
      lacks=0
      if [ "$(jq -r .state <<<"$view")" = OPEN ] && [ "$(jq -r .baseRefName <<<"$view")" != "$base" ]; then
        lacks="$(behind "$pr" "$(jq -r .baseRefName <<<"$view")" "$(jq -r .headRefName <<<"$view")")" || { lacks=null; bad=2; }
      fi
      jq -r --arg n "$pr" --argjson lacks "$lacks" --argjson required "$required" "$CLEAN$VERDICT" <<<"$view"
    done
  done
  return "$bad"
}

case "$cmd" in
  check) [ $# = 0 ] || usage; check_on; echo "$line"; exit "$on" ;;
  link) link "$@" ;;
  status) status "$@" ;;
  *) usage ;;
esac
