#!/usr/bin/env bash
# Set up a proof run (v0-T290): the `software` graph on the real client-gallery-lite, with the realms, the roles the
# operator names (planner, designer, implementer, reviewer, retrospective) and caps the operator sets. Every proof run is set up
# the same way, so that `ygg view metrics --compare` compares two factories and not two setups. IT WILL COST MONEY (without
# --dry-run): the script makes the project and the config, runs the factory (the run grades itself, and its retro
# follows) and prints the evidence.
#   ygg-proof-run.sh --name NAME [--mode key-points|unattended|step-by-step] [--planner AGENT:MODEL] [--designer AGENT:MODEL]
#                    [--implementer AGENT:MODEL] [--reviewer AGENT:MODEL]
#                    [--retro-agent AGENT] [--retro-model MODEL]
#                    [--serve WHERE] [--reviewer-reasoning low|medium|high|off] [--escalation-stop]
#                    [--run-turns N] [--run-tokens N] [--run-usd N]
#                    [--day-turns N] [--day-tokens N] [--day-usd N] [--baseline RUN_ID] [--dry-run] [--build]
#                    [--folder DIR] [--env FILE] [--tasks DIR] [--suites DIR] [--yggdrasil DIR] [--wall TIME] [--clip] [--any-ygg]
#   ygg-proof-run.sh --continue RUN_ID (--approve GATE [--note TEXT | --decisions FILE] |
#                    --reject GATE (--reason TEXT | --decisions FILE) | --resume | --retry TASK [--reason TEXT])
#                    [--baseline RUN_ID] [--dry-run] [--folder DIR] [--env FILE] [--wall TIME] [--clip] [--any-ygg]
# AGENT is claude-code, opencode or pi, and MODEL is the name that the endpoints of the config give the model: it says
# nothing of the place, which --serve says. It has only A-Za-z0-9._- because it goes into a YAML line. Defaults:
# key-points; planner and implementer claude-code:sonnet; reviewer opencode:qwen3.8-27b with --reviewer-reasoning medium
# (the reviewer role's reasoning effort: a Qwen reviewer at the default high stalled a whole session in the rehearsal; the
# line is written for every agent, and ygg says what the endpoint gets of it); the retrospective role claude-code:opus (--retro-agent and
# --retro-model; the role that writes the run's retrospective); a run 1,500 turns, 12,000,000 tokens, $5; a day 2,000
# turns, 24,000,000 tokens, $10; --wall 8h; DIR $HOME/ygg-it; FILE factory.env in $YGG_HOME (~/.ygg);
# --tasks ../mimir; --suites $HOME/ygg-it/hidden-suites; --yggdrasil the umbrella beside this repo.
# --serve WHERE says which of your own endpoints serve the run: names of the endpoints in your DIR/factory.yaml, with commas
# between, or a run file that names them (an argument with a / or that ends in .yaml or .yml; a relative path is made
# absolute). It goes to `ygg run --serve`. The `endpoints` block of DIR/factory.yaml then takes the place of the example's,
# which has claude, and openrouter with the default reviewer's model. Nothing else of your config is taken, and no comment
# line. A DIR/factory.yaml that is in a git repository, or that a link in one leads to, is refused before anything is made,
# as ygg refuses it (yggdrasil's lib/ygg-endpoints.sh). THE BLOCK IS KEPT, with your addresses and commands, in
# DIR/proof-NAME-TIME/factory.yaml, since --continue and the report read it there: the file has mode 600, and is removed
# when the run can't start with it, and at the end of a dry run. The example's `privacy: strict` wants `private: true` of a server of your own. The usd
# caps are written whoever serves: an endpoint that bills nothing counts nothing towards them.
# --escalation-stop writes the line `gates: { escalation: stop }` into factory.yaml: the run then stops at a task's
# loop that gave up (exit 3) and waits for an approval or a rejection. It is for an unattended run that a person
# watches: without the line an unattended run gives the task up and goes on (exit 5 at the end), and a run of another
# mode stops there anyway. The plan says so. Without the flag the config has no gates line, as before.
# --design DIR (needed for a new run) is the design input the software graph takes: a company's identity folder.
# The task is client-gallery-lite (YGG_PROOF_TASK names another, for tests); its suite is the `suite` key of its
# task.toml.
# In order, it
#   1. checks the flags (exit 2 on the first bad one), the engine (ygg-engine.sh; YGG_ENGINE_CHECK=0 skips it)
#      and the tools (git, python3, timeout, sha256sum);
#   2. checks the task: task.toml and instruction.md, and that the SHA-256 of instruction.md is the brief_sha256
#      of task.toml. A changed brief is another task: a proof run uses the frozen one;
#   3. checks the suites folder with `test -d SUITES/TASK/SUITE` and nothing more: it is never listed, read or
#      searched, and neither it nor the tasks folder is inside the other or inside the project;
#   4. says when there is no credentials file. FILE is optional: without it ygg takes each credential from this shell's
#      environment (the config the script writes names no command for one, but a block of yours, with --serve, can);
#   5. makes DIR/proof-NAME-TIME/project (a git repository, umbrella.yaml with root: true) and
#      DIR/proof-NAME-TIME/factory.yaml, filled from scripts/testdata/proof/factory.proof.example.yaml
#      (private, with --serve).
#      Then, with --build, it runs `ygg sandbox build --all --config C`, before doctor, which refuses a config whose
#      gateway image is missing. The build has no credentials file; its output goes the way of the run's (step 7), and a
#      build that fails stops the script (exit 2);
#   6. runs `ygg doctor` on that config, with FILE loaded in that subshell as for the run, and prints the plan: what would
#      run. A config that doctor refuses, a credential that it says is not set, or a FILE that does not load stops the
#      script (exit 2) before anything is spent. With --serve, a credential that is not set is left to `ygg run`: it alone
#      knows which endpoints the steps use, and it refuses before its first session. A dry run does not load FILE, so with
#      a FILE it does not judge what is not set. A dry run builds nothing: with --build it prints the build that the run would start with, and an image
#      that is missing until then is not a fault;
# --dry-run asks `ygg run --dry-run` who does each step and where, and stops there with exit 0 (2 when ygg refuses the
# place). It starts no session, but `ygg doctor` of step 6 asks each endpoint of the config that the roles can use for its
# list of models: with --serve, your own server too. Without --dry-run (v0-T291) the script then
#   7. runs `ygg run --project P --config C --graph software --brief <task>/instruction.md --mode M` under `timeout --signal=INT --kill-after=2m WALL`, with the credentials
#      file, when it is there, loaded in that subshell only (never exported by this shell, never in an argument), its
#      output (credential values removed) shown as it comes and kept in DIR/proof-NAME-TIME/run.txt. A Ctrl-C, a
#      closed terminal (HUP)
#      or a TERM stops the run through timeout, once, and the script waits for it to end; after a hang-up what the
#      script still prints goes to DIR/proof-NAME-TIME/hangup.txt;
#   8. prints the exit code (0 done, 1 a node failed, 3 stopped, 4 paused, 5 done with tasks given up, 124 the wall
#      clock); after an abnormal end (any code but 0, 3, 4 and 5) runs `ygg doctor`, which names what the run
#      left in the engine, and prints the `ygg run clean` command that removes it; `ygg run grade` is not run
#      here, because the run grades itself; after any ending runs `ygg view metrics RUN`, with --baseline RUN_ID also `ygg view metrics --compare RUN_ID RUN` (printed as the CLI gives it: this script judges
#      nothing; each proof run has its own project, so the two run folders are linked into DIR/proof-NAME-TIME/compare
#      for it), `ygg run report RUN`, after a run that ended 0 or 5 also `ygg run record RUN` (it writes record.json and prints
#      its path), ygg-cost.sh on the ledger and ygg-evidence.sh. Everything goes through a filter that replaces the
#      credentials' exact values, and is added to DIR/proof-NAME-TIME/report.txt (--clip copies this report to the
#      clipboard). The filter knows the values of FILE and of this shell. It does not know a credential that comes from a
#      command in the config (one of your endpoints, with --serve): ygg holds that one, and only `ygg run report --redact`
#      hides it, in its own part of the report. report.txt and the clipboard have no host and no
#      address of an endpoint: its name stands there (ygg_endpoints_hide). run.txt and the terminal can have them;
#      After a run that ended 0 or 5 the script prints the path of record.json and a line for the operator to fill,
#      `ygg run score RUN --score N --well "..." --wrong "..."`. A stop, a pause or a failure prints neither: that run can
#      still go on;
#   9. for a run that stopped (3) or paused (4), ends with this script's command that continues it. A stopped or
#      paused run is not finished, so it has no grade yet. After a run that gave tasks up (5) it ends with this
#      script's --continue --retry command, which takes one up again. The exit code is the run's.
# --baseline RUN_ID names a run of an earlier proof run: exactly one DIR/proof-*/project/.factory/runs/RUN_ID must
# hold it, or the script refuses before it makes anything.
# --continue RUN_ID continues a run that stopped or paused, in the proof folder under DIR that holds it (the setup
# flags are refused: the run keeps its config). It runs `ygg doctor`, then `ygg run approve
# RUN_ID GATE --project P [--note TEXT]`, `ygg run reject RUN_ID GATE --reason TEXT --project P` or `ygg run resume RUN_ID
# --project P` as step 7 runs `ygg run` (the same timeout, the credentials in that subshell only, the filter, the
# output added to run.txt; --decisions FILE gives the gate's decisions as a file, in place of --note or --reason: the
# script refuses the pair, and a file that is missing, and passes the file as an absolute path, made from the caller's
# folder; a rejection may take a file and no reason; a rejection advances the run at once, so it starts sessions as an
# approval does; --retry TASK [--reason TEXT] takes up again a task the run gave up, in place of a resume: it runs
# `ygg run retry RUN_ID TASK [--reason TEXT] --project P`, for a run that ended with exit code 5 too; TASK is the id on a
# `blocked:` line of `ygg view status`; the reason is one line for the task's implementer and reviewers, and without it
# `ygg run retry` gets none, which it allows; a blank reason is refused), then
# steps 8 and 9, with the baseline the proof run recorded unless --baseline names another. The raw `ygg run approve`,
# `ygg run reject` and `ygg run resume` commands are printed too, as a fallback: they run without the wall clock, the filter
# or the report.
# --seen CODE goes with --approve and --reject, and on to ygg: the code of the stop that the answer is for. The commands of
# step 9 hold it, and `ygg view status` prints it. An answer with the code of another stop, or with none when the stop has
# one, is refused before anything starts. An older ygg prints no code: then no command holds one, and an answer needs none.
# The stale-binary guard: the ygg on PATH, or YGG_CMD when it is one executable file (a second ygg built beside the
# one on PATH: `ygg-build.sh --out FILE --beside-path`), must have build facts (BINARY.build.txt, written by
# scripts/ygg-build.sh) that name the HEAD of the umbrella's odin (--yggdrasil DIR/odin) and the binary's SHA-256.
# A ygg with no facts, or other ones, is refused before anything is made ("run scripts/ygg-build.sh"); --any-ygg
# skips the check and says so; a dry run prints the result and is not refused. A YGG_CMD of several words (or one
# that is no executable file) is used unchecked, and the script says so in one line.
# For tests and other machines: YGG_CMD (how ygg runs).
set -euo pipefail
shopt -u patsub_replacement 2>/dev/null || true
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=yggdrasil-scripts.sh
. "$HERE/yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-home.sh"
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/clipboard.sh"
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/ygg-build-facts.sh"
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-leaf.sh"
usage() {
  echo "usage: ygg-proof-run.sh --name NAME --design DIR [--mode MODE] [--planner|--designer|--implementer|--reviewer AGENT:MODEL] [--serve WHERE] [--retro-agent AGENT] [--retro-model MODEL] [--reviewer-reasoning low|medium|high|off] [--escalation-stop] [--run-turns|--run-tokens|--run-usd|--day-turns|--day-tokens|--day-usd N] [--baseline RUN_ID] [--dry-run] [--build] [--folder DIR] [--env FILE] [--tasks DIR] [--suites DIR] [--yggdrasil DIR] [--wall TIME] [--clip] [--any-ygg]" >&2
  echo "       WHERE: names of the endpoints in your DIR/factory.yaml, with commas between, or a run file" >&2
  echo "       ygg-proof-run.sh --continue RUN_ID (--approve GATE [--seen CODE] [--note TEXT | --decisions FILE] | --reject GATE [--seen CODE] (--reason TEXT | --decisions FILE) | --resume | --retry TASK [--reason TEXT])" >&2
  echo "                        [--baseline RUN_ID] [--dry-run] [--folder DIR] [--env FILE] [--wall TIME] [--clip] [--any-ygg]" >&2
  exit 2
}
fail() { echo "proof-run: $*" >&2; exit 2; }
[ -f "$YGG_SCRIPTS/lib/ygg-endpoints.sh" ] || fail "$YGG_SCRIPTS/lib/ygg-endpoints.sh is not there: update the checkout of yggdrasil"
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-endpoints.sh"
# Only the script's own files are private (the credentials' values never reach them, but they hold the run's output).
# Everything else (the project, its git repository and what ygg makes, which the sandboxes read) keeps the caller's
# umask, as in the smoke scripts: no umask is set for the whole script.
private() { (umask 077 && : >>"$1") && chmod 600 "$1"; } # FILE: made private; what it holds stays
# shellcheck disable=SC2329 # called by the traps and the parts that watched runs
put() { (umask 077 && printf '%s\n' "$2" >"$1"); }         # FILE TEXT: a small control file, private
serve="" name="" mode=key-points dry=0 build=0 clip=0 baseline="" wall=8h any_ygg=0 design="" escalation_stop=0
# --continue; setup_flags are the setup flags given (a continued run keeps its config)
cont="" gate_in="" reject_in="" seen="" seen_set=0 retry_in="" retry_set=0 reason="" reason_set=0 note="" note_set=0 resume=0 setup_flags=""
decisions="" decisions_set=0
designer="" planner=claude-code:sonnet implementer=claude-code:sonnet reviewer=opencode:qwen3.8-27b
reviewer_reasoning=medium retro_agent=claude-code retro_model=opus
run_turns=1500 run_tokens=12000000 run_usd=5 day_turns=2000 day_tokens=24000000 day_usd=10
dir="" envfile="" tasks="$HERE/../../mimir"
suites="" ygg_dir="$(ygg_default_umbrella "$YGG_SCRIPTS")"
while [ $# -gt 0 ]; do
  case "$1" in
    --name | --mode | --planner | --designer | --implementer | --reviewer | --serve | --reviewer-reasoning | --escalation-stop | --retro-* | --run-* | --day-* | --build | --design | --tasks | --suites | --yggdrasil) setup_flags+=" $1" ;;
  esac
  case "$1" in
    --dry-run) dry=1; shift ;;
    --any-ygg) any_ygg=1; shift ;;
    --build) build=1; shift ;;
    --resume) resume=1; shift ;;
    --continue) [ $# -ge 2 ] || usage; cont="$2"; shift 2 ;;
    --approve) [ $# -ge 2 ] || usage; gate_in="$2"; shift 2 ;;
    --reject) [ $# -ge 2 ] || usage; reject_in="$2"; shift 2 ;;
    --retry) [ $# -ge 2 ] || usage; retry_in="$2"; retry_set=1; shift 2 ;;
    --reason) [ $# -ge 2 ] || usage; reason="$2"; reason_set=1; shift 2 ;;
    --seen) [ $# -ge 2 ] || usage; seen="$2"; seen_set=1; shift 2 ;;
    --note) [ $# -ge 2 ] || usage; note="$2"; note_set=1; shift 2 ;;
    --decisions) [ $# -ge 2 ] || usage; decisions="$2"; decisions_set=1; shift 2 ;;
    --retro-agent) [ $# -ge 2 ] || usage; retro_agent="$2"; shift 2 ;;
    --retro-model) [ $# -ge 2 ] || usage; retro_model="$2"; shift 2 ;;
    --clip) clip=1; shift ;;
    --name) [ $# -ge 2 ] || usage; name="$2"; shift 2 ;;
    --design) [ $# -ge 2 ] || usage; design="$2"; shift 2 ;;
    --mode) [ $# -ge 2 ] || usage; mode="$2"; shift 2 ;;
    --planner) [ $# -ge 2 ] || usage; planner="$2"; shift 2 ;;
    --designer) [ $# -ge 2 ] || usage; designer="$2"; shift 2 ;;
    --implementer) [ $# -ge 2 ] || usage; implementer="$2"; shift 2 ;;
    --reviewer) [ $# -ge 2 ] || usage; reviewer="$2"; shift 2 ;;
    --serve) [ $# -ge 2 ] || usage; serve="$2"; [ -n "$serve" ] || usage; shift 2 ;;
    --escalation-stop) escalation_stop=1; shift ;;
    --reviewer-reasoning) [ $# -ge 2 ] || usage; reviewer_reasoning="$2"; shift 2 ;;
    --run-turns) [ $# -ge 2 ] || usage; run_turns="$2"; shift 2 ;;
    --run-tokens) [ $# -ge 2 ] || usage; run_tokens="$2"; shift 2 ;;
    --run-usd) [ $# -ge 2 ] || usage; run_usd="$2"; shift 2 ;;
    --day-turns) [ $# -ge 2 ] || usage; day_turns="$2"; shift 2 ;;
    --day-tokens) [ $# -ge 2 ] || usage; day_tokens="$2"; shift 2 ;;
    --day-usd) [ $# -ge 2 ] || usage; day_usd="$2"; shift 2 ;;
    --baseline) [ $# -ge 2 ] || usage; baseline="$2"; shift 2 ;;
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --env) [ $# -ge 2 ] || usage; envfile="$2"; shift 2 ;;
    --tasks) [ $# -ge 2 ] || usage; tasks="$2"; shift 2 ;;
    --suites) [ $# -ge 2 ] || usage; suites="$2"; shift 2 ;;
    --yggdrasil) [ $# -ge 2 ] || usage; ygg_dir="$2"; shift 2 ;;
    --wall) [ $# -ge 2 ] || usage; wall="$2"; shift 2 ;;
    *) usage ;;
  esac
