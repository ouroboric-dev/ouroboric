#!/usr/bin/env bash
# Write a copy of the design tokens for a page in another repo, or check that a copy is current.
#   tokens-copy.sh [--check] FILE
# The source is docs/7-branding/identity/tokens.css of the repo this script lives in. FILE holds:
#   1. a first line: /* Copy of ouroboric docs/7-branding/identity/tokens.css at <commit>, sha256 <hex>. Written by
#      scripts/tokens-copy.sh: do not edit. */ where <commit> is the commit of this repo that last changed the source
#      (so unrelated commits do not change the copy) and <hex> is the SHA-256 of the source's bytes;
#   2. the source's text;
#   3. nothing else: the source already sets the mode by hand. Its :root block is the light palette (the default), its
#      @media (prefers-color-scheme: dark) block applies the dark palette to a page without data-theme="light", and its
#      :root[data-theme="dark"] rule is the same dark palette for a page that sets data-theme="dark".
# --check writes nothing: exit 0 when FILE is what the script would write, 1 with the command that updates it when
# not, 2 when FILE is missing. A source is refused (exit 2), and nothing is written, when it has a colour token in one
# mode only, names a token twice in one block, or when its system-dark block and its dark rule differ.
# Usage errors and other refusals also exit 2.
# For tests: TOKENS_COPY_SOURCE names another source file (the commit is still the repo's).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
REL="docs/7-branding/identity/tokens.css"
die() { echo "tokens-copy: $*" >&2; exit 2; }
usage() { echo "usage: tokens-copy.sh [--check] FILE" >&2; exit 2; }

check=0
if [ "${1:-}" = "--check" ]; then check=1; shift; fi
[ $# -eq 1 ] || usage
case "$1" in -*) usage ;; esac
file="$1"
src="${TOKENS_COPY_SOURCE:-$ROOT/$REL}"
[ -f "$src" ] || die "no source at $src"
if [ "$check" -eq 1 ]; then
  [ -f "$file" ] || die "no file at $file (write it with: scripts/tokens-copy.sh $file)"
else
  [ -d "$(dirname -- "$file")" ] || die "no folder for $file"
  [ ! -d "$file" ] || die "$file is a folder"
  { [ -w "$(dirname -- "$file")" ] && { [ ! -e "$file" ] || [ -w "$file" ]; }; } || die "cannot write $file"
fi

commit="$(git -C "$ROOT" log -1 --format=%H -- "$REL" 2>/dev/null)" || commit=""
[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || die "cannot find the commit that last changed $REL in $ROOT"
sha="$(sha256sum -- "$src" | cut -d' ' -f1)"

# colours BLOCK: "name value" lines of the hex-colour custom properties of one block of the source, in source order.
# BLOCK is light (the :root block), system (the block inside @media (prefers-color-scheme: dark)) or dark (the
# :root[data-theme="dark"] rule). A block closes at a brace in column 0 or, inside the media query, at a brace that
# closes the nested rule.
colours() {
  awk -v want="$1" '
    /^:root[ ]*\{/ { cur = "light"; next }
    /^:root\[data-theme="dark"\][ ]*\{/ { cur = "dark"; next }
    /^@media[ ]*\(prefers-color-scheme:[ ]*dark\)/ { media = 1; next }
    media && /^[ \t]+:root[^{]*\{/ { cur = "system"; next }
    /^[ \t]*\}/ { if (cur != "") cur = ""; else if (/^\}/) media = 0; next }
    cur == want && $0 ~ /^[ \t]+--[A-Za-z0-9-]+:[ ]*#[0-9A-Fa-f]+;/ {
      line = $0; sub(/^[ \t]+/, "", line)
      name = line; sub(/:.*/, "", name)
      val = line; sub(/^[^:]*:[ ]*/, "", val); sub(/[ ]*;.*/, "", val)
      print name, val
    }
  ' "$src"
}

tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
colours light >"$tmp/light"
colours dark >"$tmp/dark"
colours system >"$tmp/system"
[ -s "$tmp/light" ] || die "$src has no colour tokens in its :root block"
[ -s "$tmp/dark" ] || die "$src has no colour tokens in its :root[data-theme=\"dark\"] rule"
cut -d' ' -f1 "$tmp/light" | sort >"$tmp/light.names"
cut -d' ' -f1 "$tmp/dark" | sort >"$tmp/dark.names"
dup="$({ uniq -d "$tmp/light.names"; uniq -d "$tmp/dark.names"; } | tr '\n' ' ')"
[ -z "$dup" ] || die "$src names a colour token twice in one mode: ${dup% }"
only="$(comm -3 "$tmp/light.names" "$tmp/dark.names" | tr -d '\t' | tr '\n' ' ')"
[ -z "$only" ] || die "$src has a colour token in one mode only: ${only% }"
differ="$(diff <(sort "$tmp/dark") <(sort "$tmp/system") || true)"
differ="$(printf '%s\n' "$differ" | { grep '^[<>]' || true; } | cut -c3- | cut -d' ' -f1 | sort -u | tr '\n' ' ')"
[ -z "$differ" ] || die "$src: the system-dark block and the dark rule differ on: ${differ% }"

{
  echo "/* Copy of ouroboric $REL at $commit, sha256 $sha. Written by scripts/tokens-copy.sh: do not edit. */"
  cat -- "$src"
  [ -z "$(tail -c 1 -- "$src")" ] || echo
} >"$tmp/out"

if [ "$check" -eq 1 ]; then
  if cmp -s "$tmp/out" "$file"; then exit 0; fi
  echo "tokens-copy: $file is not the current copy; update it with: scripts/tokens-copy.sh $file" >&2
  exit 1
fi
cat -- "$tmp/out" >"$file"
