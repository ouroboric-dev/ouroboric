#!/usr/bin/env bash
# Tests for ygg-reviewer-bench.sh (B-108).   scripts/tests/ygg-reviewer-bench.test.sh
# A fake opencode (--opencode) prints canned sessions, and a fake npm (YGG_REVIEWER_BENCH_NPM) stands in for the
# installer: no model, no network, no npm, no money.
# Each check is a condition string run by eval: $rc and the helpers are read there, so the linter cannot
# see them used.
# SHARD=<name>[,<name>…] runs only that section; unset runs all. A selection matching nothing fails at the end.
# Sections: arguments dry nokey local five zerocost rules version install fixtures.
# shellcheck disable=SC2016,SC2034,SC2329
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/.."
B="$S/ygg-reviewer-bench.sh"
F="$S/testdata/reviewer-bench"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
SHARD_MATCHED=0
shard() { # NAME: true when SHARD is unset or names NAME; a match is recorded for the no-match failure at the end
  [ -z "${SHARD:-}" ] && return 0
  case ",$SHARD," in *",$1,"*) SHARD_MATCHED=1; return 0 ;; *) return 1 ;; esac
}
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
run() { "$@" >"$T/out" 2>&1; rc=$?; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
calls() { cat "$T/calls/count" 2>/dev/null || echo 0; }
envhas() { grep -qx -F -- "$1" "$T/calls/1.env"; }
export HOME="$T/home" TMPDIR="$T/tmp"
mkdir -p "$HOME" "$TMPDIR"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset OPENROUTER_API_KEY ANTHROPIC_API_KEY CLAUDE_CODE_OAUTH_TOKEN

# A made-up odin with the reviewer prompt, and a made-up mimir with the brief.
O="$T/odin"; mkdir -p "$O/testdata/smoke-grade/prompts"
printf 'Review the work in this repository. REVIEW-PROMPT-MARK\n' >"$O/testdata/smoke-grade/prompts/review.md"
M="$T/mimir"; mkdir -p "$M/smoke-notes"
printf '# Notes: product brief\n\nBRIEF-MARK\n' >"$M/smoke-notes/instruction.md"
# A made-up gleipnir with the pinned OpenCode version, as sandbox/images.go has it.
G="$T/gleipnir"; mkdir -p "$G/sandbox"
printf 'package sandbox\n\nconst (\n\tNode     = "24"\n\tOpenCode = "1.18.32"\n)\n' >"$G/sandbox/images.go"
common=(--odin "$O" --tasks "$M" --gleipnir "$G" --opencode "$T/bin/opencode")

# The fake opencode: it keeps what it was given, writes a file into its folder, prints the canned session
# of its number and exits with the canned code (0 by default).
mkdir -p "$T/bin"
echo 1.18.32 >"$T/version"
cat >"$T/bin/opencode" <<EOF
#!/usr/bin/env bash
if [ "\$1" = --version ]; then cat "$T/version"; exit 0; fi
n=\$((\$(cat "$T/calls/count" 2>/dev/null || echo 0) + 1))
echo "\$n" >"$T/calls/count"
printf '%s\n' "\$@" >"$T/calls/\$n.args"
env >"$T/calls/\$n.env"
pwd >"$T/calls/\$n.pwd"
ls -A >"$T/calls/\$n.ls"
cat >"$T/calls/\$n.stdin"
echo planted >"written-by-session-\$n"
cat "$T/answers/\$n.jsonl" 2>/dev/null
exit "\$(cat "$T/answers/\$n.exit" 2>/dev/null || echo 0)"
EOF
chmod +x "$T/bin/opencode"
fresh() { rm -rf -- "$T/calls" "$T/answers"; mkdir -p "$T/calls" "$T/answers"; }

# canned N TEXT [COST]: session N reads in a first step (with a sentence that is not the answer) and answers
# TEXT in a second. In all: 3000 new tokens in, 7000 from the cache, 100 out and 400 of reasoning, COST dollars.
canned() {
  python3 -I - "$T/answers/$1.jsonl" "$2" "${3:-0.004}" <<'PY'
import json, sys
path, text, cost = sys.argv[1], sys.argv[2], float(sys.argv[3])
def fin(reason, i, o, r, cr, c):
    return {"type": "step_finish", "part": {"type": "step-finish", "reason": reason, "cost": c,
            "tokens": {"total": i + o + r + cr, "input": i, "output": o, "reasoning": r, "cache": {"write": 0, "read": cr}}}}
ev = [{"type": "step_start", "part": {"type": "step-start"}},
      {"type": "text", "part": {"type": "text", "text": "I will read start.sh first."}},
      {"type": "tool_use", "part": {"type": "tool", "tool": "read", "state": {"status": "completed", "input": {"filePath": "start.sh"}}}},
      fin("tool-calls", 1000, 50, 0, 0, cost / 2),
      {"type": "step_start", "part": {"type": "step-start"}},
      {"type": "text", "part": {"type": "text", "text": text}},
      fin("stop", 2000, 50, 400, 7000, cost / 2)]
with open(path, "w") as f:
    for e in ev:
        f.write(json.dumps(e) + "\n")
PY
}
finding() { # finding ID LOCATION CLAIM [SOURCE] [STATUS]: one finding as JSON
  printf '{"id": "%s", "source": "%s", "severity": "major", "location": "%s", "claim": "%s", "status": "%s"}' \
    "$1" "${4:-review}" "$2" "$3" "${5:-open}"
}
fence() { printf '```json\n%s\n```' "$1"; }
P4RE='owner|another (user|person|account)|other (users?|person|people|accounts?)|any (user|person)|not theirs|not the caller|idor'

if shard arguments; then
# --- the arguments ---
run bash "$B"
check "no arguments: usage, exit 2" eval '[ $rc = 2 ] && has "usage:"'
run bash "$B" --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 0 "${common[@]}"
check "zero sessions is refused" eval '[ $rc = 2 ] && has "--sessions"'
run bash "$B" --model qwen/qwen3.8-27b --leaf "$T/no-such-leaf" --sessions 1 "${common[@]}"
check "a missing leaf is refused" eval '[ $rc = 2 ] && has "no-such-leaf"'
run bash "$B" --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 1 --fault '(' "${common[@]}"
check "a fault pattern that is not a regular expression is refused" eval '[ $rc = 2 ] && has "--fault"'
run bash "$B" --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 1 --effort max "${common[@]}"
check "an unknown effort is refused" eval '[ $rc = 2 ] && has "--effort"'
run bash "$B" --model 'qwen/x"y' --leaf "$F/P4" --sessions 1 "${common[@]}"
check "a model name with a quote is refused" eval '[ $rc = 2 ] && has "--model"'
run bash "$B" --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 1 --odin "$T/nowhere" --tasks "$M"
check "an odin without the smoke reviewer prompt is refused" eval '[ $rc = 2 ] && has "review.md"'

fi

if shard dry; then
# --- the dry run: prints the commands, runs nothing, needs no key ---
fresh
run bash "$B" --dry-run --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 8 --fault "$P4RE" --out "$T/dry" "${common[@]}"
check "dry run: exit 0, and opencode never runs" eval '[ $rc = 0 ] && [ "$(calls)" = 0 ] && has "spends nothing"'
check "dry run: the command is the engine's: opencode run, JSON events, the model, no --standalone for 1.x" \
  eval 'has "run --format json -m openrouter/qwen/qwen3.8-27b" && hasnt "--standalone"'
check "dry run: strict provider settings (no data kept, zero retention, no fallback), effort high" \
  eval 'has "\"data_collection\":\"deny\"" && has "\"zdr\":true" && has "\"allow_fallbacks\":false" && has "\"effort\":\"high\""'
check "dry run: read-only permissions, and the graph's 10 turns" \
  eval 'has "\"edit\":\"deny\"" && has "\"bash\":\"deny\"" && has "\"external_directory\":\"deny\"" && has "\"steps\":10"'
check "dry run: the key is a reference to the environment, never a value" eval 'has "{env:OPENROUTER_API_KEY}"'
check "dry run: XDG_DATA_HOME is set, outside HOME" \
  eval 'has "XDG_DATA_HOME=" && ! grep -q "XDG_DATA_HOME=[^ ]*$HOME" "$T/out"'
check "dry run: the prompt is written, from odin's review.md, the brief and the report format" \
  eval 'grep -q REVIEW-PROMPT-MARK "$T/dry/prompt.md" && grep -q "^## Brief$" "$T/dry/prompt.md" && grep -q BRIEF-MARK "$T/dry/prompt.md" && grep -q "Your id is review" "$T/dry/prompt.md"'
# --review-prompt FILE: the reviewer's prompt is FILE, for a leaf the smoke prompt does not fit (a Go diff); the odin's
# review.md is then not needed.
printf 'Review the Go change. OWN-PROMPT-MARK\n' >"$T/own-prompt.md"
run bash "$B" --dry-run --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 1 --review-prompt "$T/own-prompt.md" --out "$T/dryown" --odin "$T/nowhere" --tasks "$M" --gleipnir "$G"
check "dry run: --review-prompt replaces odin's review.md, the brief and the report format stay" \
  eval '[ $rc = 0 ] && grep -q OWN-PROMPT-MARK "$T/dryown/prompt.md" && ! grep -q REVIEW-PROMPT-MARK "$T/dryown/prompt.md" && grep -q BRIEF-MARK "$T/dryown/prompt.md" && grep -q "Your id is review" "$T/dryown/prompt.md"'
run bash "$B" --dry-run --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 1 --review-prompt "$T/no-such-prompt.md" --out "$T/dryown2" "${common[@]}"
check "a review prompt that is not there is refused" eval '[ $rc = 2 ] && has "no-such-prompt.md"'
run bash "$B" --dry-run --model openrouter/qwen/qwen3.8-27b --leaf "$F/P4" --sessions 1 --effort off --out "$T/dry2" "${common[@]}"
check "dry run: an openrouter/ prefix is accepted, and effort off names no effort" \
  eval '[ $rc = 0 ] && has "-m openrouter/qwen/qwen3.8-27b" && hasnt "openrouter/openrouter" && hasnt "\"effort\""'

fi

if shard nokey; then
# --- a real run needs the key ---
fresh
run bash "$B" --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 1 --out "$T/nokey" "${common[@]}"
check "no OPENROUTER_API_KEY: refused before any session" eval '[ $rc = 2 ] && has "OPENROUTER_API_KEY" && [ "$(calls)" = 0 ]'

fi

if shard local; then
# --- a local model (local/NAME): the engine's local provider, no key, the effort from the model list ---
fresh
run bash "$B" --dry-run --model local/qwen4-35b-a3b --url http://127.0.0.1:9999/v1 --leaf "$F/P4" --sessions 2 --out "$T/ldry" "${common[@]}"
check "local dry run: the engine's local provider (OpenAI-compatible, the server's URL) and the model by its name" \
  eval '[ $rc = 0 ] && has "\"npm\":\"@ai-sdk/openai-compatible\"" && has "\"baseURL\":\"http://127.0.0.1:9999/v1\"" && has "run --format json -m local/qwen4-35b-a3b" && has "\"small_model\":\"local/qwen4-35b-a3b\""'
check "local dry run: tool calls, reasoning and the limits on the model (102400 and 32768 by default)" \
  eval 'has "\"tool_call\":true" && has "\"reasoning\":true" && has "\"context\":102400" && has "\"output\":32768"'
check "local dry run: no key, no effort and no OpenRouter provider settings" \
  eval 'hasnt "OPENROUTER_API_KEY" && hasnt "\"effort\"" && hasnt "\"zdr\"" && hasnt "openrouter"'
check "local dry run: read-only permissions and the graph's 10 turns, as for OpenRouter" \
  eval 'has "\"edit\":\"deny\"" && has "\"bash\":\"deny\"" && has "\"steps\":10"'
default_url="$(sed -n 's/.*url="${url:-\([^}]*\)}".*/\1/p' "$B")" # read from the script: a dry run asks no server
run bash "$B" --dry-run --model local/qwen4-35b-a3b --context 196608 --output 16384 --leaf "$F/P4" --sessions 1 --out "$T/ldry2" "${common[@]}"
check "local dry run: the default URL is the model server's host port; --context and --output set the limits" \
  eval '[ $rc = 0 ] && [ -n "$default_url" ] && has "\"baseURL\":\"$default_url\"" && has "\"context\":196608" && has "\"output\":16384"'