done
dir="$(ygg_folder "$dir")" || exit 2
[ -n "$suites" ] || suites="$dir/hidden-suites"
[ -n "$envfile" ] || envfile="$(ygg_home)/factory.env" || exit 2

# 1. The flags.
run_id_re='^[A-Za-z0-9][A-Za-z0-9._-]*$' # a run id is a folder name: never . or ..
if [ -n "$cont" ]; then
  [[ $cont =~ $run_id_re ]] || fail "--continue '$cont' is not a run id"
  [ -z "$setup_flags" ] || fail "--continue keeps the config of the run's proof folder; it takes none of$setup_flags"
  actions=0
  [ -z "$gate_in" ] || actions=$((actions + 1))
  [ -z "$reject_in" ] || actions=$((actions + 1))
  [ "$resume" -eq 0 ] || actions=$((actions + 1))
  [ "$retry_set" -eq 0 ] || actions=$((actions + 1))
  if [ "$actions" -gt 1 ]; then fail "--continue takes --approve GATE, --reject GATE --reason TEXT, --resume or --retry TASK [--reason TEXT], only one"; fi
  if [ "$actions" -eq 0 ]; then fail "--continue takes --approve GATE, --reject GATE --reason TEXT, --resume or --retry TASK [--reason TEXT]"; fi
  if [ "$decisions_set" -eq 1 ] && [ -z "$gate_in" ] && [ -z "$reject_in" ]; then fail "--decisions goes with --approve or --reject"; fi
  if [ "$decisions_set" -eq 1 ] && { [ "$note_set" -eq 1 ] || [ "$reason_set" -eq 1 ]; }; then fail "--decisions replaces --note and --reason; give the file or the text, not both"; fi
  if [ -n "$gate_in" ] && ! [[ $gate_in =~ $run_id_re ]]; then fail "--approve '$gate_in' is not a gate name"; fi
  if [ -n "$reject_in" ] && ! [[ $reject_in =~ $run_id_re ]]; then fail "--reject '$reject_in' is not a gate name"; fi
  # A task id is the plan's slug, then -T and three digits; ygg says whether the run has it and gave it up.
  if [ "$retry_set" -eq 1 ] && ! [[ $retry_in =~ $run_id_re ]]; then fail "--retry '$retry_in' is not a task id (an id on a blocked: line of ygg view status, such as gallery-T003)"; fi
  if [ "$seen_set" -eq 1 ] && [ -z "$gate_in" ] && [ -z "$reject_in" ]; then fail "--seen goes with --approve or --reject"; fi
  if [ "$note_set" -eq 1 ] && [ -z "$gate_in" ]; then fail "--note goes with --approve"; fi
  if [ "$reason_set" -eq 1 ] && [ -z "$reject_in" ] && [ "$retry_set" -eq 0 ]; then fail "--reason goes with --reject or --retry"; fi
  if [ -n "$reject_in" ] && [ "$reason_set" -eq 0 ] && [ "$decisions_set" -eq 0 ]; then fail "--reject needs --reason TEXT or --decisions FILE: the reason goes to the agents"; fi
  if [ "$decisions_set" -eq 1 ]; then
    # The file is passed as an absolute path, made from the caller's folder: ygg runs from another one.
    [ -n "$decisions" ] || fail "--decisions is empty; it names a decisions file"
    [ -f "$decisions" ] || fail "--decisions $decisions: no such file"
    decisions_dir="$(cd -P -- "$(dirname -- "$decisions")" 2>/dev/null && pwd -P)" || fail "--decisions $decisions: no such file"
    decisions="$decisions_dir/$(basename -- "$decisions")"
  fi
  # U+2028, U+2029 and the C1 controls U+0080 to U+009F (odin refuses them) are matched as bytes, so the locale does not decide.
  sep_line=$'\xe2\x80\xa8' sep_para=$'\xe2\x80\xa9'
  c1_re=$'\xc2[\x80-\x9f]'
  if [[ $decisions == *[[:cntrl:]]* || $decisions == *"$sep_line"* || $decisions == *"$sep_para"* || $decisions =~ $c1_re ]]; then fail "--decisions has a control character (or U+2028, U+2029, a C1 control) in its path"; fi
  if [[ $note == *[[:cntrl:]]* || $note == *"$sep_line"* || $note == *"$sep_para"* || $note =~ $c1_re ]]; then fail "--note has a control character (or U+2028, U+2029, a C1 control); a note is one line of text"; fi
  if [[ $reason == *[[:cntrl:]]* || $reason == *"$sep_line"* || $reason == *"$sep_para"* || $reason =~ $c1_re ]]; then fail "--reason has a control character (or U+2028, U+2029, a C1 control); a reason is one line of text"; fi
  if [ "$reason_set" -eq 1 ] && [ "$retry_set" -eq 1 ] && [[ $reason =~ ^[[:space:]]*$ ]]; then fail "--reason is blank; say why the task is taken up again and what to do this time, or leave --reason out"; fi
  if [ "$reason_set" -eq 1 ] && [[ $reason =~ ^[[:space:]]*$ ]]; then fail "--reason is blank; say why the gate is rejected"; fi
