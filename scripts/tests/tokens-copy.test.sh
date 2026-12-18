#!/usr/bin/env bash
# Tests for tokens-copy.sh.   scripts/tests/tokens-copy.test.sh
# Runs on a copy of the identity folder in a temporary directory (TOKENS_COPY_SOURCE names the copy's tokens.css);
# nothing outside that directory is written.
# shellcheck disable=SC2329 # check calls has and rc_is by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/.."
ROOT="$(cd "$S/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
run() { "$@" >"$T/out" 2>&1; rc=$?; }
has() { grep -q -F -- "$1" "$T/out"; }
rc_is() { [ "$rc" -eq "$1" ]; }

mkdir -p "$T/identity"
cp -- "$ROOT/docs/7-branding/identity/tokens.css" "$T/identity/tokens.css"
export TOKENS_COPY_SOURCE="$T/identity/tokens.css"
OUT="$T/copy.css"

run "$S/tokens-copy.sh" "$OUT"
check "writing a copy exits 0" rc_is 0
sha="$(sha256sum "$TOKENS_COPY_SOURCE" | cut -d' ' -f1)"
first="$(head -n 1 "$OUT")"
check "the first line names the source, a commit and the sha256 of the source" \
  bash -c "[[ '$first' =~ ^'/* Copy of ouroboric docs/7-branding/identity/tokens.css at '[0-9a-f]{40}', sha256 $sha. Written by scripts/tokens-copy.sh: do not edit. */'\$ ]]"
check "the source's text follows the first line" bash -c "tail -n +2 '$OUT' | head -n \$(wc -l <'$TOKENS_COPY_SOURCE') | cmp -s - '$TOKENS_COPY_SOURCE'"
light="$(awk '/^:root \{/,/^}/' "$OUT")"
dark="$(awk '/^:root\[data-theme="dark"\]/,/^}/' "$OUT")"
check "the copy is the first line and the source, nothing generated after it" \
  bash -c "[ \$(wc -l <'$OUT') -eq \$(( \$(wc -l <'$TOKENS_COPY_SOURCE') + 1 )) ]"
check "the light colours are the default :root block" grep -q -F -- '--color-accent-text: #B83A00;' <<<"$light"
check "the dark colours are the data-theme dark rule" grep -q -F -- '--color-accent-text: #F24B00;' <<<"$dark"
check "the dark rule holds the dark bg" grep -q -F -- '--color-bg: #0B0D12;' <<<"$dark"

run "$S/tokens-copy.sh" --check "$OUT"
check "--check exits 0 on a fresh copy" rc_is 0
before="$(sha256sum "$OUT")"
run "$S/tokens-copy.sh" --check "$OUT"
check "--check writes nothing" test "$before" = "$(sha256sum "$OUT")"

# One byte of the copy changes.
cp -- "$OUT" "$T/copy-bad.css"
printf ' ' >>"$T/copy-bad.css"
run "$S/tokens-copy.sh" --check "$T/copy-bad.css"
check "--check exits 1 after one byte of the copy changes" rc_is 1
check "and says how to update it" has "scripts/tokens-copy.sh $T/copy-bad.css"

# One byte of the source changes (the light accent-text).
cp -- "$TOKENS_COPY_SOURCE" "$T/source-orig.css"
cp -- "$TOKENS_COPY_SOURCE" "$T/edit.css"
awk '{ sub(/#B83A00/, "#B83A01") } 1' "$T/edit.css" >"$TOKENS_COPY_SOURCE"
run "$S/tokens-copy.sh" --check "$OUT"
check "--check exits 1 after one byte of the source changes" rc_is 1

run "$S/tokens-copy.sh" --check "$T/absent.css"
check "--check exits 2 for a missing FILE" rc_is 2
check "and names the file" has "absent.css"

# A token in one mode only.
awk '!/--color-warn: #B07600;/' "$T/source-orig.css" >"$TOKENS_COPY_SOURCE"
run "$S/tokens-copy.sh" "$T/one.css"
check "a token only in the dark block is refused, exit 2" rc_is 2
check "and the message names the token" has "--color-warn"
check "and no file is written" test ! -e "$T/one.css"
awk '!/--color-ok: #197B35;/' "$T/source-orig.css" >"$TOKENS_COPY_SOURCE"
run "$S/tokens-copy.sh" "$T/two.css"
check "a token only in the light block is refused, exit 2" rc_is 2
run "$S/tokens-copy.sh" --check "$OUT"
check "--check refuses such a source too, exit 2" rc_is 2

# The real source, from another directory.
unset TOKENS_COPY_SOURCE
(cd "$T" && "$S/tokens-copy.sh" "$T/real.css") >"$T/out" 2>&1; rc=$?
check "without the variable it reads the repo's source, from any directory" rc_is 0
check "and that copy checks" bash -c "cd / && '$S/tokens-copy.sh' --check '$T/real.css'"

export TOKENS_COPY_SOURCE="$T/source-orig.css"
run "$S/tokens-copy.sh" "$T/no-such-folder/copy.css"
check "a FILE in a folder that does not exist is refused, exit 2" rc_is 2
check "and the message says so" has "tokens-copy:"
check "and nothing is created" test ! -e "$T/no-such-folder"

# A token named twice in one mode.
awk '{ print } /--color-ok: #197B35;/ { print "  --color-ok: #197B36;" }' "$T/source-orig.css" >"$T/dup.css"
export TOKENS_COPY_SOURCE="$T/dup.css"
run "$S/tokens-copy.sh" "$T/dup-out.css"
check "a token named twice in one mode is refused, exit 2" rc_is 2
check "and the message names the token" has "--color-ok"

# The system-dark block and the data-theme dark rule disagree.
awk '/^@media \(prefers-color-scheme: dark\)/ { m = 1 } m && /--color-bg: #0B0D12;/ { sub(/#0B0D12/, "#0B0D13") } /^}/ { m = 0 } 1' \
  "$T/source-orig.css" >"$T/split.css"
export TOKENS_COPY_SOURCE="$T/split.css"
run "$S/tokens-copy.sh" "$T/split-out.css"
check "a system-dark block unlike the dark rule is refused, exit 2" rc_is 2
check "and the message names the token" has "--color-bg"
check "and no file is written" test ! -e "$T/split-out.css"
unset TOKENS_COPY_SOURCE

run "$S/tokens-copy.sh"
check "no FILE is a usage error, exit 2" rc_is 2

echo; [ "$fail" -eq 0 ] && echo "tokens-copy.sh: all ok" || echo "tokens-copy.sh: FAILURES"
exit "$fail"