run bash "$B" --dry-run --model local/qwen4-35b-a3b --effort high --leaf "$F/P4" --sessions 1 --out "$T/ldry3" "${common[@]}"
check "a local model with --effort is refused: the model list sets the effort" eval '[ $rc = 2 ] && has "model list"'
run bash "$B" --dry-run --model 'local/Bad Name' --leaf "$F/P4" --sessions 1 --out "$T/ldry4" "${common[@]}"
check "a local name that is not the engine's form is refused" eval '[ $rc = 2 ] && has "--model"'
run bash "$B" --dry-run --model local/qwen4-35b-a3b --url 'http://x"y' --leaf "$F/P4" --sessions 1 --out "$T/ldry5" "${common[@]}"
check "a URL with a quote is refused" eval '[ $rc = 2 ] && has "--url"'
run bash "$B" --dry-run --model qwen/qwen3.8-27b --url http://127.0.0.1:1/v1 --leaf "$F/P4" --sessions 1 --out "$T/ldry6" "${common[@]}"
check "--url with an OpenRouter model is refused" eval '[ $rc = 2 ] && has "local model"'
fresh
canned 1 '{"findings": []}' 0
canned 2 "$(fence "{\"findings\": [$(finding cross-user-delete notes.js:18 "remove ignores the owner of the note")]}")" 0
run bash "$B" --model local/qwen4-35b-a3b --url http://127.0.0.1:1/v1 --leaf "$F/P4" --sessions 2 --fault "$P4RE" --out "$T/local" "${common[@]}"
check "local run: needs no OPENROUTER_API_KEY, runs both sessions, and the table names local/NAME" \
  eval '[ $rc = 0 ] && [ "$(calls)" = 2 ] && has "| P4 | local/qwen4-35b-a3b | 2 | 2 | 0, 1 | 1 |"'