else
  if [ -n "$gate_in" ] || [ -n "$reject_in" ] || [ "$resume" -eq 1 ] || [ "$retry_set" -eq 1 ] || [ "$note_set" -eq 1 ] || [ "$reason_set" -eq 1 ] || [ "$decisions_set" -eq 1 ] || [ "$seen_set" -eq 1 ]; then
    fail "--approve, --reject, --seen, --reason, --resume, --retry, --note and --decisions go with --continue RUN_ID"
  fi
  [ -n "$name" ] || fail "--name is needed: the run's name, such as baseline-1"
  [[ $name =~ ^[a-z0-9-]+$ ]] || fail "--name '$name' has characters outside a-z0-9-"
  case "$mode" in key-points | unattended | step-by-step) ;; *) fail "--mode is key-points, unattended or step-by-step, not '$mode'" ;; esac
  case "$reviewer_reasoning" in low | medium | high | off) ;; *) fail "--reviewer-reasoning is low, medium, high or off, not '$reviewer_reasoning'" ;; esac
  for pair in run-turns:"$run_turns" run-tokens:"$run_tokens" day-turns:"$day_turns" day-tokens:"$day_tokens"; do
    [[ ${pair#*:} =~ ^[1-9][0-9]*$ ]] || fail "--${pair%%:*} is a whole number above 0, not '${pair#*:}'"
  done
  for pair in run-usd:"$run_usd" day-usd:"$day_usd"; do
    [[ ${pair#*:} =~ ^[0-9]+(\.[0-9]+)?$ ]] || fail "--${pair%%:*} is a number of dollars such as 5 or 2.5, not '${pair#*:}'"
  done
fi
[[ $wall =~ ^[1-9][0-9]*[smh]$ ]] || fail "--wall is a number and s, m or h, such as 8h"
if [ -n "$baseline" ]; then [[ $baseline =~ $run_id_re ]] || fail "--baseline '$baseline' is not a run id"; fi
# Folders go into factory.yaml as they are, so their characters cannot change how a YAML line parses.
safe_path() { # FLAG VALUE
  [[ $2 =~ ^[A-Za-z0-9._/@+-]+$ ]] || fail "$1 '$2' has a character outside A-Za-z0-9._/@+- (no spaces); it goes into factory.yaml"
}
safe_path --folder "$dir"; safe_path --tasks "$tasks"; safe_path --suites "$suites"; safe_path --yggdrasil "$ygg_dir"
# A role goes into a YAML line as it is, so its model has only the characters a model id needs.
role_ok() { # FLAG VALUE
  local flag="$1" v="$2" agent model
  [[ $v == *:* ]] || fail "$flag is AGENT:MODEL, with AGENT claude-code, opencode or pi, such as claude-code:sonnet"
  agent="${v%%:*}" model="${v#*:}"
  [[ $agent =~ ^(claude-code|opencode|pi)$ ]] || fail "$flag is AGENT:MODEL, with AGENT claude-code, opencode or pi, not '$agent'"
  [[ $model =~ ^[A-Za-z0-9._-]+$ ]] || fail "$flag has a MODEL with characters outside A-Za-z0-9._-: it is the model's name in the endpoints of the config, such as opencode:qwen3.8-27b; --serve says where it is served"
}
serve_ok() { [[ $1 =~ ^[A-Za-z0-9._/,@+-]+$ ]]; } # WHERE: it goes into proof.meta and a printed command
roles_ok() { # sets designer and retro
  [ -n "$designer" ] || designer="$planner" # the designer (per-screen UI design) is the planner's model unless --designer says another
  role_ok --planner "$planner"; role_ok --designer "$designer"; role_ok --implementer "$implementer"; role_ok --reviewer "$reviewer"
  # A proof folder from before the retrospective role has none: retro stays empty and the role is left out.
  retro=""
  if [ -n "$retro_agent$retro_model" ]; then
    [[ $retro_agent != *:* ]] || fail "--retro-agent is claude-code, opencode or pi, not '$retro_agent'"
    retro="$retro_agent:$retro_model"
    role_ok --retro-agent/--retro-model "$retro"
  fi
}
if [ -z "$cont" ]; then
  roles_ok
  # As ygg reads it, an argument with a / or that ends in .yaml or .yml is a file. A continuation runs from another folder.
  if [ -n "$serve" ]; then
    serve_ok "$serve" || fail "--serve '$serve' has a character outside A-Za-z0-9._/,@+- (no spaces)"
    case "$serve" in
      */* | *.yaml | *.yml)
        [ -f "$serve" ] || fail "no run file at $serve (--serve)"
        serve="$(readlink -f -- "$serve")"
        serve_ok "$serve" || fail "--serve '$serve' has a character outside A-Za-z0-9._/,@+- (no spaces)" ;;
    esac
  fi
fi

# The engine, the tools.
export PATH="$dir/dc/node_modules/.bin:$PATH"
if [ "${YGG_ENGINE_CHECK:-1}" = 1 ]; then
  engine_env="$("$YGG_SCRIPTS/ygg-engine.sh" env --folder "$dir")" || exit 2
  eval "$engine_env"
fi
[ -f "$dir/factory.yaml" ] || fail "$dir/factory.yaml is missing; it names the engine (sandbox.engine)"
engine="$(sed -n 's/^[[:space:]]*engine:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$dir/factory.yaml" | head -n 1)"
case "$engine" in unix://*) ;; *) fail "sandbox.engine in $dir/factory.yaml is '${engine:-missing}'; it must be a unix:// URL" ;; esac
safe_path sandbox.engine "${engine#unix://}"
if [ -n "$serve" ]; then
  own_rc=0
  ygg_endpoints_copy "$dir/factory.yaml" || own_rc=$? # it only checks
  [ "$own_rc" -ne 3 ] || fail "$dir/factory.yaml has no endpoints, and --serve $serve names one of yours: write them there (ygg endpoint models prints the models of one)"
  [ "$own_rc" -eq 0 ] || fail "the endpoints of $dir/factory.yaml can't be taken (--serve $serve); nothing was made"
fi
for tool in git python3 timeout sha256sum; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
ygg="${YGG_CMD:-ygg}"
read -r -a ygg_arr <<<"$ygg"
command -v -- "${ygg_arr[0]:-ygg}" >/dev/null 2>&1 || fail "no ygg on the path (YGG_CMD names how it runs)"

# A run of an earlier proof run, by its id: exactly one proof folder under DIR may hold it. Each proof run has its
# own project, so a run is found by its folder name and nothing else; no run folder is read here.
find_run() { # FLAG RUN_ID: sets hit to that run's folder, or sets why and returns 1
  local h
  local -a hits=()
  for h in "$dir_abs"/proof-*/project/.factory/runs/"$2"; do [ -d "$h" ] && hits+=("$h"); done
  hit="${hits[0]:-}"
  case "${#hits[@]}" in
    1) return 0 ;;
    0) why="$1: no proof folder under $dir_abs holds a run $2" ;;
    *) why="$1: ${#hits[@]} proof folders under $dir_abs hold a run $2 (${hits[*]%/project/.factory/runs/*}); a run id must name one run" ;;
  esac
  return 1
}
baseline_recorded=0
if [ -z "$cont" ]; then
  # 2. The task, and that its brief is the frozen one.
  task="${YGG_PROOF_TASK:-client-gallery-lite}"
  tasks="$(cd -P -- "$tasks" 2>/dev/null && pwd -P)" || fail "no task folder at $tasks (--tasks)"
  ygg_dir="$(cd -P -- "$ygg_dir" 2>/dev/null && pwd -P)" || fail "no yggdrasil folder at $ygg_dir (--yggdrasil)"
  for f in "$tasks/$task/task.toml" "$tasks/$task/instruction.md"; do [ -f "$f" ] || fail "no task: $f is missing"; done
  suite="$(sed -n 's/^suite[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$tasks/$task/task.toml" | head -n 1)"
  [ -n "$suite" ] || fail "$tasks/$task/task.toml has no suite key"
  [[ $suite =~ ^[a-z0-9][a-z0-9._-]*$ ]] || fail "the suite '$suite' of $task is not a suite version"
  frozen="$(sed -n 's/^brief_sha256[[:space:]]*=[[:space:]]*"\([0-9a-f]*\)".*/\1/p' "$tasks/$task/task.toml" | head -n 1)"
  have="$(sha256sum "$tasks/$task/instruction.md" | cut -d' ' -f1)"
  [ -n "$frozen" ] && [ "$have" = "$frozen" ] || fail "$tasks/$task/instruction.md is not the frozen brief: its SHA-256 is $have and task.toml says '${frozen:-nothing}'; a changed brief is another task"

  # 3. The suites folder: one test -d, never listed or read.
  # readlink -f resolves the links of the path without entering or listing the suites folder.
  suites_raw="$suites"
  suites="$(readlink -f -- "$suites" 2>/dev/null)" && [ -n "$suites" ] || fail "no suites folder at $suites_raw for $task/$suite (--suites)"
  test -d "$suites/$task/$suite" || fail "the suites folder $suites has no $task/$suite (--suites)"
  work="$dir/proof-$name-$(date +%Y%m%d-%H%M%S)"
  dir_abs="$(cd -P -- "$dir" && pwd -P)"
  work="$dir_abs/${work##*/}"
  for pair in tasks:"$tasks" suites:"$suites" yggdrasil:"$ygg_dir" folder:"$dir_abs"; do safe_path "--${pair%%:*} (resolved)" "${pair#*:}"; done
  inside() { case "$1/" in "$2"/*) return 0 ;; esac; return 1; } # inside A B: A is B or below B
  if inside "$suites" "$tasks"; then fail "the suites folder $suites is inside the tasks folder $tasks"; fi
  if inside "$tasks" "$suites"; then fail "the tasks folder $tasks is inside the suites folder $suites"; fi
  for f in "$tasks" "$suites"; do
    if inside "$f" "$work"; then fail "$f is inside the project folder $work"; fi
  done
  # The design input: ygg reads and checks it, from another folder, so it is passed as an absolute path.
  [ -n "$design" ] || fail "--design is needed: the design input (a company's identity folder), which the software graph takes"
  design_raw="$design"
  design="$(cd -P -- "$design" 2>/dev/null && pwd -P)" || fail "no design input folder at $design_raw (--design)"
  if inside "$design" "$suites" || inside "$suites" "$design"; then fail "the design input $design and the suites folder $suites are inside one another"; fi
else
  # 2. and 3. for --continue: the proof folder that holds the run, and what its setup recorded. The task, the suites
  # and the config were checked when the run was set up; the config stays as it was.
  dir_abs="$(cd -P -- "$dir" 2>/dev/null && pwd -P)" || fail "no folder at $dir (--folder)"
  safe_path "--folder (resolved)" "$dir_abs"
  find_run --continue "$cont" || fail "$why"
  work="${hit%/project/.factory/runs/*}"
  [[ ${work##*/} =~ ^proof-[a-z0-9-]+-[0-9]{8}-[0-9]{6}$ ]] || fail "$work is not a proof folder (proof-NAME-TIME)"
  [ -f "$work/factory.yaml" ] && [ -f "$work/proof.meta" ] || fail "$work has no factory.yaml or proof.meta: this script did not set it up"
  meta() { sed -n "s/^$1 //p" "$work/proof.meta" | head -n 1; } # a key's value; each is checked below as a flag is
  name="$(meta name)" mode="$(meta mode)" planner="$(meta planner)" designer="$(meta designer)" implementer="$(meta implementer)" reviewer="$(meta reviewer)"
  reviewer_reasoning="$(meta reviewer_reasoning)"
  serve="$(meta serve)"
  [ -z "$serve" ] || serve_ok "$serve" || fail "$work/proof.meta has no valid --serve"
  for r in "$planner" "$implementer" "$reviewer"; do
    [[ $r != */* ]] || fail "$work is from before the endpoints: its config names a model by its place ($r), which ygg takes no more; start a new proof run"
  done
  retro="$(meta retrospective)" retro_agent="" retro_model=""
  if [ -n "$retro" ]; then retro_agent="${retro%%:*}" retro_model="${retro#*:}"; fi
  task="$(meta task)" suite="$(meta suite)" have="$(meta brief)"
  [[ $name =~ ^[a-z0-9-]+$ ]] || fail "$work/proof.meta has no proof run name"
  case "$mode" in key-points | unattended | step-by-step) ;; *) fail "$work/proof.meta has no mode" ;; esac
  # A folder from before --reviewer-reasoning has no such line: its factory.yaml is written, so the value is only shown.
  if ! grep -q '^reviewer_reasoning ' "$work/proof.meta"; then reviewer_reasoning="unset"
  else case "$reviewer_reasoning" in low | medium | high | off) ;; *) fail "$work/proof.meta has no valid reviewer reasoning" ;; esac; fi
  roles_ok
  [[ $task =~ ^[A-Za-z0-9._-]+$ && $suite =~ ^[a-z0-9][a-z0-9._-]*$ && $have =~ ^[0-9a-f]{64}$ ]] || fail "$work/proof.meta has no task, suite or brief SHA-256"
  if [ -z "$baseline" ]; then
    baseline="$(meta baseline)" baseline_recorded=1
    if [ -n "$baseline" ] && ! [[ $baseline =~ $run_id_re ]]; then fail "$work/proof.meta records a baseline that is not a run id"; fi
  fi
  if [ "$baseline" = "$cont" ]; then fail "--baseline $baseline is the run being continued; a run is not its own baseline"; fi
fi
# The stale-binary guard, before anything is made or run: the ygg from PATH, or YGG_CMD (checked when it is one file).
odin_dir="$(ygg_leaf "$ygg_dir" odin)"
guard_odin="$(cd -P -- "$odin_dir" 2>/dev/null && pwd -P || echo "$odin_dir")"
ygg_guard proof-run "$guard_odin" "$any_ygg" "$dry" "${YGG_CMD:-}" || exit 2
# The baseline, found before anything is made or started: a bad one costs nothing. A baseline the proof run recorded
# that is gone now only drops the comparison, so that the run can still be continued.
base_dir=""
if [ -n "$baseline" ]; then
  if find_run --baseline "$baseline"; then base_dir="$hit"
  elif [ "$baseline_recorded" -eq 1 ]; then echo "proof-run: $why; the comparison is left out" >&2; baseline=""
  else fail "$why"
  fi
fi

# 4. The credentials file is optional (R9): nothing here reads it. Saying so makes a mistyped --env visible. Only a path
# that does not exist is "no file": a folder or a dangling link there is refused.
if { [ -e "$envfile" ] || [ -L "$envfile" ]; } && [ ! -f "$envfile" ]; then fail "the credentials file $envfile is not a regular file"; fi
[ -f "$envfile" ] || echo "proof-run: no credentials file at $envfile: the credentials come from this shell's environment"

if [ -z "$cont" ]; then
  # 5. The project and the config.
  project="$work/project"
  mkdir -p "$project"
  git -C "$project" init -q -b main
  printf 'root: true\nowner: ouroboric-dev\nvisibility: private\n' >"$project/umbrella.yaml"
  git -C "$project" add umbrella.yaml
  git -C "$project" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "the proof run project"
  example="$HERE/testdata/proof/factory.proof.example.yaml"
  [ -f "$example" ] || fail "$example is missing"
  text="$(<"$example")"
  fill() { text="${text//@$1@/$2}"; }
  fill MODE "$mode"
  fill PLANNER_AGENT "${planner%%:*}"; fill PLANNER_MODEL "${planner#*:}"
  fill DESIGNER_AGENT "${designer%%:*}"; fill DESIGNER_MODEL "${designer#*:}"
  fill IMPLEMENTER_AGENT "${implementer%%:*}"; fill IMPLEMENTER_MODEL "${implementer#*:}"
  fill REVIEWER_AGENT "${reviewer%%:*}"; fill REVIEWER_MODEL "${reviewer#*:}"
  fill REVIEWER_REASONING "$reviewer_reasoning"
  fill RETRO_AGENT "$retro_agent"; fill RETRO_MODEL "$retro_model"
  fill RUN_TOKENS "$run_tokens"; fill RUN_TURNS "$run_turns"; fill RUN_USD "$run_usd"
  fill DAY_TOKENS "$day_tokens"; fill DAY_TURNS "$day_turns"; fill DAY_USD "$day_usd"
  fill ENGINE "$engine"
  fill REALMS "$(dirname "$(ygg_leaf "$ygg_dir" midgard-react)")"; fill GRAPHS "$(ygg_leaf "$ygg_dir" voluspa)"
  fill TASKS "$tasks"; fill SUITES "$suites"
  # The override of a loop that gave up, only when the operator asks for it.
  if [ "$escalation_stop" -eq 1 ]; then text+=$'\n'"gates: { escalation: stop }"; fi
  # With --serve the config gets the operator's own endpoints, so it goes when the script ends before a run needs it.
  drop_config() {
    rm -f -- "$work/endpoints.yaml" "$work/factory.yaml" "$work/factory.yaml.new"
    echo "proof-run: removed $work/factory.yaml, since it is of no use and can hold your endpoints" >&2
  }
  [ -z "$serve" ] || trap drop_config EXIT
  [ -z "$serve" ] || private "$work/factory.yaml"
  printf '%s\n' "$text" >"$work/factory.yaml"
  if grep -q '@[A-Z_]*@' "$work/factory.yaml"; then fail "$work/factory.yaml still has a place to fill: $(grep -o '@[A-Z_]*@' "$work/factory.yaml" | sort -u | tr '\n' ' ')"; fi
  # Last, so that no line of the operator's is taken for a place to fill.
  if [ -n "$serve" ]; then
    ygg_endpoints_copy "$dir/factory.yaml" "$work/endpoints.yaml" || fail "the endpoints of $dir/factory.yaml can't be taken"
    private "$work/factory.yaml.new"
    awk '/^endpoints:/ { on = 1; next } /^[^ \t#}]/ { on = 0 } !on' "$work/factory.yaml" | cat - "$work/endpoints.yaml" >"$work/factory.yaml.new"
    mv "$work/factory.yaml.new" "$work/factory.yaml"
    rm -f -- "$work/endpoints.yaml"
  fi
  echo "proof-run: made $work"
  echo "proof-run: the task is $task, suite $suite; the brief is the frozen one (SHA-256 $have)"
  if [ -n "$serve" ]; then
    stays="A copy stays in $work/factory.yaml (mode 600), for --continue and the report"
    [ "$dry" -eq 0 ] || stays="The copy in $work/factory.yaml (mode 600) goes when this dry run ends"
    echo "proof-run: the endpoints are those of $dir/factory.yaml: change them there. $stays"
  fi
  # What --continue needs to know about this proof run, one "key value" a line; every value was checked above.
  private "$work/proof.meta"
  printf 'name %s\nmode %s\nplanner %s\ndesigner %s\nimplementer %s\nreviewer %s\nreviewer_reasoning %s\nserve %s\nretrospective %s\ntask %s\nsuite %s\nbrief %s\nbaseline %s\n' \
    "$name" "$mode" "$planner" "$designer" "$implementer" "$reviewer" "$reviewer_reasoning" "$serve" "$retro" "$task" "$suite" "$have" "$baseline" >"$work/proof.meta"
else
  project="$work/project"
  echo "proof-run: continuing run $cont of the proof run $name in $work"
  echo "proof-run: the task is $task, suite $suite; the brief's SHA-256 was $have"
fi

# Commands are printed with %q and never run through eval.
q() { printf '%q ' "$@"; }
qt() { local t; t="$(q "$@")"; printf '%s' "${t% }"; } # q without its last space
if [ -n "$gate_in$reject_in" ]; then
  # The answer is for one stop. The code of the run's stop is compared with --seen, and never sent in its place.
  status_cmd="$(qt "${ygg_arr[@]}" view status "$cont" --project "$project")"
  said="$("${ygg_arr[@]}" view status "$cont" --project "$project" 2>&1)" || fail "ygg view status refused run $cont: $said"
  stop="$(sed -n 's/^seen: *//p' <<<"$said" | head -n 1)"
  if [ "$seen" != "$stop" ]; then
    [ -n "$stop" ] || fail "--seen is given, and ygg prints no code for run $cont; see what it waits at: $status_cmd"
    [ -n "$seen" ] || fail "the stop of run $cont has a code, and --seen is not given: take the command that was printed at the stop, or read the stop and its code: $status_cmd"
    fail "--seen is the code of another stop than the one that run $cont waits at; read this one first: $status_cmd"
  fi
fi
build_argv=("${ygg_arr[@]}" sandbox build --all --config "$work/factory.yaml")
build_cmd="$(q "${build_argv[@]}")"

out="$work/run.txt" # a continuation adds to it
# The filter works on bytes (any byte survives) and replaces the exact values: every value the file itself sets, whatever
# its name, and every value of a secret-named variable of the environment after the load. It is fail-closed: with a file,
# having no value of a secret-named variable is a failure (another value of the file does not count: the credential may
# be missing); only with no file may there be none. If it cannot run it drains its input,
# so the writer is never killed by SIGPIPE: the output is then withheld, not shown unfiltered. The file is loaded once
# per filter.
redact() {
  (
    { set +x; } 2>/dev/null # no trace of this subshell, even under bash -x or SHELLOPTS=xtrace
    # What the FILE sets is every name that is new or has another value after the load. The values before it are kept in
    # this subshell's variables only: never an argument or a file, and tracing is off.
    declare -A _before=()
    while IFS= read -r _name; do _before[$_name]="${!_name-}"; done < <(compgen -e)
    # The file is loaded once, with the environment as the run has it, so that a command in it answers as it does there.
    # Until that is done, any way out (a failed load, an `exit` in the file) withholds the output and reads it to its
    # end, so the writer is never ended by a closed pipe. fds 3 and 4 keep stdin and stderr out of the load's
    # redirections.
    exec 3<&0 4>&2
    trap 'echo "proof-run: the output filter failed or the credentials could not be loaded; the output is withheld" >&4; cat <&3 >/dev/null' EXIT
    # shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
    YGG_LOAD_ENV_FILE="$envfile" . "$YGG_SCRIPTS/lib/load-env.sh" </dev/null || { echo "proof-run: the credentials file could not be read" >&2; exit 0; }
    { set +x; } 2>/dev/null # the file may have turned tracing on
    trap - EXIT
    exec 3<&- 4>&-
    _file_set=()
    while IFS= read -r _name; do
      if [[ -z ${_before[$_name]+held} || ${_before[$_name]} != "${!_name-}" ]]; then _file_set+=("$_name"); fi
    done < <(compgen -e)
    python3 -I -u -c '
import os, re, sys
name = re.compile(rb"TOKEN|KEY|SECRET|PASSWORD|CREDENTIAL", re.I)
own = {v for v in (os.environb.get(os.fsencode(n), b"") for n in sys.argv[2:]) if len(v) >= 8}  # set by the file
held = {v for k, v in os.environb.items() if name.search(k) and len(v) >= 8}
vals = sorted(own | held, key=len, reverse=True)
if sys.argv[1] and not held:  # a file was loaded and no secret is known: fail closed
    sys.exit("proof-run: nothing to redact: no variable named as a secret holds a value of 8 characters or more")
out = sys.stdout.buffer
for line in sys.stdin.buffer:
    for v in vals:
        line = line.replace(v, b"[REDACTED]")
    out.write(line)
    out.flush()
' "$([ ! -f "$envfile" ] || echo file)" ${_file_set[@]+"${_file_set[@]}"} || { echo "proof-run: the output filter failed or the credentials could not be loaded; the output is withheld" >&2; cat >/dev/null; }
  )
}
# A part of the script that may take long: its output is filtered, shown as it comes and added to run.txt, and a signal to
# this script (which bash would only handle after the pipeline) reaches what the part started, whose pid it keeps.
stopped() { [ -f "$work/run.stop" ]; }
stop_rc() { case "$(cat "$work/run.stop")" in INT) echo 130 ;; HUP) echo 129 ;; *) echo 143 ;; esac; }
# shellcheck disable=SC2329 # called by the traps
on_signal() { # SIGNAL: leave the stop flag, then pass the signal to the build or to timeout (and so to ygg)
  local p f
  [ -f "$work/run.stop" ] || put "$work/run.stop" "$1" # the first signal sets the exit code of a stop
  [ "$1" != HUP ] || put "$work/run.hup" HUP             # a hang-up is kept on its own: it can follow a Ctrl-C
  # The build starts with SIGINT and SIGHUP ignored (an async job, in the pipeline): it gets TERM for any signal.
  p="$(cat "$work/build.pid" 2>/dev/null)" || p=""
  [ -z "$p" ] || kill -s TERM "$p" 2>/dev/null
  p="$(cat "$work/run.pid" 2>/dev/null)" || p=""
  [ -z "$p" ] || kill -s "$1" "$p" 2>/dev/null
  return 0
}
watched() { # PART: call it with set +e
  rm -f "$work/run.pid" "$work/run.rc" "$work/run.stop" "$work/run.hup" "$work/build.pid"
  trap 'on_signal TERM' TERM
  trap 'on_signal INT' INT
  trap 'on_signal HUP' HUP
  private "$out"
  (trap '' INT HUP; "$1" 2>&1 | redact | tee -a "$out") &
  pl=$!
  while kill -0 "$pl" 2>/dev/null; do wait "$pl"; done
  trap - TERM INT
  trap '' HUP # the part is over: a hang-up from now on does not cut the report short
  rm -f "$work/run.pid" "$work/build.pid"
  # After a hang-up (alone, or after a Ctrl-C or TERM) the terminal is gone and every write to it fails: what is still
  # printed is kept in hangup.txt.
  if [ -f "$work/run.hup" ]; then private "$work/hangup.txt"; exec >>"$work/hangup.txt" 2>&1; fi
}

