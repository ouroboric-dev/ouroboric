#!/usr/bin/env bash
# Each check is a condition string run by eval: $rc and the helpers are read there, so
# the linter cannot see them used.
# shellcheck disable=SC2016,SC2034,SC2329
# Tests for qwen-loop-drive.sh.   scripts/tests/qwen-loop-drive.test.sh
# A fake opencode stands in for the real CLI: it records calls, answers by the STAGE: marker in the
# prompt (plan text, findings, closures), makes real commits for implement/fix stages, and can return
# an empty first return for the planner retry test. No server, no network, no model.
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
has() { grep -q -F -- "$1" "$T/out"; }
manifest_has() { python3 -c "
import json,sys
m=json.load(open(sys.argv[1]))
sys.exit(0 if any(sys.argv[2] in str(e.get('stage','')) for e in m) else 1)" "$1" "$2"; }
manifest_field() { python3 -c "
import json,sys
m=json.load(open(sys.argv[1]))
for e in m:
    if sys.argv[2] in str(e.get('stage','')):
        print(e.get(sys.argv[3],''))
        sys.exit(0)
sys.exit(1)" "$1" "$2" "$3"; }

mkdir -p "$T/bin" "$T/state"
cat > "$T/bin/opencode" <<'PYEOF'
#!/usr/bin/env python3
import json, os, re, subprocess, sys
args = sys.argv[1:]
state = os.environ["FAKE_STATE"]
with open(os.path.join(state, "calls.log"), "a") as fh:
    fh.write(json.dumps(args) + "\n")
prompt = args[-1] if args else ""
def emit(text):
    print(json.dumps({"type": "step_start", "part": {}}))
    if text:
        print(json.dumps({"type": "text", "part": {"type": "text", "messageID": "m1", "text": text}}))
    print(json.dumps({"type": "step_finish", "part": {"tokens": {"input": 1, "output": 1}, "modelID": "fake"}}))
def bump(name):
    p = os.path.join(state, name)
    n = int(open(p).read()) if os.path.exists(p) else 0
    open(p, "w").write(str(n + 1))
    return n + 1
def commit(msg):
    with open("impl.txt", "a") as fh:
        fh.write(msg + "\n")
    subprocess.run(["git", "add", "impl.txt"], check=True)
    subprocess.run(["git", "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "-q", "-m", msg], check=True)
if "STAGE:planner" in prompt:
    if os.environ.get("FAKE_EMPTY_PLANNER") == "1" and bump("planner-count") == 1:
        emit("")
    else:
        emit("# Plan\n\n## dm-T001: first task\n\n- **Files:** `impl.txt`\n- [ ] criterion one works\n  - [ ] indented criterion works\n- **Named test:** check \"t001 works\"\n\n## dm-T002: second task\n\n- **Files:** `impl.txt`\n- [ ] criterion two works\n- **Named test:** check \"t002 works\"\n")
elif "STAGE:plan-review" in prompt:
    emit("P-1 — minor — plan looks fine")
elif "STAGE:implement" in prompt:
    m = re.search(r"(T\d+)", prompt)
    commit(f"fake implement {m.group(1) if m else 'task'}")
    emit("implemented and committed")
elif "STAGE:fix-round" in prompt:
    commit("fake fix")
    emit("fixed and committed")
elif "STAGE:closure-" in prompt:
    ids = list(dict.fromkeys(re.findall(r"\b(?:spec|quality)-\d+\b", prompt)))
    lines = []
    for i in ids:
        if os.environ.get("FAKE_CLOSURE_STILL_OPEN") == "1" and i == "spec-1":
            lines.append(f"{i} — still open: nope")
        else:
            lines.append(f"{i} — closed: impl.txt proof")
    if os.environ.get("FAKE_CLOSURE_NEW_MAJOR") == "1" and "quality findings" in prompt:
        lines.append("quality-9 — major — brand new problem found at closure")
    emit("\n".join(lines) if lines else "no ids to close")
elif "STAGE:review-spec" in prompt:
    if os.environ.get("FAKE_EMPTY_SPEC") == "1" and bump("spec-empty-count") == 1:
        emit("")
    elif os.environ.get("FAKE_FRAGMENT_SPEC") == "1" and bump("spec-frag-count") == 1:
        emit("working on it — more checks to run before filing")
    elif os.environ.get("FAKE_BOLD_SPEC") == "1":
        emit("**spec-1** — **major** — bold thing is wrong")
    else:
        emit("spec-1 — major — thing is wrong\nspec-2 — minor — other thing")
elif "STAGE:review-quality" in prompt:
    emit("quality-1 — minor — nit-ish")
elif "STAGE:retro" in prompt:
    emit("retro candidates: none worth doing")
else:
    emit("unhandled stage")
PYEOF
chmod +x "$T/bin/opencode"
export OPENCODE_BIN="$T/bin/opencode" FAKE_STATE="$T/state"

mkrepo() {
  local r="$1"
  git init -q -b main "$r"
  git -C "$r" config user.name t; git -C "$r" config user.email t@example.com
  echo base > "$r/base.txt"; git -C "$r" add -A; git -C "$r" commit -q -m base
  git -C "$r" rev-parse HEAD
}
GOAL="$T/packet.txt"; echo "Goal: build the thing. Checks: true." > "$GOAL"
GATE="$T/gate.txt"; echo "Gate decisions: go as proposed." > "$GATE"

# --- full mode, happy path with one empty planner return ---
R1="$T/r1"; BASE1="$(mkrepo "$R1")"
FAKE_EMPTY_PLANNER=1 run bash "$S/qwen-loop-drive.sh" --repo "$R1" --base "$BASE1" --packet "$GOAL" --gate-file "$GATE" \
  --out "$T/run1" --fast-check true --guide-check true --tools-check true
check "full mode exits 0 after planner empty retry" eval '[ $rc -eq 0 ]'
check "manifest records planner attempts=2" eval '[ "$(manifest_field "$T/run1/manifest.json" 1-plan attempts)" = "2" ]'
check "manifest has implementation, reviews, closure and retro stages" eval \
  'manifest_has "$T/run1/manifest.json" 3-task-01 && manifest_has "$T/run1/manifest.json" 4-review-spec && manifest_has "$T/run1/manifest.json" closure-spec-r1 && manifest_has "$T/run1/manifest.json" 7-retro'
check "manifest durations are non-negative ints" eval 'python3 -c "
import json,sys
m=json.load(open(sys.argv[1]))
sys.exit(0 if all(isinstance(e.get(\"duration_s\"), int) and e[\"duration_s\"] >= 0 for e in m) else 1)" "$T/run1/manifest.json"'
check "summary and retro written" eval '[ -f "$T/run1/summary.md" ] && [ -f "$T/run1/retro.md" ]'
check "fake implementer commits landed (2 tasks + 1 fix)" eval '[ "$(git -C "$R1" rev-list --count "$BASE1..HEAD")" = 3 ]'
check "criteria.txt includes indented plan criteria" eval 'grep -q "indented criterion works" "$T/run1/criteria.txt"'
check "precheck.log stamps the reviewed HEAD, not the base" eval \
  'head -1 "$T/run1/precheck.log" | grep -qE "^HEAD [0-9a-f]{40}$" && ! head -1 "$T/run1/precheck.log" | grep -q "$BASE1"'
check "implementer prompt carries the check-layers env fact" eval 'grep -q "check-layers fails on a local-path origin" "$T/run1/task-01-prompt.txt" && grep -q "SKIP=check-layers pre-commit run --files" "$T/run1/task-01-prompt.txt"'
check "env facts say that check-layers did not run, and name no unknown flag" eval 'grep -q "say in your report that check-layers did not run" "$T/run1/env-facts.md" && ! grep -qe "--repo" "$T/run1/env-facts.md"'
check "precheck log records per-check durations" eval 'grep -qE "fast-check dur=[0-9]+s" "$T/run1/precheck.log" && grep -qE "tools-check dur=[0-9]+s" "$T/run1/precheck.log"'
check "implementer prompt forbids the full suite inside the dispatch" eval 'grep -q "Do NOT run the full suite" "$T/run1/task-01-prompt.txt"'
check "review prompts state the shell boundary" eval 'grep -q "Shell is denied" "$T/run1/stage4-spec-prompt.txt" && grep -q "Shell is denied" "$T/run1/stage4-quality-prompt.txt" && grep -q "Shell is denied" "$T/run1/stage7-prompt.txt"'
check "spec prompt states gate-over-task criteria hierarchy" eval 'grep -q "gate block wins" "$T/run1/stage4-spec-prompt.txt"'
check "precheck.log includes the harness tools check" eval 'grep -q "tools check" "$T/run1/precheck.log" && grep -qE "tools-check .*exit=0" "$T/run1/precheck.log"'
check "fix round recaptures harness checks at the fixed HEAD" eval '[ -f "$T/run1/fix1-precheck.log" ] && head -1 "$T/run1/fix1-precheck.log" | grep -q "$(git -C "$R1" rev-parse HEAD)" && grep -q "fix1-precheck.log" "$T/run1/closure-spec-prompt.txt"'
check "summary reports tier and final harness checks" eval 'grep -q "Tier: m" "$T/run1/summary.md" && grep -q "Latest checks:" "$T/run1/summary.md" && grep -q "tools=0" "$T/run1/summary.md"'
check "fix round prompt carries the packet goal and requirements" eval 'grep -q "build the thing" "$T/run1/fix-round1-prompt.txt" && grep -q "REQUIREMENTS" "$T/run1/fix-round1-prompt.txt"'
check "fix round manifest inputs include the packet" eval 'python3 -c "
import json,sys
m=json.load(open(sys.argv[1]))
e=[x for x in m if x.get(\"stage\")==\"5-fix-round1\"][0]
sys.exit(0 if any(str(i.get(\"path\",\"\")).endswith(\"packet.txt\") for i in e.get(\"inputs\",[])) else 1)" "$T/run1/manifest.json"'
check "fix round prompt orders the red before source edits" eval 'grep -q "final test text before the red" "$T/run1/fix-round1-prompt.txt" && grep -q "re-capture the red" "$T/run1/fix-round1-prompt.txt"'
check "harness check logs stamp pwd, HEAD and tree status" eval 'head -1 "$T/run1/precheck-fast.log" | grep -q "^pwd=" && grep -qE "^HEAD [0-9a-f]{40}$" "$T/run1/precheck-fast.log" && grep -q -- "--- git status --porcelain" "$T/run1/precheck-fast.log"'
check "implementer and fix prompts require stamped captures" eval 'grep -q "git status --porcelain" "$T/run1/task-01-prompt.txt" && grep -q "git status --porcelain" "$T/run1/fix-round1-prompt.txt"'
check "manifest precheck entries record per-check durations" eval 'python3 -c "
import json,sys
m=json.load(open(sys.argv[1]))
e=[x for x in m if x.get(\"stage\")==\"4-precheck\"][0]
c=e.get(\"checks\",{})
sys.exit(0 if isinstance(c.get(\"fast\",{}).get(\"dur_s\"),int) and c.get(\"fast\",{}).get(\"exit\")==0 and isinstance(c.get(\"tools\",{}).get(\"dur_s\"),int) else 1)" "$T/run1/manifest.json"'

# --- closure gate: findings present, zero fix rounds -> refuse Stage 6 ---
R2="$T/r2"; BASE2="$(mkrepo "$R2")"
run bash "$S/qwen-loop-drive.sh" --repo "$R2" --base "$BASE2" --packet "$GOAL" --gate-file "$GATE" \
  --out "$T/run2" --fast-check true --max-fix-rounds 0
check "closure gate refuses with exit 3 when a major is unclosed" eval '[ $rc -eq 3 ] && has "closure gate" && [ ! -f "$T/run2/summary.md" ]'

# --- closure gate waived explicitly ---
R3="$T/r3"; BASE3="$(mkrepo "$R3")"
run bash "$S/qwen-loop-drive.sh" --repo "$R3" --base "$BASE3" --packet "$GOAL" --gate-file "$GATE" \
  --out "$T/run3" --fast-check true --max-fix-rounds 0 --no-closure-gate
check "--no-closure-gate completes and writes the summary" eval '[ $rc -eq 0 ] && [ -f "$T/run3/summary.md" ]'

# --- replay-from-plan skips planner and plan review ---
B="$T/baseline"; mkdir -p "$B"
cat > "$B/plan.md" <<'EOF'
# Frozen plan

## Gate decisions (operator)

Go as proposed.

## dm-T001: only task

- **Files:** `impl.txt`
- [ ] criterion one works
EOF
echo '{}' > "$B/manifest.json"
echo "old review" > "$B/plan-review.md"
R4="$T/r4"; BASE4="$(mkrepo "$R4")"
calls_before="$(wc -l < "$FAKE_STATE/calls.log")"
run bash "$S/qwen-loop-drive.sh" --repo "$R4" --base "$BASE4" --from-plan "$B" \
  --out "$T/run4" --fast-check true
check "replay-from-plan exits 0" eval '[ $rc -eq 0 ]'
check "replay made no planner or plan-review dispatch" eval \
  '! tail -n +"$((calls_before+1))" "$FAKE_STATE/calls.log" | grep -q "STAGE:planner" && ! tail -n +"$((calls_before+1))" "$FAKE_STATE/calls.log" | grep -q "STAGE:plan-review"'
check "replay manifest records the reuse" eval 'manifest_has "$T/run4/manifest.json" replay-plan'
check "plain M replay skips retro when no anomaly occurred" eval '[ "$(manifest_field "$T/run4/manifest.json" 7-retro verdict)" = "verdict=skipped-tier-m" ]'
check "replay fix round carries the frozen plan, not a packet" eval 'grep -q "criterion one works" "$T/run4/fix-round1-prompt.txt" && ! grep -q "packet.txt" "$T/run4/fix-round1-prompt.txt"'
check "replay fix round manifest inputs include the plan" eval 'python3 -c "
import json,sys
m=json.load(open(sys.argv[1]))
e=[x for x in m if x.get(\"stage\")==\"5-fix-round1\"][0]
sys.exit(0 if any(str(i.get(\"path\",\"\")).endswith(\"plan.md\") for i in e.get(\"inputs\",[])) else 1)" "$T/run4/manifest.json"'

# --- fragmentary spec return retries instead of passing as success ---
R6="$T/r6"; BASE6="$(mkrepo "$R6")"
FAKE_FRAGMENT_SPEC=1 run bash "$S/qwen-loop-drive.sh" --repo "$R6" --base "$BASE6" --packet "$GOAL" --gate-file "$GATE" \
  --out "$T/run6" --fast-check true
check "fragment spec return retries and records attempts=2" eval '[ $rc -eq 0 ] && [ "$(manifest_field "$T/run6/manifest.json" 4-review-spec attempts)" = "2" ]'
check "attempt log marks the fragment invalid" eval 'grep -q "4-review-spec | attempt 1" "$T/run6/attempt-log.md" && grep -q "invalid" "$T/run6/attempt-log.md"'

# --- empty criteria extraction falls back to the plan explicitly ---
B2="$T/baseline-no-criteria"; mkdir -p "$B2"
cat > "$B2/plan.md" <<'EOF'
# Frozen plan without checkbox criteria

## Gate decisions (operator)

Go as proposed.

## dm-T001: only task

- **Files:** `impl.txt`
- Acceptance is described in prose in this task section.
EOF
echo '{}' > "$B2/manifest.json"
echo "old review" > "$B2/plan-review.md"
R7="$T/r7"; BASE7="$(mkrepo "$R7")"
run bash "$S/qwen-loop-drive.sh" --repo "$R7" --base "$BASE7" --from-plan "$B2" \
  --out "$T/run7" --fast-check true
check "empty criteria run completes with an explicit plan fallback" eval '[ $rc -eq 0 ] && [ ! -s "$T/run7/criteria.txt" ] && grep -q "criteria.*empty" "$T/run7/stage4-spec-prompt.txt" && grep -q "plan.md" "$T/run7/stage4-spec-prompt.txt"'

# --- scope x risk: high risk bumps S to M, so quality review runs ---
R8="$T/r8"; BASE8="$(mkrepo "$R8")"
run bash "$S/qwen-loop-drive.sh" --repo "$R8" --base "$BASE8" --packet "$GOAL" --gate-file "$GATE" \
  --out "$T/run8" --fast-check true --tools-check true --tier s --risk high
check "high risk bumps tier S to M and runs quality review" eval '[ $rc -eq 0 ] && [ -f "$T/run8/quality-review.md" ] && grep -q "Tier: m (requested s, risk high)" "$T/run8/summary.md"'

# --- tier S: plan/quality reviews and retro skipped; tools failure stays visible ---
R9="$T/r9"; BASE9="$(mkrepo "$R9")"
run bash "$S/qwen-loop-drive.sh" --repo "$R9" --base "$BASE9" --packet "$GOAL" --gate-file "$GATE" \
  --out "$T/run9" --fast-check true --tools-check false --tier s
check "tier S skips plan and quality reviews but reports tools failure" eval '[ $rc -eq 0 ] && [ ! -f "$T/run9/plan-review.md" ] && [ ! -f "$T/run9/quality-review.md" ] && grep -q "tools=1" "$T/run9/summary.md" && grep -q "tools-check" "$T/run9/summary.md"'

# --- bold markdown finding ids/severities validate and parse ---
R10="$T/r10"; BASE10="$(mkrepo "$R10")"
FAKE_BOLD_SPEC=1 run bash "$S/qwen-loop-drive.sh" --repo "$R10" --base "$BASE10" --packet "$GOAL" --gate-file "$GATE" \
  --out "$T/run10" --fast-check true
check "bold spec findings pass validation, trigger fix and closure" eval '[ $rc -eq 0 ] && manifest_has "$T/run10/manifest.json" closure-spec-r1 && grep -q "5-fix1-precheck" "$T/run10/summary.md"'

# --- replay-from-diff starts at reviews with --base as the original base ---
R11="$T/r11"; BASE11="$(mkrepo "$R11")"
echo frozen > "$R11/impl.txt"; git -C "$R11" add impl.txt; git -C "$R11" -c user.name=t -c user.email=t@example.com commit -q -m frozen
HEAD11="$(git -C "$R11" rev-parse HEAD)"
B11="$T/baseline-diff"; mkdir -p "$B11"
git -C "$R11" diff "$BASE11..$HEAD11" > "$B11/diff.patch"
printf '{"head_commit":"%s","inputs":[{"path":"%s/plan.md"}]}\n' "$HEAD11" "$B" > "$B11/manifest.json"
run bash "$S/qwen-loop-drive.sh" --repo "$R11" --base "$BASE11" --from-diff "$B11" \
  --out "$T/run11" --fast-check true
check "replay-from-diff exits 0, closes spec, summary diffs from original base" eval '[ $rc -eq 0 ] && manifest_has "$T/run11/manifest.json" closure-spec-r1 && grep -q "impl.txt" "$T/run11/summary.md"'
check "replay-from-diff extracts the gate preamble into the spec packet" eval '[ -f "$T/run11/gate-preamble.md" ] && grep -q "Gate decisions" "$T/run11/gate-preamble.md"'

# --- a major filed at closure surfaces as a Stage 6 residual ---
R12="$T/r12"; BASE12="$(mkrepo "$R12")"
FAKE_CLOSURE_NEW_MAJOR=1 run bash "$S/qwen-loop-drive.sh" --repo "$R12" --base "$BASE12" --packet "$GOAL" --gate-file "$GATE" \
  --out "$T/run12" --fast-check true
check "closure-filed major appears in summary residuals" eval '[ $rc -eq 0 ] && grep -q "quality-9" "$T/run12/summary.md"'

# --- empty reviewer return retries and is logged, as the planner's does ---
R13="$T/r13"; BASE13="$(mkrepo "$R13")"
FAKE_EMPTY_SPEC=1 run bash "$S/qwen-loop-drive.sh" --repo "$R13" --base "$BASE13" --packet "$GOAL" --gate-file "$GATE" \
  --out "$T/run13" --fast-check true
check "empty reviewer return retries and records attempts=2" eval '[ $rc -eq 0 ] && [ "$(manifest_field "$T/run13/manifest.json" 4-review-spec attempts)" = "2" ]'
check "attempt log marks the empty reviewer return" eval 'grep -q "4-review-spec | attempt 1" "$T/run13/attempt-log.md" && grep -q "| empty" "$T/run13/attempt-log.md"'

# --- usage guard: full mode without a gate file ---
R5="$T/r5"; BASE5="$(mkrepo "$R5")"
run bash "$S/qwen-loop-drive.sh" --repo "$R5" --base "$BASE5" --packet "$GOAL" --fast-check true
check "full mode without --gate-file exits 2" eval '[ $rc -eq 2 ] && has "gate-file"'

echo "failures: $fail"
exit "$fail"