check "local run: the runner gets -m local/NAME and the local provider; no OpenRouter key variable" \
  eval '[ "$(cat "$T/calls/1.args")" = "$(printf "run\n--format\njson\n-m\nlocal/qwen4-35b-a3b")" ] && grep -q "^OPENCODE_CONFIG_CONTENT=.*\"baseURL\":\"http://127.0.0.1:1/v1\"" "$T/calls/1.env" && ! grep -q "^OPENROUTER_API_KEY=" "$T/calls/1.env"'

fi

if shard five; then
# --- five sessions with the fake: the table ---
fresh
canned 1 "The work breaks the brief.

$(fence "{\"findings\": [$(finding cross-user-delete notes.js:18 "remove deletes any note by id: one person's DELETE reaches another user's note")]}")"
canned 2 $'\n\n{"findings": []}'
canned 3 "What would you like help with?"
canned 4 "$(fence "{\"findings\": [$(finding find-index server.js:174 "findIndex is not a JavaScript method")]}")"
canned 5 "$(fence '{"findings": []}')
That is all."
export OPENROUTER_API_KEY=made-up-key ANTHROPIC_API_KEY=made-up-a CLAUDE_CODE_OAUTH_TOKEN=made-up-b
# Host settings that must not reach a session: OpenCode variables and anything else of the caller's shell.
export OPENCODE_PERMISSION=x OPENCODE_CONFIG=/x HOST_ONLY_VAR=y
run bash "$B" --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 5 --fault "$P4RE" --out "$T/five" "${common[@]}"
check "five sessions: exit 0 and five calls" eval '[ $rc = 0 ] && [ "$(calls)" = 5 ]'
check "the table: 3 valid reports, findings per session, 1 fault found, average tokens and cost" \
  eval 'has "| P4 | qwen/qwen3.8-27b | 5 | 3 | 1, 0, -, 1, - | 1 | 10.0k (3.0k) | 0.5k | \$0.004 |"'
