#!/usr/bin/env bash
# Send an agent's answer to the gate a run stopped at: checked, logged, then sent detached in the engine's environment.
#   ygg-gate-send.sh [--project DIR] [--root DIR] [--ids q1,q2] [--seen CODE] [--folder DIR] [--log FILE] [--wait SECONDS]
#                    approve|reject RUN GATE (DECISIONS.json | --note TEXT | --reason TEXT [--overrule F1,F2]
#                                             --cite FILE --quote TEXT)
# DECISIONS.json is a cited decisions file (ygg-gate-check.py): each answer quotes an accepted artifact. A note or a
# reason is the single answer "ruling", which needs --cite and --quote of its own. Nothing is sent when the check
# fails (exit 1, the findings on standard error): an answer with no quote, a quote that is not in its file, a
# `needs-human` answer, or, with --ids, a question of the gate that no answer names. --root is where the cited files
# are read from (default: the current folder). The file of a rejection may hold a "reason" with its "reason-source";
# an approval with such a file is refused (exit 2).
# The run is found by `ygg view status`: its `folder:` line names the run's records, in the project or in the copy of it
# that the run works in, and the answer is sent to the run in that folder. Its `project:` line names the project folder,
# which decides where the output and the log go. --project names the project or the copy; without it ygg finds the run by
# its id. When ygg prints no `folder:` line, the run is looked for in DIR (default: the current folder), which is then the
# project folder. When `ygg view status` fails, nothing is sent (exit 2, with its reason).
# An answer is for one stop, named by the code that ygg-gate-pack.py printed with it: "seen" in DECISIONS.json, or
# --seen CODE with a note or a reason. That code goes to ygg, as --seen. When the run waits at a stop with another code,
# or the stop has a code and the answer none, nothing is sent (exit 2): the pack must be read again, and a new answer
# made. When ygg prints no code, an answer has none and is sent without it.
# Then the answer is appended to LOG (default: gate-decisions.jsonl in the folder above the work folder of the run, the
# project folder's parent's parent): the time, the run, the gate, the action, `"answered_by": "agent"`, the answers with
# their sources and the code of the stop, so a person reviews every delegated answer in one place. When ygg ended, a
# line with the run, the gate, the code and its exit code follows ("exit": N).
# `ygg run approve|reject` is started detached (setsid) through ygg-engine.sh: the node after a gate runs inside that
# command, so it must not depend on the caller's time limit. The credentials file (ygg_home/factory.env) is optional. It
# is loaded only in the process that becomes ygg, and never printed; exit code 99 says that it could not be loaded, and
# ygg was not started. That process has no terminal, so a secret tool that the file or the config names must be unlocked.
# In the work folder (the project folder's parent), gate-send-GATE-TIME-PID.txt has the output, and .exit the exit code.
# The script then asks `ygg view status` whether the run still waits at the answer's code, and says whether the run took
# the answer. With a ygg that prints no code, the run took it when it is no longer stopped, else ygg's exit code decides.
# It looks for YGG_SEND_SETTLE seconds (60) from the start of ygg, or for SECONDS of --wait when that is more, and gives
# the credentials file YGG_SEND_LOAD seconds (300) before that. --wait SECONDS also waits for ygg to end (the run is
# then at its next stop, or done), and prints the `ygg view status` lines of the run.
# YGG_CMD names ygg (default `ygg`), YGG_ENGINE_SH the engine script (default ygg-engine.sh beside this one); --folder
# is passed to ygg-engine.sh. Exit 0 the run took the answer, 1 an answer is not grounded, 2 not sent or not taken, 3
# handed to ygg, but not known to be taken.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=yggdrasil-scripts.sh
. "$HERE/yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-home.sh"
engine_sh="${YGG_ENGINE_SH:-$YGG_SCRIPTS/ygg-engine.sh}"
usage() { echo "usage: ygg-gate-send.sh [--project DIR] [--root DIR] [--ids IDS] [--seen CODE] [--folder DIR] [--log FILE] [--wait SECONDS] approve|reject RUN GATE (DECISIONS.json | --note TEXT | --reason TEXT [--overrule IDS] --cite FILE --quote TEXT)" >&2; exit 2; }
die() { echo "ygg-gate-send: $1" >&2; exit "${2:-2}"; }
project="" root=. ids='' folder='' log='' wait=0 note='' reason='' overrule='' cite='' quote='' seen=''
pos=()
while [ $# -gt 0 ]; do
  case "$1" in
    --project) [ $# -ge 2 ] || usage; project="$2"; shift 2 ;;
    --root) [ $# -ge 2 ] || usage; root="$2"; shift 2 ;;
    --ids) [ $# -ge 2 ] || usage; ids="$2"; shift 2 ;;
    --seen) [ $# -ge 2 ] || usage; seen="$2"; shift 2 ;;
    --folder) [ $# -ge 2 ] || usage; folder="$2"; shift 2 ;;
    --log) [ $# -ge 2 ] || usage; log="$2"; shift 2 ;;
    --wait) [ $# -ge 2 ] || usage; wait="$2"; shift 2 ;;
    --note) [ $# -ge 2 ] || usage; note="$2"; shift 2 ;;
    --reason) [ $# -ge 2 ] || usage; reason="$2"; shift 2 ;;
    --overrule) [ $# -ge 2 ] || usage; overrule="$2"; shift 2 ;;
    --cite) [ $# -ge 2 ] || usage; cite="$2"; shift 2 ;;
    --quote) [ $# -ge 2 ] || usage; quote="$2"; shift 2 ;;
    -*) usage ;;
    *) pos+=("$1"); shift ;;
  esac
