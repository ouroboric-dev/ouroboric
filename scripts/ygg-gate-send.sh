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
# Then one line is appended to LOG (default: gate-decisions.jsonl in the folder above the work folder of the run,
# the project folder's parent's parent): the time, the run, the gate, the action, `"answered_by": "agent"`, the answers
# with their sources and the code of the stop, so a person reviews every delegated answer in one place. Then
# `ygg run approve|reject` is started detached (setsid) through ygg-engine.sh: the node after a gate runs inside that
# command, so it must not depend on the caller's time limit. The credentials file (ygg_home/factory.env) is optional: when it is there it is
# loaded in the subshell of that command only and never printed (one that does not load: exit 2, nothing sent). A
# detached ygg has no terminal, so a secret tool that the config names as a credential's command must be unlocked.
# Its output is in the work folder (the project folder's parent): gate-send-GATE-TIME-PID.txt, beside the file given to
# ygg and, once it ended, gate-send-GATE-TIME-PID.exit with its exit code.
# ygg refuses an answer (exit code 2) before it does anything with it, as when something that the stop showed changed. So
# the script waits for ygg to end, at most YGG_SEND_SETTLE seconds (10): on a refusal it prints the last lines of the
# output, with no code of a stop and no value of a secret in the environment, appends a line to LOG with them as
# "refused", and exits 2. An answer that is taken goes on after the script ended, in a process group of its own.
# --wait SECONDS waits for that command to end (the run is then at its next stop, or done), at most SECONDS, then prints
# the `ygg view status` lines of the run.
# YGG_CMD names ygg (default `ygg`), YGG_ENGINE_SH the engine script (default ygg-engine.sh beside this one); --folder
# is passed to ygg-engine.sh. Exit 0 sent, 1 an answer is not grounded, 2 a refusal (usage, no project, no run, another
# stop, or ygg's own) or an outcome that is not known.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=yggdrasil-scripts.sh
. "$HERE/yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-home.sh"
engine_sh="${YGG_ENGINE_SH:-$YGG_SCRIPTS/ygg-engine.sh}"
usage() { echo "usage: ygg-gate-send.sh [--project DIR] [--root DIR] [--ids IDS] [--seen CODE] [--folder DIR] [--log FILE] [--wait SECONDS] approve|reject RUN GATE (DECISIONS.json | --note TEXT | --reason TEXT [--overrule IDS] --cite FILE --quote TEXT)" >&2; exit 2; }
die() { echo "ygg-gate-send: $*" >&2; exit "${2:-2}"; }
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
settle="${YGG_SEND_SETTLE:-10}"
case "$settle" in *[!0-9]*) die "YGG_SEND_SETTLE is a number of seconds, not '$settle'" ;; esac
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

# the log: one line a delegated answer
[ -n "$log" ] || log="$(dirname "$work")/gate-decisions.jsonl"
python3 -I -c '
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
open(sys.argv[5], "a").write(json.dumps(line) + "\n")' "$cited" "$run" "$gate" "$action" "$log" "$seen"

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
# Runs ygg, then leaves its exit code in a file, for a script that may have ended by then. After a refusal the file has
# the last lines of the output too. They are cleaned here, where the values of the credentials file are known.
runner='
import os, re, subprocess, sys
end = sys.argv[1]
try:
    rc = subprocess.call(sys.argv[2:])
except OSError as e:
    print(e, file=sys.stderr, flush=True)
    rc = 2
why = ""
if rc == 2:
    with open(re.sub("[.]exit$", ".txt", end), encoding="utf-8", errors="replace") as f:
        why = "\n".join([line.rstrip() for line in f if line.strip()][-5:])
    name = re.compile("TOKEN|KEY|SECRET|PASSWORD|CREDENTIAL", re.I)
    for v in sorted((v for k, v in os.environ.items() if name.search(k) and len(v) >= 8), key=len, reverse=True):
        why = why.replace(v, "[REDACTED]")
    why = re.sub(r"(?<![\w-])[0-9a-f]{8}(?![\w-])", "<code>", why)
with open(end + ".part", "w", encoding="utf-8") as f:
    f.write("%d\n%s\n" % (rc, why))
os.rename(end + ".part", end)'
SECONDS=0
# shellcheck disable=SC2086 # YGG_CMD may be several words
pid="$( (
  # shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
  YGG_LOAD_ENV_FILE="$fenv" . "$YGG_SCRIPTS/lib/load-env.sh" || exit 2
  setsid nohup python3 -I -c "$runner" "$ended" "${eng[@]}" -- ${YGG_CMD:-ygg} "${args[@]}" >"$out" 2>&1 &
  echo $!
) )" || die "not sent: the credentials file $fenv could not be loaded"
# SECONDS since the start: waits until ygg ended, at most so long, and ends the script when the answer was not taken.
settled() {
  local why gone=0
  while [ ! -f "$ended" ] && kill -0 "$pid" 2>/dev/null && [ "$SECONDS" -lt "$1" ]; do sleep 0.2; done
  kill -0 "$pid" 2>/dev/null || gone=1 # asked first: the file of a process that is gone is there or never comes
  if [ ! -f "$ended" ]; then
    [ "$gone" -eq 0 ] || die "ygg ended and left no exit code, so whether run $run took the answer is not known; $again"
    return 0
  fi
  [ "$(head -n 1 "$ended")" = 2 ] || return 0
  why="$(tail -n +2 "$ended")"
  python3 -I -c '
import json, sys, datetime
line = {"time": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "run": sys.argv[2],
        "gate": sys.argv[3], "action": sys.argv[4], "refused": sys.argv[1]}
if sys.argv[6]:
    line["seen"] = sys.argv[6]
open(sys.argv[5], "a").write(json.dumps(line) + "\n")' "$why" "$run" "$gate" "$action" "$log" "$seen"
  echo "ygg-gate-send: ygg refused the answer, so run $run did not take it (logged in $log):" >&2
  printf '%s\n' "$why" >&2
  die "do not send it again while that is so. When something changed since the stop, or an older ygg made it, a person decides, and runs: ygg run resume $run"
}
settled "$settle"
echo "ygg-gate-send: sent ygg run $action of $run at $gate (process group $pid); output in $out; logged in $log"
if [ "$wait" -gt 0 ]; then
  settled "$wait"
  # shellcheck disable=SC2086
  ${YGG_CMD:-ygg} view status --project "$at" "$run" 2>&1 | grep -E '^(status|waiting|now|usage):' || true
fi