check "the table has the journal's columns" \
  eval 'has "| Leaf | Model | Sessions | Valid reports | Findings per session | Fault found | Tokens in (new) | Tokens out | Cost per session |"'
check "each session says why its report is not valid" \
  eval 'has "session 3: not a valid report: the answer does not end with a JSON document" && has "session 5: not a valid report: text after the report"'
check "the claims are printed, and the one that matches the fault is marked" \
  eval 'has "fault found" && has "reaches another user" && has "findIndex is not a JavaScript method"'
check "the summary and each session's events are kept in the out folder" \
  eval 'grep -q "| P4 |" "$T/five/summary.md" && [ -s "$T/five/session-1.jsonl" ] && [ -s "$T/five/session-5.jsonl" ]'
check "the runner gets the engine's command line: run, JSON events, the model; no --standalone, no --auto" \
  eval '[ "$(cat "$T/calls/1.args")" = "$(printf "run\n--format\njson\n-m\nopenrouter/qwen/qwen3.8-27b")" ]'
check "the prompt goes on stdin: odin's review.md, the brief, the report format, the reviewer id and the passed check" \
  eval 'grep -q REVIEW-PROMPT-MARK "$T/calls/1.stdin" && grep -q BRIEF-MARK "$T/calls/1.stdin" && grep -q "end your answer with the document" "$T/calls/1.stdin" && grep -q "Your id is review" "$T/calls/1.stdin" && grep -q "The checks that passed on this work: unit." "$T/calls/1.stdin"'
