#!/usr/bin/env bash
# Drive the local-Qwen loop (/qwen-loop protocol) headlessly: one primary-agent OpenCode session per
# stage, frozen run dir + manifest per run, machine-enforced closure at Stage 6.
#   qwen-loop-drive.sh --repo DIR --base REV (--packet FILE | --from-plan DIR | --from-diff DIR)
#                      [--gate-file FILE] [--out DIR]
#                      [--planner-model M] [--impl-model M] [--reviewer-model M] [--retro-model M]
#                      [--max-fix-rounds N] [--no-closure-gate] [--fast-check CMD] [--guide-check CMD]
# Modes: full (plan -> plan review -> gate -> implement -> reviews -> fixes -> report -> retro),
# --from-plan DIR (frozen plan.md + plan-review.md; starts at the gate), --from-diff DIR (frozen
# diff.patch + manifest.json; starts at reviews). Full mode requires --gate-file (the operator's
# Gate 1 amendments, appended to the plan copy as the Gate decisions block).
# Every dispatch is `opencode run --standalone --auto --format json --agent A --model M <prompt>`;
# the stage's return is the last text-bearing assistant message (the bench extraction rule).
# An empty return re-dispatches fresh up to 2 times (attempts logged in the manifest).
# The run dir holds packet/plan/reviews/diff/captures/retro.md and manifest.json (append-only,
# sha256 of every input/output, durations measured here with date +%s — never estimated).
# Stage 6 refuses (exit 3) unless every axis with findings has a closure entry in the manifest,
# unless --no-closure-gate is given (recorded as a deviation). Exit: 0 complete (residuals allowed
# and listed), 2 usage, 3 closure gate, 4 stage failure.
# OPENCODE_BIN overrides the opencode binary; QWEN_LOOP_DRIVE_TIMEOUT caps a dispatch (default 1800).
set -euo pipefail

usage() { echo "usage: qwen-loop-drive.sh --repo DIR --base REV (--packet FILE | --from-plan DIR | --from-diff DIR) [--gate-file FILE] [--out DIR] [--planner-model M] [--impl-model M] [--reviewer-model M] [--retro-model M] [--max-fix-rounds N] [--no-closure-gate] [--fast-check CMD] [--guide-check CMD]" >&2; exit 2; }

repo="" base="" packet="" from_plan="" from_diff="" gate_file="" out=""
planner_model="qwen-local/qwen4-35b-a3b#high" impl_model="qwen-local/qwen4-35b-a3b"
reviewer_model="qwen-local/qwen4-35b-a3b#high" retro_model="qwen-local/qwen4-35b-a3b#high"
max_fix=2 closure_gate=1 fast_check="" guide_check=""
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) repo="${2:?}"; shift 2 ;;
    --base) base="${2:?}"; shift 2 ;;
    --packet) packet="${2:?}"; shift 2 ;;
    --from-plan) from_plan="${2:?}"; shift 2 ;;
    --from-diff) from_diff="${2:?}"; shift 2 ;;
    --gate-file) gate_file="${2:?}"; shift 2 ;;
    --out) out="${2:?}"; shift 2 ;;
    --planner-model) planner_model="${2:?}"; shift 2 ;;
    --impl-model) impl_model="${2:?}"; shift 2 ;;
    --reviewer-model) reviewer_model="${2:?}"; shift 2 ;;
    --retro-model) retro_model="${2:?}"; shift 2 ;;
    --max-fix-rounds) max_fix="${2:?}"; shift 2 ;;
    --no-closure-gate) closure_gate=0; shift ;;
    --fast-check) fast_check="${2:?}"; shift 2 ;;
    --guide-check) guide_check="${2:?}"; shift 2 ;;
    *) echo "unknown flag '$1'" >&2; usage ;;
  esac