done
[ "${#pos[@]}" -ge 3 ] && [ "${#pos[@]}" -le 4 ] || usage
action="${pos[0]}" run="${pos[1]}" gate="${pos[2]}" decisions="${pos[3]:-}"
case "$action" in approve | reject) ;; *) usage ;; esac
case "$wait" in '' | *[!0-9]*) usage ;; esac
limit="${YGG_SEND_SETTLE:-60}" load_limit="${YGG_SEND_LOAD:-300}" # a credential's command has five minutes
case "$limit$load_limit" in *[!0-9]*) die "YGG_SEND_SETTLE and YGG_SEND_LOAD are numbers of seconds, not '$limit' and '$load_limit'" ;; esac
[ "$wait" -le "$limit" ] || limit="$wait"
named=()
if [ -n "$project" ]; then
  [ -d "$project" ] || die "no project folder $project"
  named=(--project "$(cd "$project" && pwd)")
fi
project="$(cd "${project:-.}" && pwd)"
# shellcheck disable=SC2086 # YGG_CMD may be several words
said="$(${YGG_CMD:-ygg} view status ${named[@]+"${named[@]}"} "$run" 2>&1)" || die "ygg view status refused run $run: $said"
line_of() { sed -n "s/^$1: *//p" <<<"$said" | head -n 1; } # NAME: the text of the first line of that name
records="$(line_of folder)" at="$project" # at: the folder that holds the run's records, in .factory/runs
if [ -n "$records" ]; then
  project="$(line_of project)"
  [ -d "$records" ] || die "the folder of run $run, $records, is not there"
  at="${records%/.factory/runs/"$run"}"
  [ "$at" != "$records" ] || die "$records is not a folder of the records of run $run"
  [ -d "$project" ] || die "the project of run $run, $project, is not there"
elif [ ! -d "$project/.factory/runs/$run" ] || [ -e "$(dirname "$project")/copy.json" ]; then
  die "no run $run in $project"
fi
[ -z "$overrule" ] || [ "$action" = reject ] || usage
text="$note$reason"
if [ -n "$decisions" ]; then
  [ -z "$text" ] || usage
elif [ -z "$text" ]; then
  usage
fi
work="$(dirname "$project")"
stamp="$(date -u +%Y%m%dT%H%M%SZ)-$$" # a name of its own for each send, also for two in one second
out="$work/gate-send-$gate-$stamp.txt"
stripped="$work/gate-send-$gate-$stamp.decisions.json"
ended="$work/gate-send-$gate-$stamp.exit"
cited="$decisions"
if [ -z "$decisions" ]; then
  [ -n "$cite" ] && [ -n "$quote" ] || die "a $([ -n "$note" ] && echo note || echo reason) needs --cite FILE and --quote TEXT: an answer quotes an accepted artifact, or a person answers" 1
  cited="$work/gate-send-$gate-$stamp.cited.json"
  python3 -I -c 'import json,sys; json.dump({"decisions":[{"id":"ruling","text":sys.argv[1],"source":{"file":sys.argv[2],"quote":sys.argv[3]}}]}, open(sys.argv[4],"w"))' "$text" "$cite" "$quote" "$cited"