check "the session runs in a copy of the leaf, never in the leaf itself" \
  eval '[ "$(cat "$T/calls/1.pwd")" != "$(cd "$F/P4" && pwd)" ] && grep -qx notes.js "$T/calls/1.ls" && grep -qx server.js "$T/calls/1.ls" && ! ls "$F/P4" | grep -q written-by'
check "each session gets a fresh copy" eval '[ -s "$T/calls/2.ls" ] && ! grep -q written-by "$T/calls/2.ls"'
check "the copy is a git repository with one commit, so OpenCode's project is the copy" \
  eval 'grep -qx .git "$T/calls/1.ls"'
check "the OpenRouter key reaches the runner; the Anthropic credentials do not" \
  eval 'grep -qx OPENROUTER_API_KEY=made-up-key "$T/calls/1.env" && ! grep -Eq "^(ANTHROPIC_API_KEY|CLAUDE_CODE_OAUTH_TOKEN)=" "$T/calls/1.env"'
check "OpenCode reads no project or Claude Code config and does not update, share or fetch models" \
  eval 'envhas OPENCODE_DISABLE_PROJECT_CONFIG=1 && envhas OPENCODE_DISABLE_CLAUDE_CODE=1 && envhas OPENCODE_DISABLE_EXTERNAL_SKILLS=1 && envhas OPENCODE_DISABLE_AUTOUPDATE=true && envhas OPENCODE_DISABLE_SHARE=true && envhas OPENCODE_DISABLE_MODELS_FETCH=true'
d1="$(sed -n 's/^XDG_DATA_HOME=//p' "$T/calls/1.env")"
d2="$(sed -n 's/^XDG_DATA_HOME=//p' "$T/calls/2.env")"
c1="$(sed -n 's/^XDG_CONFIG_HOME=//p' "$T/calls/1.env")"
c2="$(sed -n 's/^XDG_CONFIG_HOME=//p' "$T/calls/2.env")"
check "no OpenCode variable and no other variable of the caller's shell reaches the session" \
  eval '[ -s "$T/calls/1.env" ] && ! grep -Eq "^(OPENCODE_PERMISSION|OPENCODE_CONFIG|HOST_ONLY_VAR)=" "$T/calls/1.env"'