# 5b. The images, before doctor: it refuses a config whose gateway image is missing.
# shellcheck disable=SC2329 # called by watched
build_part() {
  "${build_argv[@]}" &
  local bp=$!
  put "$work/build.pid" "$bp"
  if stopped; then kill -s TERM "$bp" 2>/dev/null; fi
  wait "$bp"
  put "$work/run.rc" "$?"
}
if [ "$build" -eq 1 ] && [ "$dry" -eq 0 ]; then
  echo "proof-run: building the images: $build_cmd"
  set +e
  watched build_part
  if stopped; then
    echo "proof-run: stopped by a signal; the run was not started"
    exit "$(stop_rc)"
  fi
  set -e
  trap - HUP # as before the build: a hang-up ends the script, for nothing runs yet
  build_rc="$(cat "$work/run.rc" 2>/dev/null || echo unknown)"
  [ "$build_rc" = 0 ] || fail "the images could not be built (exit code $build_rc); nothing was spent"
fi

# 6. doctor, and the plan.
echo "proof-run: ygg doctor on that config"
# doctor gets the credentials file as the run does, in a subshell of its own, so that it judges what the run will have.
# Its output names credentials and never holds one. A credential that a role needs and that no source gives
# is one line of odin's checkCredentials (internal/cli/doctor.go), a warning there; here it stops the script, before
# anything is spent. Exit 3 is a file that did not load, an `exit` in it included. A dry run never loads the file: with
# one, it cannot judge such a line, and says so.
doctor_rc=0
(
  { set +x; } 2>/dev/null
  if [ "$dry" -eq 0 ]; then
    trap 'exit 3' EXIT
    # shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
    YGG_LOAD_ENV_FILE="$envfile" . "$YGG_SCRIPTS/lib/load-env.sh" || exit 3
    { set +x; } 2>/dev/null # the file may have turned tracing on
    trap - EXIT
  fi
  said_rc=0
  said="$("${ygg_arr[@]}" doctor --project "$project" --config "$work/factory.yaml")" || said_rc=$?
  [ -z "$said" ] || printf '%s\n' "$said"
  if [ "$said_rc" -ne 0 ]; then
    # In a dry run with --build, the missing image that the build makes is no fault when it is the only one. Exit 1 is
    # an ERROR line; any other code is a doctor that could not check.
    errors="$(grep '^ERROR ' <<<"$said" || true)"
    if [ "$dry" -eq 0 ] || [ "$build" -eq 0 ] || [ "$said_rc" -ne 1 ] || [ -z "$errors" ] || grep -q -v -E '^ERROR gateway: the image .+ is missing; build it: ' <<<"$errors"; then
      fail "ygg doctor refused the config; nothing was spent"
    fi
    echo "proof-run: the missing image above is not a fault yet: the run builds the images first (--build)"
  fi
  unset_names="$(sed -n -E 's/^WARN  (endpoints\.[^:]+\.credential): ([A-Za-z_][A-Za-z0-9_]*) is not set$/\1 (\2)/p' <<<"$said" | paste -sd, - | sed 's/,/, /g')"
  if [ -n "$unset_names" ] && [ -n "$serve" ]; then
    echo "proof-run: not set: $unset_names: ygg run refuses to start when a step of this run needs it"
  elif [ -n "$unset_names" ]; then
    if [ "$dry" -eq 0 ] || [ ! -f "$envfile" ]; then fail "not set: $unset_names; nothing was spent. Set the variable in the credentials file or in this shell"; fi
    echo "proof-run: a dry run does not load the credentials file, so \"is not set\" above is not a fault yet: the run loads the file and checks again"
  fi
) || doctor_rc=$?
[ "$doctor_rc" -ne 3 ] || fail "the credentials file $envfile could not be loaded; nothing was spent"
[ "$doctor_rc" -eq 0 ] || exit 2
cont_what="" # for --continue: what the continuation does
if [ -z "$cont" ]; then
  run_argv=("${ygg_arr[@]}" run --project "$project" --config "$work/factory.yaml" --graph software --brief "$tasks/$task/instruction.md" --design "$design" --mode "$mode" --disposable-clone ${serve:+--serve "$serve"})