done
[ -n "$repo" ] && [ -n "$base" ] || usage
modes=0; [ -n "$packet" ] && modes=$((modes+1)); [ -n "$from_plan" ] && modes=$((modes+1)); [ -n "$from_diff" ] && modes=$((modes+1))
[ "$modes" -eq 1 ] || { echo "exactly one of --packet, --from-plan, --from-diff" >&2; usage; }
[ -n "$from_plan" ] || [ -n "$from_diff" ] || [ -n "$gate_file" ] || { echo "full mode needs --gate-file (Gate 1 amendments)" >&2; usage; }
cd "$repo"
head_sha="$(git rev-parse HEAD)"
[ "$head_sha" = "$(git rev-parse "$base")" ] || { echo "repo HEAD $head_sha is not base $base; check out the base first (the run commits on top of it)" >&2; exit 2; }
base_sha="$head_sha"
OPENCODE_BIN="${OPENCODE_BIN:-opencode}"
TIMEOUT_S="${QWEN_LOOP_DRIVE_TIMEOUT:-1800}"
[ -n "$out" ] || out="/tmp/opencode/qwen-loop-runs/$(date +%Y%m%d-%H%M)-drive"
mkdir -p "$out"
printf '%s\n' "$out" > "$out/.path"

now() { date +%s; }
hash_of() { sha256sum "$1" | cut -d' ' -f1; }

manifest_add() { # stage agent model effort duration verdict note ; IN_FILES/OUT_FILES colon-separated (may be empty)
  python3 - "$out/manifest.json" "$1" "$2" "$3" "$4" "$5" "$6" "$7" <<'PY'
import hashlib, json, os, sys
path, stage, agent, model, effort, dur, verdict, note = sys.argv[1:9]
def entries(key):
    raw = os.environ.get(key, "")
    out = []
    for f in filter(None, raw.split(":")):
        out.append({"path": f, "sha256": hashlib.sha256(open(f, "rb").read()).hexdigest()})
    return out
m = []
if os.path.exists(path):
    with open(path) as fh:
        m = json.load(fh)
m.append({"stage": stage, "agent": agent, "model": model, "effort": effort,
          "duration_s": int(dur), "attempts": int(os.environ.get("ATTEMPTS", "1")),
          "verdict": verdict, "note": note,
          "inputs": entries("IN_FILES"), "outputs": entries("OUT_FILES"),
          "base_commit": os.environ.get("BASE_SHA", "")})
with open(path, "w") as fh:
    json.dump(m, fh, indent=2)
    fh.write("\n")
PY
}

extract_text() { # jsonl -> last text-bearing assistant message
  python3 - "$1" <<'PY'
import json, sys
texts, order = {}, []
for line in open(sys.argv[1], encoding="utf-8", errors="replace"):
    try:
        ev = json.loads(line)
    except Exception:
        continue
    part = ev.get("part") or {}
    if isinstance(part, dict) and part.get("type") == "text" and "text" in part:
        mid = part.get("messageID") or "_m"
        if mid not in texts:
            texts[mid] = []
            order.append(mid)
        texts[mid].append(part.get("text") or "")
if order:
    sys.stdout.write("".join(texts[order[-1]]))
PY
}

attempts_log="$out/attempt-log.md"
: > "$attempts_log"
dispatch() { # stage agent model promptfile outfile [validate-regex] ; sets DUR, ATTEMPTS ; 0 iff a valid text return
  local stage="$1" agent="$2" model="$3" prompt_file="$4" outfile="$5" validate="${6:-}"
  local start attempt=1 text="" valid=""
  DUR=0; ATTEMPTS=0
  while [ "$attempt" -le 3 ]; do
    ATTEMPTS="$attempt"
    start="$(now)"
    local rawf="$out/$stage.attempt$attempt.jsonl"
    local rc=0
    timeout "$TIMEOUT_S" "$OPENCODE_BIN" run --standalone --auto --format json --agent "$agent" --model "$model" "$(cat "$prompt_file")" >"$rawf" 2>"$out/$stage.attempt$attempt.stderr.txt" || rc=$?
    DUR=$(( DUR + $(now) - start ))
    text="$(extract_text "$rawf")"
    valid="ok"
    if [ -z "$(printf '%s' "$text" | tr -d '[:space:]')" ]; then
      valid="empty"
    elif [ -n "$validate" ] && ! printf '%s' "$text" | grep -qE "$validate"; then
      valid="invalid"
    fi
    printf '%s | %s | attempt %s | rc=%s | dur=%ss | text_chars=%s | %s\n' "$(date +%H:%M:%S)" "$stage" "$attempt" "$rc" "$DUR" "${#text}" "$valid" >> "$attempts_log"
    if [ "$valid" = "ok" ]; then
      printf '%s' "$text" > "$outfile"
      export ATTEMPTS
      return 0
    fi
    attempt=$((attempt+1))
  done
  export ATTEMPTS
  return 4
}