fi
chk=(python3 -I "$HERE/ygg-gate-check.py" --root "$root" --strip "$stripped")
[ -z "$ids" ] || chk+=(--ids "$ids")
if [ "$action" = approve ] && python3 -I -c 'import json,sys; sys.exit(0 if "reason" in json.load(open(sys.argv[1])) else 1)' "$cited" 2>/dev/null; then
  die "$cited holds a reason: only a rejection takes one"
fi
unwrite() { rm -f -- "$stripped"; [ "$cited" = "$decisions" ] || rm -f -- "$cited"; }
"${chk[@]}" "$cited" || { unwrite; exit 1; }

# The code of the stop. The one that is sent is the one that came with the answer; the one of the run's stop is only
# compared with it, and never printed: an answer to an earlier stop must not pass because its sender looked it up here.
not_this_stop() { unwrite; die "$*"; }
in_file="$(python3 -I -c '
import json, sys
s = json.load(open(sys.argv[1])).get("seen") or ""
print(s if isinstance(s, str) else json.dumps(s))' "$cited")" || not_this_stop "$cited cannot be read"
[ -z "$seen" ] || [ -z "$in_file" ] || [ "$seen" = "$in_file" ] || not_this_stop "--seen and the \"seen\" of $decisions are two codes: an answer is for one stop"
seen="${seen:-$in_file}" stop="$(line_of seen)"
pack="$HERE/ygg-gate-pack.py"
again="read the stop with $pack and start again: it may be a stop for a person"
if [ "$seen" != "$stop" ]; then
  [ -n "$stop" ] || not_this_stop "the answer has the code of a stop, and ygg prints none for run $run: it was not sent; $again"
  [ -n "$seen" ] || not_this_stop "the stop of run $run has a code and the answer has none (\"seen\" in the file, or --seen): it was not sent; $again"
  not_this_stop "the answer is for another stop than the one that run $run waits at: it was not sent; $again"
fi

# the log: one line a delegated answer; about is what the line at the end of ygg repeats of it
[ -n "$log" ] || log="$(dirname "$work")/gate-decisions.jsonl"
about="$(python3 -I -c '
import json, sys, datetime
f = json.load(open(sys.argv[1]))
d = f["decisions"]
line = {"time": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "run": sys.argv[2],
        "gate": sys.argv[3], "action": sys.argv[4], "answered_by": "agent",
        "answers": [{"id": e["id"], "text": e["text"], "source": e["source"]} for e in d]}
if "reason" in f:
    line["reason"] = {"text": f["reason"], "source": f["reason-source"]}
if sys.argv[6]:
    line["seen"] = sys.argv[6]
open(sys.argv[5], "a").write(json.dumps(line) + "\n")
print(json.dumps({k: line[k] for k in ("run", "gate", "seen") if k in line}))' "$cited" "$run" "$gate" "$action" "$log" "$seen")"

args=(run "$action" --project "$at" "$run" "$gate")
[ -z "$seen" ] || args+=(--seen "$seen")
if [ -n "$decisions" ]; then args+=(--decisions "$stripped")
elif [ "$action" = approve ]; then args+=(--note "$text")
else args+=(--reason "$text"); [ -z "$overrule" ] || args+=(--overrule "$overrule")
fi
fenv="$(ygg_home)/factory.env"
[ -f "$fenv" ] || echo "ygg-gate-send: no credentials file at $fenv: sent without it (a session takes its credential from the config's command or this shell's environment)" >&2
eng=("$engine_sh" run)
[ -z "$folder" ] || eng+=(--folder "$folder")
# Starts the rest of its arguments, passes a TERM on, and keeps the exit code: in the log, then in the file .exit.
runner='
import datetime, json, os, signal, subprocess, sys
end, log, line = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])
ygg = subprocess.Popen(sys.argv[4:])
signal.signal(signal.SIGTERM, lambda *_: ygg.send_signal(signal.SIGTERM))
rc = ygg.wait()
rc = rc if rc >= 0 else 128 - rc
line.update(time=datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), exit=rc)
if rc == 99:
    line["error"] = "the credentials file could not be loaded"