elif [ -n "$gate_in" ]; then
  run_argv=("${ygg_arr[@]}" run approve "$cont" "$gate_in" ${seen:+--seen "$seen"} --project "$project")
  [ "$note_set" -eq 0 ] || run_argv+=(--note "$note")
  [ "$decisions_set" -eq 0 ] || run_argv+=(--decisions "$decisions")
  cont_what="approve $gate_in"
elif [ -n "$reject_in" ]; then
  if [ "$decisions_set" -eq 1 ]; then run_argv=("${ygg_arr[@]}" run reject "$cont" "$reject_in" ${seen:+--seen "$seen"} --project "$project" --decisions "$decisions")
  else run_argv=("${ygg_arr[@]}" run reject "$cont" "$reject_in" ${seen:+--seen "$seen"} --reason "$reason" --project "$project"); fi
  cont_what="reject $reject_in"
elif [ "$retry_set" -eq 1 ]; then
  # In place of a resume: ygg run retry marks the task, and the tasks blocked only because of it, and goes on with the run.
  run_argv=("${ygg_arr[@]}" run retry "$cont" "$retry_in")
  cont_what="retry $retry_in"
  if [ "$reason_set" -eq 1 ]; then run_argv+=(--reason "$reason"); else cont_what+=", with no reason for its implementer"; fi
  run_argv+=(--project "$project")