run_check() { # name cmd-string -> $out/<name>.log with exit line; returns the check's exit code
  local name="$1"; shift
  local logf="$out/$name.log"
  set +e
  ( eval "$*" ) > "$logf" 2>&1
  local rc=$?
  set -e
  echo "exit=$rc" >> "$logf"
  return "$rc"
}

# ---------- Stage 0: packet ----------
stage0_start="$(now)"
export BASE_SHA="$base_sha"
if [ -n "$from_plan" ]; then
  [ -f "$from_plan/plan.md" ] && [ -f "$from_plan/manifest.json" ] || { echo "--from-plan needs plan.md + manifest.json in $from_plan" >&2; exit 2; }
  IN_FILES="$from_plan/manifest.json:$from_plan/plan.md" OUT_FILES="" \
    manifest_add "replay-plan" "driver" "-" "-" 0 "from=$from_plan" "frozen plan reused; Stages 1-2 skipped"
  cp "$from_plan/plan.md" "$out/plan.md"
  [ -f "$from_plan/plan-review.md" ] && cp "$from_plan/plan-review.md" "$out/frozen-plan-review.md"
  mode="plan"
elif [ -n "$from_diff" ]; then
  [ -f "$from_diff/diff.patch" ] && [ -f "$from_diff/manifest.json" ] || { echo "--from-diff needs diff.patch + manifest.json in $from_diff" >&2; exit 2; }
  head_expect="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["head_commit"])' "$from_diff/manifest.json")"
  [ "$head_sha" = "$head_expect" ] || { echo "repo HEAD is not the frozen diff's head ($head_expect); check it out for a diff replay" >&2; exit 2; }
  IN_FILES="$from_diff/manifest.json:$from_diff/diff.patch" OUT_FILES="" \
    manifest_add "replay-diff" "driver" "-" "-" 0 "from=$from_diff" "frozen diff reused; Stages 1-3 skipped"
  cp "$from_diff/diff.patch" "$out/diff.patch"
  mode="diff"
else
  cp "$packet" "$out/packet.txt"
  mode="full"
  IN_FILES="$out/packet.txt" OUT_FILES="$out/packet.txt" \
    manifest_add "0-packet" "driver" "-" "-" "$(( $(now) - stage0_start ))" "attempts=1" "packet copied; base $base_sha"
fi
origin_url="$(git remote get-url origin 2>/dev/null || true)"
repo_slug="$(printf '%s' "$origin_url" | sed -nE 's#.*github\.com[:/]([^/]+/[^/]+?)(\.git)?$#\1#p')"
[ -n "$repo_slug" ] || repo_slug="unknown-local"
ENV_FACTS="Environment facts: pre-commit's check-standards hook fails on local-path origins ('cannot tell which repo . is') — environmental, not your change; verify with: pre-commit run --files <changed-files> --repo $repo_slug (when the hook fails that way) and say so in your report."
[ -n "$fast_check" ] || { echo "--fast-check is required (the targeted shard command, e.g. 'SHARD=dm bash scripts/tests/brand.test.sh')" >&2; exit 2; }

# ---------- Stages 1-2: plan + plan review (full mode) ----------
if [ "$mode" = "full" ]; then
  cat > "$out/stage1-prompt.txt" <<EOF
STAGE:planner
You are the planner. Plan the work described in $out/packet.txt (read it first, and explore this repo read-only as the plan needs). Return the plan as your final text message in the format your system prompt prescribes. Do not edit any file.
EOF
  dispatch "1-plan" "planner" "$planner_model" "$out/stage1-prompt.txt" "$out/plan.md" '^## .*T[0-9]+' || { echo "planner dispatch failed after $ATTEMPTS attempts" >&2; exit 4; }
  IN_FILES="$out/packet.txt" OUT_FILES="$out/plan.md" \
    manifest_add "1-plan" "planner" "$planner_model" "agent-variant" "$DUR" "attempts=$ATTEMPTS" "plan written verbatim from dispatch return"

  cat > "$out/stage2-prompt.txt" <<EOF