try:
    with open(log, "a") as f:
        f.write(json.dumps(line) + "\n")
finally:
    with open(end + ".part", "w") as f:
        f.write("%d\n" % rc)
    os.rename(end + ".part", end)'
# shellcheck disable=SC2016 # expanded by the shells they start
load='trap "exit 99" EXIT; YGG_LOAD_ENV_FILE="$1" . "$2" || exit 99; trap - EXIT; shift 2; exec "$@"' mark="ygg-gate-send: ygg starts" begin='echo "$0"; exec "$@"'
# shellcheck disable=SC2086 # YGG_CMD may be several words
setsid nohup python3 -I -c "$runner" "$ended" "$log" "$about" bash -c "$load" _ "$fenv" "$YGG_SCRIPTS/lib/load-env.sh" \
  "${eng[@]}" -- bash -c "$begin" "$mark" ${YGG_CMD:-ygg} "${args[@]}" </dev/null >"$out" 2>&1 &
pid=$!
echo "ygg-gate-send: handed to ygg run $action of $run at $gate (process $pid); output in $out; logged in $log"

# What became of the answer is read from the run: a crash ends with exit code 2 as a refusal does.
rc="" begun="" other="" since=$SECONDS
look() { # rc: ygg's exit code; where: here (the run waits at the answer's code), gone (or is no longer stopped), unknown,
  # or none (it is stopped, and ygg prints no code)
  kill -0 "$pid" 2>/dev/null || rc=lost
  [ ! -f "$ended" ] || rc="$(cat "$ended")" # read before the run, so that what the run says after it is final
  # shellcheck disable=SC2086
  if ! said="$(${YGG_CMD:-ygg} view status --project "$at" "$run" 2>/dev/null)"; then where=unknown
  elif [ -z "$seen" ] && [ "$(line_of status)" = stopped ]; then where=none
  elif [ -n "$seen" ] && [ "$(line_of seen)" = "$seen" ]; then where=here
  else where=gone; fi
  if [ -z "$begun" ] && grep -q -x -F "$mark" "$out"; then begun=1 since=$SECONDS; fi
  [ -n "$begun" ] || [ "$where" != gone ] || other=1 # ygg did not start yet: another answer was taken
}
not_taken() {
  local why
  why="$(LC_ALL=C sed -n -E '/^ygg(-engine)?: /{:a; s/(^|[^[:alnum:]_-])[0-9a-f]{8}($|[^[:alnum:]_-])/\1<code>\2/; ta; p}' "$out" | tail -n 1)"
  [ "$rc" != 99 ] || why="the credentials file $fenv could not be loaded"
  die "run $run did not take the answer: ${why:-see $out}
Do not send it again while that is so. When something changed since the stop, or an older ygg made it, a person decides, and runs: ygg run resume $run"
}
taken=""
while look; do
  case "$rc:$where:$begun:$other" in
    [0-9]*:*::* | [0-9]*:here:* | 2:none:*) not_taken ;;
    2:gone:*) die "ygg ended with exit code 2, and run $run no longer waits at the stop of the answer; $again" ;;
    *:gone:1: | [0-9]*:none:*) taken=1; break ;;
    [0-9l]*) break ;;
  esac
  [ $((SECONDS - since)) -lt $((begun ? limit : load_limit)) ] || break
  for _ in 1 2 3 4 5; do [ -f "$ended" ] || sleep 0.2; done
done
[ -z "$taken" ] || echo "ygg-gate-send: run $run took the answer"
if [ "$wait" -gt 0 ]; then
  while [ ! -f "$ended" ] && kill -0 "$pid" 2>/dev/null && [ $((SECONDS - since)) -lt "$wait" ]; do sleep 1; done
  # shellcheck disable=SC2086
  ${YGG_CMD:-ygg} view status --project "$at" "$run" 2>&1 | grep -E '^(status|waiting|now|usage):' || true
fi
[ -n "$taken" ] || die "handed to ygg, but not known to be taken: look at $ended (ygg's exit code, once it ended) and at \`ygg view status $run\`, and do not report it as answered until then" 3