else
  run_argv=("${ygg_arr[@]}" run resume "$cont" --project "$project")
  cont_what="resume"
fi
run_cmd="$(q "${run_argv[@]}")"
timeout_argv=(timeout --signal=INT --kill-after=2m "$wall")
reasoning_note="" # for an old folder, why the reasoning is unset
[ "$reviewer_reasoning" != unset ] || reasoning_note=": a folder from before --reviewer-reasoning"
reasoning_desc="reasoning $reviewer_reasoning${reasoning_note}"
echo "proof-run: the plan: mode $mode; planner $planner, ${designer:+designer $designer, }implementer $implementer, reviewer $reviewer ($reasoning_desc)${retro:+; retrospective $retro}${serve:+; --serve $serve}"
echo "proof-run: the caps in $work/factory.yaml:"
{ grep -E '^  per_(run|day):' "$work/factory.yaml" || true; } | sed 's/^/  /'
# The override is read from the config, which is what ygg reads: a continued run keeps the config it began with.
if grep -q -x 'gates: { escalation: stop }' "$work/factory.yaml"; then
  also=""
  [ "$mode" = unattended ] || also="; a $mode run stops there without the line too"
  echo "proof-run: the config says gates: { escalation: stop }: the run stops at a loop that gave up (exit 3) and waits for an approval or a rejection; it gives no task up there$also"