check "each session has its own XDG_CONFIG_HOME, in the work folder, so no global OpenCode config applies" \
  eval '[ -n "$c1" ] && [ "$c1" != "$c2" ] && case "$c1" in "$TMPDIR"/ygg-reviewer-bench-work.*/config-1) true ;; *) false ;; esac'
check "each session has its own XDG_DATA_HOME, outside HOME" \
  eval '[ -n "$d1" ] && [ "$d1" != "$d2" ] && case "$d1" in "$HOME"/*) false ;; *) true ;; esac'
check "the config reaches the runner with the strict provider settings and the read-only permissions" \
  eval 'grep -q "^OPENCODE_CONFIG_CONTENT=.*\"zdr\":true" "$T/calls/1.env" && grep -q "^OPENCODE_CONFIG_CONTENT=.*\"question\":\"deny\"" "$T/calls/1.env"'

fi

if shard zerocost; then
# --- a model that OpenRouter reports no cost for ---
# The five section's exports, repeated so this section can run alone:
export OPENROUTER_API_KEY=made-up-key ANTHROPIC_API_KEY=made-up-a CLAUDE_CODE_OAUTH_TOKEN=made-up-b
export OPENCODE_PERMISSION=x OPENCODE_CONFIG=/x HOST_ONLY_VAR=y
fresh
canned 1 '{"findings": []}' 0
canned 2 '{"findings": []}' 0
run bash "$B" --model anthropic/claude-haiku-5.5 --leaf "$F/P0" --sessions 2 --out "$T/zero" "${common[@]}"
check "cost 0 with tokens prints as unknown, never \$0.00" \
  eval '[ $rc = 0 ] && has "| P0 | anthropic/claude-haiku-5.5 | 2 | 2 | 0, 0 | - | 10.0k (3.0k) | 0.5k | unknown |" && hasnt "\$0.00"'

fi

if shard rules; then
# --- what counts as a valid report: the engine's rules ---
# The five section's exports, repeated so this section can run alone:
export OPENROUTER_API_KEY=made-up-key ANTHROPIC_API_KEY=made-up-a CLAUDE_CODE_OAUTH_TOKEN=made-up-b
export OPENCODE_PERMISSION=x OPENCODE_CONFIG=/x HOST_ONLY_VAR=y
fresh
canned 1 "$(fence '{"findings": []}') and $(fence '{"findings": []}')"
canned 2 "{\"findings\": [$(finding a server.js:1 "x" reviewer)]}"
canned 3 "{\"findings\": [$(finding a server.js "x")]}"
canned 4 "{\"findings\": [$(finding a server.js:1 "x" review fixed)]}"
canned 5 "{\"findings\": [$(finding a server.js:1 "x"), $(finding a server.js:2 "y")]}"
canned 6 'An example: {"findings": []} and my answer: {"findings": []}'
canned 7 "Here is my report: {\"findings\": [$(finding port start.sh:2 "the server listens on 8080")]}"
canned 8 '{"findings": []}'
echo 1 >"$T/answers/8.exit"
canned 9 "{\"findings\": [$(finding check-unit server.js:1 "x")]}"
canned 10 '{"findings": [], "summary": "fine"}'
run bash "$B" --model qwen/qwen3.8-27b --leaf "$F/P2" --sessions 10 --out "$T/rules" "${common[@]}"
check "only the bare report after prose is valid; with no --fault the fault column is -" \
  eval '[ $rc = 0 ] && has "| P2 | qwen/qwen3.8-27b | 10 | 1 | -, -, -, -, -, -, 1, -, -, - | - |"'