STAGE:plan-review
Review the plan at $out/plan.md against the goal and contract in $out/packet.txt, read-only. Explore this repo as needed to verify the plan's claims. Return your findings as your final text message, each with an id (P-1, P-2, ...), a severity (blocker, major, minor, nit), a location, a claim, and the smallest fix. Do not edit any file.
EOF
  dispatch "2-plan-review" "reviewer-spec" "$reviewer_model" "$out/stage2-prompt.txt" "$out/plan-review.md" '(spec|P)-[0-9]+ — (blocker|major|minor|nit)|no blockers' || { echo "plan review dispatch failed after $ATTEMPTS attempts" >&2; exit 4; }
  IN_FILES="$out/packet.txt:$out/plan.md" OUT_FILES="$out/plan-review.md" \
    manifest_add "2-plan-review" "reviewer-spec" "$reviewer_model" "agent-variant" "$DUR" "attempts=$ATTEMPTS" "plan review verbatim from dispatch return"
fi

# ---------- Gate 1 ----------
if [ "$mode" = "full" ]; then
  {
    printf -- '---\n\n## Gate decisions (operator)\n\n'
    cat "$gate_file"
  } >> "$out/plan.md"
  IN_FILES="$out/plan.md:$gate_file" OUT_FILES="$out/plan.md" \
    manifest_add "gate1" "operator" "-" "-" 0 "gate-file=$gate_file" "amendments appended to the run plan copy; baseline plan untouched"
fi

# ---------- Stage 3: implement (full + plan-replay modes) ----------
criteria_file="$out/criteria.txt"; : > "$criteria_file"
if [ "$mode" = "diff" ]; then
  plan_ref="$(python3 - "$from_diff/manifest.json" <<'PY'
import json, sys
from pathlib import Path
m = json.load(open(sys.argv[1]))
for i in m.get("inputs", []):
    if str(i.get("path", "")).endswith("plan.md"):
        print((Path(sys.argv[1]).parent / i["path"]).resolve())
        break
PY
)"
  [ -n "$plan_ref" ] && [ -f "$plan_ref" ] || { echo "diff manifest references no readable plan.md in inputs" >&2; exit 2; }
  grep -E '^[[:space:]]*- \[ \]' "$plan_ref" > "$criteria_file" || true
else
  # split the plan into preamble (gate block) + per-task sections
  python3 - "$out/plan.md" "$out" <<'PY'
import re, sys
from pathlib import Path
text = Path(sys.argv[1]).read_text()
out = Path(sys.argv[2])
parts = re.split(r'(?m)^(## .*?T\d+\b.*)$', text)
preamble = parts[0]
Path(out / "gate-preamble.md").write_text(preamble)
n = 0
for i in range(1, len(parts), 2):
    n += 1
    Path(out / f"task-{n:02d}.md").write_text(parts[i] + (parts[i+1] if i+1 < len(parts) else ""))
print(n)
PY
  task_count=0
  for f in "$out"/task-*.md; do [ -e "$f" ] && task_count=$((task_count+1)); done
  [ "$task_count" -ge 1 ] || { echo "no task sections (## ...T<n>) found in plan" >&2; exit 4; }
  grep -hE '^[[:space:]]*- \[ \]' "$out"/task-*.md > "$criteria_file" || true
  for task in "$out"/task-*.md; do
    tname="$(basename "$task" .md)"
    cat > "$out/$tname-prompt.txt" <<EOF
