#!/usr/bin/env bash
# Tests for backlog-brief.py (backlog intake, BR-T01).   scripts/tests/backlog-brief.test.sh
# A made-up umbrella with three leaves (git repos with a few files) and a made-up backlog stand in for the real ones.
# shellcheck disable=SC2329,SC2016 # check calls the helpers by name; the $ in bash -c text is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../backlog-brief.py"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi; }
run() { "$@" >"$T/out" 2>"$T/err"; rc=$?; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
errs() { grep -q -F -- "$1" "$T/err"; }
bb() { python3 -I "$S" --yggdrasil "$U" --backlog "$B" "$@"; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# The umbrella: .gitmodules names three leaves at grouped paths; each leaf is a git repo with tracked files.
U="$T/umbrella"
mkdir -p "$U"
leaf() { # leaf NAME PATH FILE...: a git repo at U/PATH with the files
  local name="$1" path="$2"; shift 2
  mkdir -p "$U/$path"; git -C "$U/$path" init -q -b main
  for f in "$@"; do mkdir -p "$U/$path/$(dirname "$f")"; echo "$f" >"$U/$path/$f"; done
  git -C "$U/$path" add -A && git -C "$U/$path" -c user.name=t -c user.email=t@example.invalid commit -q -m init
  git config -f "$U/.gitmodules" "submodule.$name.path" "$path"
}
leaf odin engine/odin internal/cli/graph.go internal/run/run.go internal/shared.go README.md
leaf gungnir engine/gungnir schema/umbrella.go schema/testdata/a.json internal/shared.go gate.go
leaf nidavellir-go realms/nidavellir-go pack.yaml scripts/go-static.sh

B="$T/backlog.md"
cat >"$B" <<'EOT'
# Backlog

Some intro text that belongs to no item.

### B-001: the graph page needs a config

- **Where:** `odin` `internal/cli/graph.go` (`ygg graph`).
- **Problem:** watching a run needs a factory.yaml.
- **Fix:** read the pack from the run.
- **Status:** reasoned.

### B-002: a contract file is read twice

- **Where:** `schema/umbrella.go` (`ParseUmbrella`), and
  `schema/testdata/a.json`.
- **Problem:** it is parsed twice.
- **Status:** proved.

### B-003: a path that two leaves hold

- **Where:** `internal/shared.go`.
- **Problem:** both leaves have it.
- **Status:** reasoned.

### B-004: two leaves are named

- **Where:** `odin` and `gungnir`, `gate.go`.
- **Problem:** it spans.
- **Status:** reasoned.

### B-005: no leaf in sight

- **Where:** the operator's folders, such as `~/ygg-it`.
- **Problem:** nowhere to look.
- **Status:** reasoned.

### B-006: already done

- **Where:** `odin` `internal/run/run.go`.
- **Problem:** it was.
- **Status:** done; proved by the smoke of 2026-12-11.

### B-007: a glob in Where

- **Where:** `schema/**`.
- **Problem:** the whole folder.
- **Status:** reasoned (the founder's use).

### B-009: a path with the leaf's name in front

- **Where:** `gungnir/gate.go`, and `ouroboric/scripts/check-repos.sh` (a file that no leaf tracks).
- **Problem:** the leaf is the first part of the path.
- **Status:** reasoned.

### B-010: a path with the leaf's folder in front

- **Where:** `engine/odin/internal/cli/graph.go` (`ygg graph`).
- **Problem:** the leaf is where the path starts.
- **Status:** reasoned.

### B-008: closed in words

- **Where:** `odin` `README.md`.
- **Status:** Fixed 2026-10-19 by the change `protected-configs`.
EOT
cp "$B" "$T/backlog.before"

# --- one item
run bb B-001
check "B-001: exit 0" [ "$rc" -eq 0 ]
check "B-001: the heading names the item and its title" has "# Change request from backlog item B-001: the graph page needs a config"
check "B-001: the leaf is named" has '`odin`'
check "B-001: the item is there word for word" bash -c 'grep -q -F -- "- **Fix:** read the pack from the run." "$1" && grep -q -F -- "- **Where:** \`odin\` \`internal/cli/graph.go\` (\`ygg graph\`)." "$1"' _ "$T/out"
check "B-001: the next item is not" hasnt "B-002"
check "B-001: the text before the first item is not" hasnt "intro text"
check "B-001: the rules say test first" has "failing test first"
check "B-001: the rules say one module" has "one module"
check "B-001: the rules say a guarded path stops" has "guardrails.yaml"
check "B-001: it names no home folder" bash -c '! grep -q "/home/" "$1" && ! grep -q -F "$2" "$1"' _ "$T/out" "$T"
check "B-001: the backlog is untouched" cmp -s "$B" "$T/backlog.before"

# the leaf found from a path alone, over a multi-line Where, and from a glob
run bb B-002
check "B-002: a path of one leaf only names that leaf" has '`gungnir`'
check "B-002: the second line of Where is kept" has "schema/testdata/a.json"
run bb B-007
check "B-007: schema/** resolves to gungnir" has '`gungnir`'

run bb B-009
check "B-009: a leaf/path token names that leaf, and a file outside every leaf adds none" has '`gungnir`'
run bb B-010
check "B-010: a path that starts at the leaf's folder names that leaf" has '`odin`'

# refusals
run bb B-003
check "B-003: a path in two leaves: exit 2" [ "$rc" -eq 2 ]
check "B-003: it names both leaves" bash -c 'grep -q gungnir "$1" && grep -q odin "$1"' _ "$T/err"
check "B-003: no brief on standard output" bash -c '[ ! -s "$1" ]' _ "$T/out"
run bb B-004
check "B-004: two leaves named: exit 2" [ "$rc" -eq 2 ]
check "B-004: it says to split the item" errs "split"
run bb B-005
check "B-005: no leaf: exit 2" [ "$rc" -eq 2 ]
check "B-005: it says no leaf" errs "no leaf"
run bb B-006
check "B-006: done: exit 2" [ "$rc" -eq 2 ]
check "B-006: it says done" errs "done"
run bb B-008
check "B-008: fixed: exit 2" [ "$rc" -eq 2 ]
run bb B-999
check "an item that does not exist: exit 2" [ "$rc" -eq 2 ]
check "an item that does not exist: says so" errs "B-999"
run bb "b-001"
check "a bad id: exit 2" [ "$rc" -eq 2 ]
run bb
check "no item and no --list: usage, exit 2" bash -c '[ "$1" -eq 2 ] && grep -q usage "$2"' _ "$rc" "$T/err"
run python3 -I "$S" --yggdrasil "$U" --backlog "$T/absent.md" B-001
check "a missing backlog: exit 2" [ "$rc" -eq 2 ]

# --out
run bb --out "$T/brief.md" B-001
check "--out writes the brief and prints nothing" bash -c '[ "$1" -eq 0 ] && [ ! -s "$2" ] && grep -q "Change request from backlog item B-001" "$3"' _ "$rc" "$T/out" "$T/brief.md"

# --list
run bb --list
check "--list: exit 0" [ "$rc" -eq 0 ]
check "--list: B-001 with its leaf" bash -c 'grep -q -P "^B-001\todin\t" "$1"' _ "$T/out"
check "--list: B-002 with its leaf" bash -c 'grep -q -P "^B-002\tgungnir\t" "$1"' _ "$T/out"
check "--list: B-007 with its leaf" bash -c 'grep -q -P "^B-007\tgungnir\t" "$1"' _ "$T/out"
check "--list: the refused are not listed" bash -c '! grep -q -E "^B-00[3-6]|^B-008" "$1"' _ "$T/out"
check "--list: the count of the refused, by reason, on standard error" bash -c 'grep -q -F "5 can be run, 5 refused" "$1" && grep -q -F "done 2" "$1" && grep -q -F "no leaf 1" "$1" && grep -q -F "spans leaves 2" "$1"' _ "$T/err"

# --check and --next-id (B-536): the ids of the backlog
printf '# Backlog\n\n### B-001: a\n\n- **Status:** open.\n\n### B-007: b\n\n### B-003: c\n' >"$T/ids-ok.md"
printf '# Backlog\n\n### B-001: a\n\n### B-002: b\n\n### B-001: again\n\n### B-002: and again\n' >"$T/ids-dup.md"
printf '# Backlog\n\nno items here\n' >"$T/ids-none.md"
run python3 -I "$S" --backlog "$T/ids-ok.md" --check
check "--check: a backlog with distinct ids passes" [ "$rc" -eq 0 ]
run python3 -I "$S" --backlog "$T/ids-dup.md" --check
check "--check: a duplicate id exits 1" [ "$rc" -eq 1 ]
check "--check: it names each duplicate id on standard error" bash -c 'grep -q -F "B-001" "$1" && grep -q -F "B-002" "$1"' _ "$T/err"
check "--check: and says on which lines" errs "lines 3 and 7"
run python3 -I "$S" --backlog "$T/ids-ok.md" --next-id
check "--next-id: one above the highest id, not the count" bash -c '[ "$(cat "$1")" = "B-008" ]' _ "$T/out"
run python3 -I "$S" --backlog "$T/ids-none.md" --next-id
check "--next-id: B-001 for a backlog with no item" bash -c '[ "$(cat "$1")" = "B-001" ]' _ "$T/out"
run python3 -I "$S" --backlog "$T/ids-dup.md" --next-id
check "--next-id: refuses a backlog with a duplicate id, exit 1" [ "$rc" -eq 1 ]
run python3 -I "$S" --backlog "$T/ids-ok.md" --check --list
check "--check with --list is a usage error, exit 2" [ "$rc" -eq 2 ]
run python3 -I "$S" --backlog "$T/ids-ok.md" --check B-001
check "--check with an item is a usage error, exit 2" [ "$rc" -eq 2 ]

if [ "$fail" -ne 0 ]; then echo "backlog-brief.test: FAILED"; exit 1; fi
echo "backlog-brief.test: ok"