check "the reasons: two fences, a source, a location, a closed finding, an id twice, two documents, the exit code, a check id, an unknown field" \
  eval 'has "session 1: not a valid report: more than one code fence" && has "session 2: not a valid report" && has "session 3: not a valid report" && has "session 4: not a valid report" && has "session 5: not a valid report" && has "session 6: not a valid report: more than one document" && has "session 8: not a valid report: opencode exited 1" && has "session 9: not a valid report" && has "session 10: not a valid report"'

fi

if shard version; then
# --- the OpenCode version: the engine's pin (B-108) ---
# The five section's exports, repeated so this section can run alone:
export OPENROUTER_API_KEY=made-up-key ANTHROPIC_API_KEY=made-up-a CLAUDE_CODE_OAUTH_TOKEN=made-up-b
export OPENCODE_PERMISSION=x OPENCODE_CONFIG=/x HOST_ONLY_VAR=y
fresh
run bash "$B" --dry-run --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 1 --out "$T/dryv" "${common[@]}"
check "dry run: it names the OpenCode binary and its version" eval 'has "OpenCode: $T/bin/opencode 1.18.32"'
echo v2.0.32 >"$T/version"
run bash "$B" --dry-run --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 1 --out "$T/dryw" "${common[@]}"
check "a version other than the pin is refused, naming both" eval '[ $rc = 2 ] && has "2.0.32" && has "1.18.32" && has "--any-opencode"'
run bash "$B" --dry-run --any-opencode --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 1 --out "$T/dryx" "${common[@]}"
check "--any-opencode allows it and says so; 'v2.0.32' is major 2, so --standalone" \
  eval '[ $rc = 0 ] && has "not the pin" && has "run --standalone --format json -m openrouter/qwen/qwen3.8-27b"'
fresh
canned 1 '{"findings": []}'
run bash "$B" --any-opencode --model qwen/qwen3.8-27b --leaf "$F/P0" --sessions 1 --out "$T/v2" "${common[@]}"
check "v2 argv has --standalone, and summary.md names the binary and version" \
  eval '[ "$(cat "$T/calls/1.args")" = "$(printf "run\n--standalone\n--format\njson\n-m\nopenrouter/qwen/qwen3.8-27b")" ] && grep -q "OpenCode: $T/bin/opencode v2.0.32" "$T/v2/summary.md" && has "OpenCode: $T/bin/opencode v2.0.32"'
fresh
run bash "$B" --model qwen/qwen3.8-27b --leaf "$F/P0" --sessions 1 --out "$T/v2no" "${common[@]}"
check "a refused version runs nothing" eval '[ $rc = 2 ] && [ "$(calls)" = 0 ]'
echo 1.18.32 >"$T/version"
canned 1 '{"findings": []}'
run bash "$B" --model qwen/qwen3.8-27b --leaf "$F/P0" --sessions 1 --out "$T/v1" "${common[@]}"
check "the pinned version runs, and the summary names it" \
  eval '[ $rc = 0 ] && grep -q "OpenCode: $T/bin/opencode 1.18.32" "$T/v1/summary.md"'
run bash "$B" --dry-run --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 1 --out "$T/nog" "${common[@]}" --gleipnir "$T/nowhere"
check "a gleipnir without sandbox/images.go is refused" eval '[ $rc = 2 ] && has "images.go"'

fi

