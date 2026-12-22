#!/usr/bin/env bash
# Tests for ygg-backlog-run.sh (a run on one backlog item, BR-T02).   scripts/tests/ygg-backlog-run.test.sh
# A made-up ouroboric repo (with products/yggdrasil and its leaf odin as local submodules) is the source of the clone,
# and a fake ygg stands in for the real one; no engine, no network, no model.
# shellcheck disable=SC2329,SC2016 # check calls the helpers by name; the $ in bash -c text is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../ygg-backlog-run.sh"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || { sed 's/^/     | /' "$T/out"; sed 's/^/     ! /' "$T/err"; }; fi; }
run() { "$@" >"$T/out" 2>"$T/err"; rc=$?; }
has() { grep -q -F -- "$1" "$T/out"; }
errs() { grep -q -F -- "$1" "$T/err"; }
export HOME="$T/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=protocol.file.allow GIT_CONFIG_VALUE_0=always # local submodules only
mkdir -p "$HOME"
g() { git -c user.name=t -c user.email=t@example.invalid "$@"; }

# The source: ouroboric -> products/yggdrasil -> engine/odin, each a repo of its own.
mkdir -p "$T/src/odin" "$T/src/ygg" "$T/src/ouro"
git -C "$T/src/odin" init -q -b main && mkdir -p "$T/src/odin/internal/cli" && echo x >"$T/src/odin/internal/cli/graph.go"
git -C "$T/src/odin" add -A && g -C "$T/src/odin" commit -q -m odin
git -C "$T/src/ygg" init -q -b main && mkdir -p "$T/src/ygg/docs/2-engineering"
printf "owner: example\nvisibility: public\nchildren:\n  engine/odin: {kind: leaf, owner: example, visibility: public}\n" >"$T/src/ygg/umbrella.yaml"
cat >"$T/src/ygg/docs/2-engineering/backlog.md" <<'EOT'
# Backlog

### B-001: the graph page needs a config

- **Where:** `odin` `internal/cli/graph.go`.
- **Problem:** it does.
- **Status:** reasoned.

### B-002: done already

- **Where:** `odin` `internal/cli/graph.go`.
- **Status:** done.
EOT
g -C "$T/src/ygg" add -A && g -C "$T/src/ygg" commit -q -m ygg
g -C "$T/src/ygg" submodule add -q "$T/src/odin" engine/odin && g -C "$T/src/ygg" commit -q -m "add odin"
git -C "$T/src/ouro" init -q -b main && echo r >"$T/src/ouro/README.md" && g -C "$T/src/ouro" add -A && g -C "$T/src/ouro" commit -q -m ouro
g -C "$T/src/ouro" submodule add -q "$T/src/ygg" products/yggdrasil && g -C "$T/src/ouro" commit -q -m "pin yggdrasil"
PIN="$(git -C "$T/src/ygg" rev-parse HEAD)"
# a later commit on yggdrasil's main than the one ouroboric pins: a stale pin, as the real one is before a release
echo newer >"$T/src/ygg/NEWER.md"; g -C "$T/src/ygg" add -A; g -C "$T/src/ygg" commit -q -m "a commit after the pin"
NEWER="$(git -C "$T/src/ygg" rev-parse HEAD)"
ODINC="$(git -C "$T/src/odin" rev-parse HEAD)"
UMB="$T/src/ouro/products/yggdrasil"
git -C "$UMB" submodule update --init -q
SRCHEAD="$(git -C "$T/src/ouro" rev-parse HEAD)"

# A fake ygg: logs its arguments; its exit code is FAKE_RC (default 3, a stop at an approval point).
cat >"$T/fake-ygg" <<EOS
#!/usr/bin/env bash
echo "\$*" >>"$T/ygg.calls"
case "\${1:-}" in
  run) echo "Run 20261219-000000-abc stopped at the approval point design. Read gates/proposal-1.md, then run:"
       echo "  ygg run approve 20261219-000000-abc proposal --project \$3 --note ..."
       exit "\${FAKE_RC:-3}";;
  *) echo "unexpected: \$*" >&2; exit 9;;