fi
[ -z "$cont_what" ] || echo "proof-run: the continuation: $cont_what"
[ -z "$baseline" ] || echo "proof-run: after the run: compare with the baseline run $baseline, in ${base_dir%/.factory/runs/*}"
[ "$clip" -eq 0 ] || echo "proof-run: after the run: the report is copied to the clipboard"
if [ "$dry" -eq 1 ]; then
  if [ -z "$cont" ]; then
    echo "proof-run: who does each step, and where:"
    "${run_argv[@]}" --dry-run </dev/null || fail "ygg run would refuse this"
  fi
  # drop_config still stands with --serve: no --continue and no report will read the copy of the operator's endpoints
  [ "$build" -eq 0 ] || echo "proof-run: would run: $build_cmd"
  echo "proof-run: would run: $(q "${timeout_argv[@]}")$run_cmd"
  echo "proof-run: dry run: nothing was started and the credentials were not loaded"
  exit 0
fi

# 7. The run. Only `ygg run` starts model sessions, so only it (with the doctor of step 6, which judges what the run will have,
# and the output filter, which needs the exact values to remove them) gets the credentials file: each sources it in its own subshell and nothing is exported by this shell.
# yggdrasil's lib/load-env.sh loads it: nothing when there is no file, no line of it shown, and at the subshell's own
# level, so it is a file to source and never a function of this script.
# The run alone has the credentials. timeout is not --foreground: it gets its own process group and, at the wall clock
# (INT, then KILL after the grace period) or when it is signalled, relays the signal to that whole group: ygg and the
# model sessions it starts. The sandboxes are not in that group: they run under the container engine (conmon), and
# ygg stops them on a clean stop; after an abnormal end (the wall clock, a kill) step 8 runs `ygg doctor`, which names
# what is left, and prints the command that removes it. A terminal's Ctrl-C (INT) or hang-up (HUP)
# goes to this script's whole process group, not to timeout's: the pipeline below ignores both, so the filter and tee keep reading until the run ends, and only the
# trap's forward reaches ygg, once. timeout runs in the background of its subshell and its pid is kept, so that a
# signal to this script (which bash would only handle after the pipeline) is passed on to it. timeout sets its own
# handlers, so ygg starts with INT and HUP at their defaults. The trap also leaves a stop flag: a signal that comes
# before the pid exists is not lost, and no run is started.
# shellcheck disable=SC2329 # called by watched
run_part() {
  if stopped; then
    echo "proof-run: stopped by a signal; the run was not started"
    put "$work/run.rc" "$(stop_rc)"
    return 0
  fi
  [ -z "$cont_what" ] || echo "proof-run: continuing run $cont: $cont_what"
  (
    { set +x; } 2>/dev/null
    # shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
    YGG_LOAD_ENV_FILE="$envfile" . "$YGG_SCRIPTS/lib/load-env.sh" || { echo "proof-run: the credentials file could not be read" >&2; put "$work/run.rc" 2; exit 0; }
    # The subshell this runs in ignores INT and HUP, and a signal that is ignored when a program starts stays ignored
    # across timeout (coreutils 9.12 does not reset it): the run would never see the signal the trap forwards. env
    # puts both back to their defaults first.
    env --default-signal=INT,HUP "${timeout_argv[@]}" "${run_argv[@]}" </dev/null & # no terminal: ygg leaves no process that waits
    tp=$!
    put "$work/run.pid" "$tp"
    if stopped; then kill -s "$(cat "$work/run.stop")" "$tp" 2>/dev/null; fi
    wait "$tp"
    put "$work/run.rc" "$?"
  )
}
trap - EXIT # from here on the run needs the config, and so does a --continue
if [ -z "$cont" ]; then echo "proof-run: starting the run (wall clock $wall); this costs money"
else echo "proof-run: continuing the run (wall clock $wall); this costs money"; fi
set +e
watched run_part
set -e
rc="$(cat "$work/run.rc" 2>/dev/null || echo 2)"
[[ $rc =~ ^[0-9]+$ ]] || rc=2
echo "proof-run: the run ended with exit code $rc (0 done, 1 a node failed, 2 refused, 3 stopped, 4 paused, 5 done with tasks given up, 124 the wall clock, 129, 130 or 143 ended by HUP, INT or TERM, 137 killed after the grace period, 141 SIGPIPE)"