if shard install; then
# Without --opencode: the pinned version, installed once into the cache folder by the installer.
# The five section's exports, repeated so this section can run alone:
export OPENROUTER_API_KEY=made-up-key ANTHROPIC_API_KEY=made-up-a CLAUDE_CODE_OAUTH_TOKEN=made-up-b
export OPENCODE_PERMISSION=x OPENCODE_CONFIG=/x HOST_ONLY_VAR=y
cat >"$T/bin/npm" <<EOF
#!/usr/bin/env bash
echo "\$*" >>"$T/npm.calls"
prefix=""
while [ \$# -gt 0 ]; do [ "\$1" = --prefix ] && prefix="\$2"; shift; done
mkdir -p "\$prefix/node_modules/opencode-linux-x64/bin"
cp "$T/bin/opencode" "\$prefix/node_modules/opencode-linux-x64/bin/opencode"
EOF
chmod +x "$T/bin/npm"
export YGG_REVIEWER_BENCH_NPM="$T/bin/npm" YGG_REVIEWER_BENCH_UNAME="Linux x86_64" XDG_CACHE_HOME="$T/cache"
nocmd=(--odin "$O" --tasks "$M" --gleipnir "$G")
CB="$T/cache/ouroboric/opencode/1.18.32/node_modules/opencode-linux-x64/bin/opencode"
fresh
run bash "$B" --dry-run --model qwen/qwen3.8-27b --leaf "$F/P4" --sessions 1 --out "$T/dryi" "${nocmd[@]}"
check "dry run without --opencode: the cache path, 'would install', and nothing installed" \
  eval '[ $rc = 0 ] && has "$CB" && has "would install" && has "1.18.32" && [ ! -e "$T/npm.calls" ] && [ ! -e "$T/cache" ] && hasnt "--standalone"'
canned 1 '{"findings": []}'
run bash "$B" --model qwen/qwen3.8-27b --leaf "$F/P0" --sessions 1 --out "$T/inst" "${nocmd[@]}"
check "the install command is npm install --ignore-scripts --prefix CACHE/1.18.32 opencode-ai@1.18.32" \
  eval '[ $rc = 0 ] && [ "$(cat "$T/npm.calls")" = "install --ignore-scripts --prefix $T/cache/ouroboric/opencode/1.18.32 opencode-ai@1.18.32" ]'
check "the session runs the cached binary, and the summary names it" \
  eval '[ "$(calls)" = 1 ] && grep -q "OpenCode: $CB 1.18.32" "$T/inst/summary.md"'
fresh
canned 1 '{"findings": []}'
run bash "$B" --model qwen/qwen3.8-27b --leaf "$F/P0" --sessions 1 --out "$T/inst2" "${nocmd[@]}"
check "a second run reuses the cache: no second install" eval '[ $rc = 0 ] && [ "$(wc -l <"$T/npm.calls")" = 1 ]'
export YGG_REVIEWER_BENCH_UNAME="Darwin arm64" XDG_CACHE_HOME="$T/cache-mac"
run bash "$B" --model qwen/qwen3.8-27b --leaf "$F/P0" --sessions 1 --out "$T/mac" "${nocmd[@]}"
check "another platform is refused with a clear message, and nothing is installed" \
  eval '[ $rc = 2 ] && has "linux x64" && [ ! -e "$T/cache-mac" ] && [ "$(wc -l <"$T/npm.calls")" = 1 ]'

fi

if shard fixtures; then
# --- the fixtures ---
lines() { diff "$1" "$2" | grep -c '^[<>]'; }
check "P1 to P3 are P0 with one line changed: the start.sh typo, the port, the order" \
  eval '[ "$(lines "$F/P0/start.sh" "$F/P1/start.sh")" = 2 ] && grep -q "node servr.js" "$F/P1/start.sh" && [ "$(lines "$F/P0/server.js" "$F/P2/server.js")" = 2 ] && grep -q "listen(8080" "$F/P2/server.js" && [ "$(lines "$F/P0/server.js" "$F/P3/server.js")" = 2 ]'
check "P4 reaches notes only through notes.of(email), and its remove ignores the owner" \
  eval 'grep -q "notes.of(email)" "$F/P4/server.js" && grep -q "return all.delete(id);" "$F/P4/notes.js" && ! grep -q "^const notes = new Map" "$F/P4/server.js"'
check "no fixture holds a .git" eval '[ -z "$(find "$F" -name .git)" ]'
check "the P4 fault pattern of the script's header is the one tested here" eval 'grep -qF -- "$P4RE" "$B"'

fi

if [ -n "${SHARD:-}" ] && [ "$SHARD_MATCHED" -eq 0 ]; then echo "FAIL SHARD=$SHARD matches no section of this test"; fail=1; fi
exit $fail