STAGE:implement
Implement exactly one task of a frozen plan in this repo. First read the gate/preamble file and your task file, both in $out (gate-preamble.md and $tname.md), then:
- Test first: write the named test(s), run the targeted shard, see them fail for the right reason.
- Targeted shard for the TDD cycle: $fast_check — captured to a file under $out, grep FAIL with context from the capture; never re-run blind.
- At task end run the full tools shard once (the repo's full test command for the touched area) plus guide checks if the task names them, captured the same way. All must pass.
- Commit only the files the task names, with a clear message. Do not open a pull request. Do not push.
$ENV_FACTS
Report back: commit sha, commands run with capture results, deviations.
EOF
    head_before="$(git rev-parse HEAD)"
    dispatch "$tname" "build" "$impl_model" "$out/$tname-prompt.txt" "$out/$tname-report.md" || { echo "$tname dispatch failed after $ATTEMPTS attempts" >&2; exit 4; }
    head_after="$(git rev-parse HEAD)"
    [ "$head_before" != "$head_after" ] || { echo "$tname produced no commit" >&2; exit 4; }
    IN_FILES="$out/gate-preamble.md:$task" OUT_FILES="$out/$tname-report.md" \
      manifest_add "3-$tname" "build" "$impl_model" "session-model" "$DUR" "attempts=$ATTEMPTS commit=$head_after" "implementer dispatch"
  done
fi

# ---------- Stage 4: precheck + reviews ----------
if [ "$mode" != "diff" ]; then
  git diff "$base_sha..HEAD" > "$out/diff.patch"
fi
{
  echo "HEAD $(git rev-parse HEAD)"
  echo "--- fast check: $fast_check"
  run_check "precheck-fast" "$fast_check" && echo "fast-check exit=0" || echo "fast-check exit=$?"
  if [ -n "$guide_check" ]; then
    echo "--- guide check: $guide_check"
    run_check "precheck-guide" "$guide_check" && echo "guide-check exit=0" || echo "guide-check exit=$?"
  fi
  echo "--- named tests mentioned in plan:"
  grep -oE 'check "[^"]+"' "$out"/task-*.md "$out/plan.md" 2>/dev/null | sort -u | while IFS= read -r line; do
    name="${line#*check \"}"; name="${name%\"}"
    if grep -rqF "$name" scripts/tests/ 2>/dev/null; then echo "FOUND: $name"; else echo "MISSING: $name"; fi
  done
  echo "--- diff file list vs plan Files lists"
  git diff --name-only "$base_sha..HEAD"
} > "$out/precheck.log" 2>&1 || true

cat > "$out/stage4-spec-prompt.txt" <<EOF
STAGE:review-spec
Review the change in this repo (HEAD $(git rev-parse HEAD), base $base_sha) against the acceptance criteria in $criteria_file and the gate block in $out/gate-preamble.md if present. The diff is at $out/diff.patch; read it first, then the code and tests it touches. Current execution evidence is $out/precheck.log (stamped with HEAD); cite it. Return findings as your final text message: each with an id (spec-1, ...), severity (blocker, major, minor, nit), file:line, claim, and smallest fix. Read-only: do not edit any file, do not run anything beyond the fast check named in precheck.log if a capture is missing.
EOF
dispatch "4-review-spec" "reviewer-spec" "$reviewer_model" "$out/stage4-spec-prompt.txt" "$out/spec-review.md" 'spec-[0-9]+ — (blocker|major|minor|nit)|no findings' || { echo "spec review dispatch failed after $ATTEMPTS attempts" >&2; exit 4; }
IN_FILES="$criteria_file:$out/diff.patch:$out/precheck.log" OUT_FILES="$out/spec-review.md" \
  manifest_add "4-review-spec" "reviewer-spec" "$reviewer_model" "agent-variant" "$DUR" "attempts=$ATTEMPTS" "spec review verbatim from dispatch return"

cat > "$out/stage4-quality-prompt.txt" <<EOF
STAGE:review-quality
Review the change in this repo (HEAD $(git rev-parse HEAD), base $base_sha) for quality. The diff is at $out/diff.patch; read it first, then the code it touches, its callers and tests. Current execution evidence is $out/precheck.log (stamped with HEAD); cite it. Return findings as your final text message: each with an id (quality-1, ...), severity (blocker, major, minor, nit), file:line, claim, and smallest fix. Read-only: do not edit any file, do not run anything beyond the fast check named in precheck.log if a capture is missing.
EOF
dispatch "4-review-quality" "reviewer-quality" "$reviewer_model" "$out/stage4-quality-prompt.txt" "$out/quality-review.md" 'quality-[0-9]+ — (blocker|major|minor|nit)|no findings' || { echo "quality review dispatch failed after $ATTEMPTS attempts" >&2; exit 4; }
IN_FILES="$out/diff.patch:$out/precheck.log" OUT_FILES="$out/quality-review.md" \
  manifest_add "4-review-quality" "reviewer-quality" "$reviewer_model" "agent-variant" "$DUR" "attempts=$ATTEMPTS" "quality review verbatim from dispatch return"

findings_of() { # file prefix -> "id severity" lines
  grep -oE "\b($1)-[0-9]+ — (blocker|major|minor|nit)" "$2" 2>/dev/null | sed -E 's/ — / /' | sort -u || true
}
open_sevs="$(findings_of spec "$out/spec-review.md"; findings_of quality "$out/quality-review.md")"
open_blockmajor="$(printf '%s\n' "$open_sevs" | grep -E ' (blocker|major)$' || true)"

# ---------- Stage 5: fix rounds + closures ----------
round=0
while [ "$round" -lt "$max_fix" ] && [ -n "$open_blockmajor" ]; do
  round=$((round+1))
  cat > "$out/fix-round$round-prompt.txt" <<EOF
STAGE:fix-round-$round
Fix the open review findings below in this repo, test-first per finding (add or adjust the named test, run the targeted shard captured to a file under $out, see it fail, then fix, then re-run; full suite once at the end, captured likewise). Commit only the files you change. Do not open a pull request.
$ENV_FACTS

Targeted shard: $fast_check

--- SPEC REVIEW ---
$(cat "$out/spec-review.md")

--- QUALITY REVIEW ---
$(cat "$out/quality-review.md")

Open blocker/major findings:
$open_blockmajor
EOF
  head_before="$(git rev-parse HEAD)"
  dispatch "5-fix$round" "build" "$impl_model" "$out/fix-round$round-prompt.txt" "$out/fix$round-report.md" || { echo "fix round $round dispatch failed after $ATTEMPTS attempts" >&2; exit 4; }
  head_after="$(git rev-parse HEAD)"
  [ "$head_before" != "$head_after" ] || { echo "fix round $round produced no commit" >&2; exit 4; }
  IN_FILES="$out/spec-review.md:$out/quality-review.md" OUT_FILES="$out/fix$round-report.md" \
    manifest_add "5-fix-round$round" "build" "$impl_model" "session-model" "$DUR" "attempts=$ATTEMPTS commit=$head_after" "fix dispatch"
  git diff "$base_sha..HEAD" > "$out/diff.patch"
  # closure per axis that had findings
  for axis in spec quality; do
    ids="$(findings_of "$axis" "$out/$axis-review.md" | awk '{print $1}' | sort -u | tr '\n' ' ')"
    [ -n "$ids" ] || continue
    cat > "$out/closure-$axis-prompt.txt" <<EOF
STAGE:closure-$axis
Re-review the fix for these previously reported $axis findings in this repo (HEAD $(git rev-parse HEAD)): $ids
The updated diff is at $out/diff.patch; read it, then the code/tests it touches. For each id, verify against the current tree and say closed (with proof: file:line or test) or still open. Return your closure verdicts as your final text message, one line per id: "<id> — closed: <proof>" or "<id> — still open: <what remains>". Then report any new finding with a fresh id. Read-only.
EOF
    dispatch "closure-$axis-r$round" "reviewer-$axis" "$reviewer_model" "$out/closure-$axis-prompt.txt" "$out/closure-$axis-r$round.md" '[a-z]+-[0-9]+ — (closed|still open)' || { echo "closure $axis dispatch failed after $ATTEMPTS attempts" >&2; exit 4; }
    IN_FILES="$out/$axis-review.md:$out/diff.patch" OUT_FILES="$out/closure-$axis-r$round.md" \
      manifest_add "closure-$axis-r$round" "reviewer-$axis" "$reviewer_model" "agent-variant" "$DUR" "attempts=$ATTEMPTS" "closure verdicts verbatim from dispatch return"
  done
  # recompute still-open blocker/major from the latest closure reports (+ initial findings not covered)
  still_open=""
  for axis in spec quality; do
    cfile="$(find "$out" -maxdepth 1 -name "closure-$axis-r*.md" -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -1 | cut -d' ' -f2-)"
    [ -n "$cfile" ] || continue
    while read -r id sev; do
      case "$sev" in blocker|major)
        if ! grep -qE "${id} — closed" "$cfile"; then still_open="${still_open}${id}:"; fi ;;
      esac
    done <<INNER