esac
EOS
chmod +x "$T/fake-ygg"
export YGG_CMD="bash $T/fake-ygg" # several words: used unchecked, with a line that says so
CFG="$T/factory.yaml"; echo "mode: unattended" >"$CFG"
F="$T/folder"; mkdir -p "$F"
brun() { run "$S" --folder "$F" --config "$CFG" --source "$T/src/ouro" --ref main --yggdrasil "$UMB" "$@"; }

# --- refusals before anything is made
run "$S" --folder "$F"
check "no item: usage, exit 2" bash -c '[ "$1" -eq 2 ] && grep -q usage "$2"' _ "$rc" "$T/err"
brun b-1
check "a bad id: exit 2" [ "$rc" -eq 2 ]
brun --config "$T/absent.yaml" B-001
check "a missing config: exit 2 and it names the file" bash -c '[ "$1" -eq 2 ] && grep -q absent.yaml "$2"' _ "$rc" "$T/err"
check "nothing was made in the folder" bash -c '[ -z "$(ls -A "$1")" ]' _ "$F"
check "the fake ygg was not called" bash -c '[ ! -e "$1" ]' _ "$T/ygg.calls"

# --- a dry run starts nothing
brun --dry-run B-001
check "dry run: exit 0" [ "$rc" -eq 0 ]
check "dry run: it says so and names the item" bash -c 'grep -q "dry run" "$1" && grep -q B-001 "$1"' _ "$T/out"
check "dry run: it prints the command it would run" has "ygg run --project"
check "dry run: nothing made, ygg not called" bash -c '[ -z "$(ls -A "$1")" ] && [ ! -e "$2" ]' _ "$F" "$T/ygg.calls"
brun --dry-run B-002
check "dry run: an item that is done is refused, exit 2" [ "$rc" -eq 2 ]

# --- a real run, stopped at an approval point
brun B-001
check "a stop at an approval point: it exits 3 like ygg" [ "$rc" -eq 3 ]
W="$(find "$F" -maxdepth 1 -name "backlog-B-001-*" | head -n 1)"
check "a run folder holds the project (its own git dir), the brief and run.txt" bash -c '[ -d "$1/project/.git" ] && [ -s "$1/brief.md" ] && [ -s "$1/run.txt" ]' _ "$W"
check "the project is at the pin, plus the one commit that makes it a root" bash -c '[ "$(git -C "$1/project" rev-parse HEAD~1)" = "$2" ]' _ "$W" "$PIN"
check "the umbrella and its leaf are on a branch main, at the pin (Odin lands on main, and a submodule update leaves none)" bash -c '[ "$(git -C "$1/project" symbolic-ref --short HEAD)" = main ] && [ "$(git -C "$1/project/engine/odin" symbolic-ref --short HEAD)" = main ] && [ "$(git -C "$1/project/engine/odin" rev-parse HEAD)" = "$2" ] && [ "$(git -C "$1/project" rev-parse HEAD~1)" = "$3" ]' _ "$W" "$ODINC" "$PIN"
check "the leaf's git dir is inside the project's .git/modules, as the sandbox requires (a project that is a submodule keeps it outside)" bash -c '[ "$(git -C "$1/project/engine/odin" rev-parse --absolute-git-dir)" = "$1/project/.git/modules/engine/odin" ]' _ "$W"
check "no clone of the source's umbrella is left beside the project" bash -c '[ ! -e "$1/clone" ] && [ ! -e "$1/ouroboric.tmp" ]' _ "$W"
check "the project is made the root of its own tree: umbrella.yaml says root: true, committed on main, the tree clean" bash -c 'head -n 1 "$1/project/umbrella.yaml" | grep -q -x "root: true" && [ -z "$(git -C "$1/project" status --porcelain)" ] && [ "$(git -C "$1/project" rev-list --count "$2..HEAD")" -eq 1 ]' _ "$W" "$PIN"
check "the source's umbrella.yaml is not changed" bash -c '! grep -q "root: true" "$1/umbrella.yaml"' _ "$T/src/ygg"
check "the clone's leaf is checked out" bash -c '[ -f "$1/project/engine/odin/internal/cli/graph.go" ]' _ "$W"
check "the brief is the item word for word" bash -c 'grep -q -F -- "- **Problem:** it does." "$1/brief.md" && grep -q "backlog item B-001" "$1/brief.md"' _ "$W"
check "ygg was called once, with the project, the config, the graph and the brief" bash -c '[ "$(wc -l <"$1")" -eq 1 ] && grep -q -F -- "run --project $2/project --config $3 --graph voluspa/change --brief $2/brief.md" "$1"' _ "$T/ygg.calls" "$W" "$CFG"
check "the run call marks the clone disposable" grep -q -F -- " --disposable-clone" "$T/ygg.calls"
check "ygg's own lines are shown" has "ygg run approve 20261219-000000-abc"
check "the script says it approves nothing and where the run is" bash -c 'grep -q "approves nothing" "$1" && grep -q -F "$2" "$1"' _ "$T/out" "$W"
check "run.txt holds ygg's lines" bash -c 'grep -q "stopped at the approval point" "$1/run.txt"' _ "$W"
check "the source repo is untouched" bash -c '[ "$(git -C "$1" rev-parse HEAD)" = "$2" ] && [ -z "$(git -C "$1" status --porcelain)" ]' _ "$T/src/ouro" "$SRCHEAD"
check "the project is not inside the source" bash -c 'case "$1" in "$2"/*) exit 1;; esac' _ "$W" "$T/src/ouro"