# 8. The evidence. The graph ends with a grade node and then a retro node, and the factory.yaml has a grader section,
# so the run grades itself and its retro follows: this script never runs `ygg run grade`. The run's id is the one continued, or the newest folder in the project's runs. None
# of these needs a credential; the filter removes the exact values anyway, from anything a tool prints.
if [ -n "$cont" ]; then id="$cont"
else id="$(find "$project/.factory/runs" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort | tail -n 1 || true)"; fi
report="$work/report.txt"
if [ -z "$id" ] || ! [[ $id =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "proof-run: the run left no run folder in $project/.factory/runs; nothing to report" >&2
  [ -z "$serve" ] || drop_config # there is no run that could go on with it
  echo "proof-run: the folder is $work"
  exit "$rc"
fi
step() { # TITLE CMD...: a heading, then the command's output; its exit code is noted, never fatal
  echo "## $1"; shift
  "$@" || echo "(exited $?)"
  echo
}
evidence_part() {
  echo "# proof run $name: run $id, exit code $rc${cont_what:+ (continued: $cont_what)}"
  echo "mode $mode; planner $planner, ${designer:+designer $designer, }implementer $implementer, reviewer $reviewer ($reasoning_desc); brief SHA-256 $have"
  echo
  case "$rc" in
    0 | 3 | 4 | 5) ;;
    *)
      step "ygg doctor (an abnormal end: it names what the run left and removes nothing; it has no credentials file, so 'is not set' says nothing of the run)" "${ygg_arr[@]}" doctor --project "$project" --config "$work/factory.yaml"
      echo "To remove what the run left (without --apply, ygg prints its plan and changes nothing):"
      printf '%s\n\n' "$(q "${ygg_arr[@]}" run clean --project "$project" --config "$work/factory.yaml")--apply" ;;
  esac
  step "ygg view metrics" "${ygg_arr[@]}" view metrics "$id" --project "$project"
  if [ -n "$baseline" ] && [ "$baseline" = "$id" ]; then
    printf '## ygg view metrics --compare\n(not run: the baseline is this run)\n\n'
  elif [ -n "$baseline" ]; then
    # ygg compares two runs of one project, and each proof run has its own: both run folders are linked into one.
    (umask 077 && mkdir -p "$work/compare/.factory/runs")
    ln -sfn "$base_dir" "$work/compare/.factory/runs/$baseline"
    ln -sfn "$project/.factory/runs/$id" "$work/compare/.factory/runs/$id"
    step "ygg view metrics --compare $baseline $id" "${ygg_arr[@]}" view metrics --compare "$baseline" "$id" --project "$work/compare"
  fi
  step "ygg run report" "${ygg_arr[@]}" run report "$id" --project "$project"
  # The record is for a run that is done; it is written again, with the judgement, by `ygg run score`.
  case "$rc" in 0 | 5) step "ygg run record" "${ygg_arr[@]}" run record "$id" --project "$project" ;; esac
  if [ -f "$project/.factory/runs/$id/ledger.jsonl" ]; then
    step "cost" "$YGG_SCRIPTS/ygg-cost.sh" "$project/.factory/runs/$id/ledger.jsonl" "$work/factory.yaml"
    step "evidence" env YGG_CMD="$ygg" "$YGG_SCRIPTS/ygg-evidence.sh" --output "$out" "$project" "$id"
  fi
}
set +e # nothing after the run may change the run's exit code
rep_start=0 # a continuation adds its report to report.txt; --clip copies the new one
[ ! -f "$report" ] || rep_start="$(wc -c <"$report")"
private "$report"
# The values first: a host that is hidden could be a part of one.
evidence_part 2>&1 | redact | ygg_endpoints_hide "$work/factory.yaml" | tee -a "$report" || true
if [ "$clip" -eq 1 ]; then
  if [ -f "$report" ] && tail -c +"$((rep_start + 1))" "$report" | ygg_clip; then echo "proof-run: the report copied to the clipboard"
  else echo "proof-run: --clip needs wl-copy or xclip; the report is in $report" >&2; fi
fi
echo "proof-run: the folder is $work"

# After a run that ended 0 or 5 (done, with or without tasks given up): where the record is, and the line to judge the
# run with. Nothing of the kind after a stop, a pause or a failure: that run can still go on.
if [ "$rc" -eq 0 ] || [ "$rc" -eq 5 ]; then
  echo "proof-run: the run is done; its record is $project/.factory/runs/$id/record.json"
  echo "proof-run: judge it (a score from 0 to 10, and what went well and what went wrong), then run:"
  echo "  $(q "${ygg_arr[@]}")run score $(qt "$id") --score N --well \"…\" --wrong \"…\" $(q --project "$project")"
fi

# 9. How to continue a run that stopped or paused: this script's --continue, which keeps the wall clock, the filter,
# run.txt and the report. The raw ygg command is printed first, as a fallback. The last line is the --continue command.
# After a run that gave tasks up, the last line is the --continue --retry command, with TASK for the operator to fill.
self=("$HERE/ygg-proof-run.sh" --continue "$id")
by_hand="proof-run: or by hand, outside this script (no wall clock, no filter, no run.txt or report; load the credentials in that shell first):"
case "$rc" in
  3)
    gate="$(python3 -I - "$project/.factory/runs/$id/run.json" 2>/dev/null <<'PY' || true
import json, sys
try:
    print(json.load(open(sys.argv[1])).get("pending", ""))
except Exception:
    pass
PY
)"
    [[ $gate =~ ^[A-Za-z0-9._-]+$ ]] || gate="<gate>"
    # The code of this stop, for the commands below; an older ygg prints none.
    code="$("${ygg_arr[@]}" view status "$id" --project "$project" 2>/dev/null | sed -n 's/^seen: *//p' | head -n 1)"
    [[ $code =~ ^[0-9a-f]{8}$ ]] || code=""
    echo "$by_hand"
    echo "  $(q "$YGG_SCRIPTS/ygg-engine.sh" run --folder "$dir_abs" -- "${ygg_arr[@]}" run approve "$id" "$gate" ${code:+--seen "$code"} --project "$project")"
    echo "  $(qt "$YGG_SCRIPTS/ygg-engine.sh" run --folder "$dir_abs" -- "${ygg_arr[@]}" run reject "$id" "$gate" ${code:+--seen "$code"}) --reason \"...\" $(q --project "$project")"
    echo "proof-run: the run stopped at $gate; read its gates folder. If ygg offered a rejection above, reject it with a reason, or --decisions FILE in its place:"
    echo "  $(qt "${self[@]}" --reject "$gate" ${code:+--seen "$code"}) --reason \"...\" $(q --folder "$dir_abs" --env "$envfile")"
    echo "proof-run: or approve it (add --note TEXT or --decisions FILE if you like; some stops take no rejection or no approval):"
    echo "  $(q "${self[@]}" --approve "$gate" ${code:+--seen "$code"} --folder "$dir_abs" --env "$envfile")"
    ;;
  4)
    echo "$by_hand"
    echo "  $(q "$YGG_SCRIPTS/ygg-engine.sh" run --folder "$dir_abs" -- "${ygg_arr[@]}" run resume "$id" --project "$project")"
    echo "proof-run: the run paused (the provider's quota); once it is back, continue it:"
    echo "  $(q "${self[@]}" --resume --folder "$dir_abs" --env "$envfile")"
    ;;
  5)
    echo "proof-run: the run gave tasks up; ygg names them above, and \`ygg view status\` on its blocked: lines. To take one up again, with the tasks blocked only because of it (TASK is its id; the reason is one line for its implementer and reviewers, and may be left out):"
    echo "  $(qt "${self[@]}" --retry) TASK --reason \"...\" $(q --folder "$dir_abs" --env "$envfile")"
    ;;
esac
exit "$rc"