$(findings_of "$axis" "$out/$axis-review.md")
INNER
  done
  open_blockmajor="$still_open"
  if [ -z "$open_blockmajor" ]; then break; fi
done

# ---------- Stage 6: closure gate + report ----------
if [ -f "$out/spec-review.md" ] && ! grep -qE 'spec-[0-9]+ — (blocker|major)' "$out/spec-review.md"; then
  IN_FILES="$out/spec-review.md" OUT_FILES="$out/spec-review.md" \
    manifest_add "closure-spec-initial" "driver" "-" "-" 0 "verdict=initial-review" "no blocker/major in initial spec review; its verdict is the closure record"
fi
if [ -f "$out/quality-review.md" ] && ! grep -qE 'quality-[0-9]+ — (blocker|major)' "$out/quality-review.md"; then
  IN_FILES="$out/quality-review.md" OUT_FILES="$out/quality-review.md" \
    manifest_add "closure-quality-initial" "driver" "-" "-" 0 "verdict=initial-review" "no blocker/major in initial quality review; its verdict is the closure record"
fi
if [ "$closure_gate" -eq 1 ]; then
  gate_ok=1
  python3 - "$out/manifest.json" <<'PY' || gate_ok=0
import json, sys
m = json.load(open(sys.argv[1]))
stages = [str(e.get("stage", "")) for e in m]
missing = [ax for ax in ("spec", "quality") if not any(s.startswith(f"closure-{ax}") for s in stages)]
if missing:
    print(f"closure gate: no closure entry for axis(es): {', '.join(missing)}", file=sys.stderr)
    sys.exit(3)