# --- the other ends
rm -rf "${F:?}"/* "$T/ygg.calls"
FAKE_RC=0 brun B-001
check "a run that is done: exit 0 and it says done" bash -c '[ "$1" -eq 0 ] && grep -q "is done" "$2"' _ "$rc" "$T/out"
rm -rf "${F:?}"/*
FAKE_RC=1 brun B-001
check "a run that failed: exit 1 and it says failed" bash -c '[ "$1" -eq 1 ] && grep -q "failed" "$2"' _ "$rc" "$T/out"
rm -rf "${F:?}"/* "$T/ygg.calls"
brun B-002
check "an item that is done: exit 2, the reason, and no folder left" bash -c '[ "$1" -eq 2 ] && grep -q done "$2" && [ -z "$(ls -A "$3")" ]' _ "$rc" "$T/err" "$F"
check "...and ygg was not called" bash -c '[ ! -e "$1" ]' _ "$T/ygg.calls"

# --- --ygg-ref: the project from yggdrasil's own ref, not the pin (a pilot while the pin is stale)
rm -rf "${F:?}"/*
brun --ygg-ref main B-001
W2="$(find "$F" -maxdepth 1 -name "backlog-B-001-*" | head -n 1)"
check "--ygg-ref main: the project is at that commit (plus the root commit), not at the pin" bash -c '[ "$(git -C "$1/project" rev-parse HEAD~1)" = "$2" ] && [ -f "$1/project/NEWER.md" ]' _ "$W2" "$NEWER"
check "--ygg-ref: the line says it is not the pin" bash -c 'grep -q "not the pin" "$1"' _ "$T/out"
rm -rf "${F:?}"/*
brun --ygg-ref no-such-ref B-001
check "--ygg-ref with a ref that does not exist: exit 2, no folder left" bash -c '[ "$1" -eq 2 ] && grep -q "no-such-ref" "$2" && [ -z "$(ls -A "$3")" ]' _ "$rc" "$T/err" "$F"

# --- a ygg that is not the one built from the clone's odin
mkdir -p "$T/bin"; cp "$T/fake-ygg" "$T/bin/ygg"
printf 'format: 1\nodin: 000000000000\nsha256: %s\n' "$(sha256sum "$T/bin/ygg" | cut -d' ' -f1)" >"$T/bin/ygg.build.txt"
rm -rf "${F:?}"/* "$T/ygg.calls"
YGG_CMD="$T/bin/ygg" brun B-001
check "a ygg built from another odin: exit 2, STALE, no folder left, not called" bash -c '[ "$1" -eq 2 ] && grep -q STALE "$2" && [ -z "$(ls -A "$3")" ] && [ ! -e "$4" ]' _ "$rc" "$T/err" "$F" "$T/ygg.calls"
rm -rf "${F:?}"/*
YGG_CMD="$T/bin/ygg" brun --any-ygg B-001
check "--any-ygg uses it anyway" [ "$rc" -eq 3 ]

if [ "$fail" -ne 0 ]; then echo "ygg-backlog-run.test: FAILED"; exit 1; fi
echo "ygg-backlog-run.test: ok"