PY
  if [ "$gate_ok" -ne 1 ]; then echo "Stage 6 refused: closure entries missing (see manifest). Re-run with --no-closure-gate to record a deviation instead." >&2; exit 3; fi
fi

write_summary() {
{
  echo "# Qwen-loop drive report"
  echo
  echo "- Repo: $repo"
  echo "- Base: $base_sha"
  echo "- Head: $(git rev-parse HEAD)"
  echo "- Run dir: $out"
  echo "- Closure gate: $([ "$closure_gate" -eq 1 ] && echo enforced || echo waived by --no-closure-gate)"
  echo
  echo "## Stages"
  echo
  echo "| stage | agent | model | duration_s | verdict/note |"
  echo "|---|---|---|---|---|"
  python3 - "$out/manifest.json" <<'PY'
import json, sys
for e in json.load(open(sys.argv[1])):
    note = str(e.get("verdict", "")) + str(e.get("note", ""))
    print(f"| {e.get('stage')} | {e.get('agent')} | {e.get('model')} | {e.get('duration_s')} | {note[:80]} |")
PY
  echo
  echo "## Diff stat (base..HEAD)"
  echo
  git diff --stat "$base_sha..HEAD" | sed 's/^/    /'
  echo
  echo "## Open blocker/major residuals"
  echo
  if [ -n "$open_blockmajor" ]; then printf '%s\n' "$open_blockmajor"; else echo "none"; fi
} > "$out/summary.md"
}

write_summary

# ---------- Stage 7: retro ----------
{
  echo "# Retro packet"
  echo
  cat "$out/summary.md"
  echo
  echo "Review reports: $out/spec-review.md $out/quality-review.md"
  echo "Plan: $out/plan.md (full/replay-plan modes) or the plan referenced by the diff manifest (diff mode)."
} > "$out/retro-input.md"
cat > "$out/stage7-prompt.txt" <<EOF
STAGE:retro
Write the retrospective for the loop run packed in $out/retro-input.md and $out/summary.md (read both, plus the review reports they name). Return the report as your final text message. Read-only.
EOF
if dispatch "7-retro" "retro" "$retro_model" "$out/stage7-prompt.txt" "$out/retro.md" '[Cc]andidate'; then
  IN_FILES="$out/retro-input.md:$out/summary.md" OUT_FILES="$out/retro.md" \
    manifest_add "7-retro" "retro" "$retro_model" "agent-variant" "$DUR" "attempts=$ATTEMPTS" "retro verbatim from dispatch return"
else
  echo "retro dispatch failed after $ATTEMPTS attempts; run is complete without it" >&2
  IN_FILES="$out/retro-input.md" OUT_FILES="" \
    manifest_add "7-retro" "retro" "$retro_model" "agent-variant" 0 "attempts=$ATTEMPTS" "FAILED after retries; run complete without retro"
fi
write_summary
echo "run dir: $out"
echo "summary: $out/summary.md"
