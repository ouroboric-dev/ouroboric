#!/usr/bin/env bash
# Write a copy of the design tokens for a page in another repo, or check that a copy is current.
#   tokens-copy.sh [--check] FILE
# The source is docs/7-branding/identity/tokens.css of the repo this script lives in. FILE holds:
#   1. a first line: /* Copy of ouroboric docs/7-branding/identity/tokens.css at <commit>, sha256 <hex>. Written by
#      scripts/tokens-copy.sh: do not edit. */ where <commit> is the commit of this repo that last changed the source
#      (so unrelated commits do not change the copy) and <hex> is the SHA-256 of the source's bytes;
#   2. the source's text;
#   3. two generated rules, :root[data-theme="light"] and :root[data-theme="dark"], with every colour token of the
#      source's light block (@media (prefers-color-scheme: light)) and its color-scheme; the dark rule has the same
#      names with the values of the source's :root block. Type tokens are not repeated. A page sets the mode by hand
#      with data-theme on the root.
# --check writes nothing: exit 0 when FILE is what the script would write, 1 with the command that updates it when
# not, 2 when FILE is missing. A source with a colour token in one mode only is refused (exit 2), and nothing is
# written. Usage errors and other refusals also exit 2.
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

# tokens MODE: "name value" lines of the colour tokens of a mode, in source order. Light: every custom property of
# the @media (prefers-color-scheme: light) block. Dark: the custom properties of the :root blocks before it whose
# value is a hex colour.
tokens() {
  awk -v mode="$1" '
    /^@media[ ]*\(prefers-color-scheme:[ ]*light\)/ { media = 1; next }
    media && /^}/ { media = 0; next }  # the media block closes at a brace in column 0
    $0 ~ /^[ \t]+--[A-Za-z0-9-]+:[ ]*[^;]+;/ {
      line = $0; sub(/^[ \t]+/, "", line)
      name = line; sub(/:.*/, "", name)
      val = line; sub(/^[^:]*:[ ]*/, "", val); sub(/[ ]*;.*/, "", val)
      if (mode == "light" && media) print name, val
      if (mode == "dark" && !media && val ~ /^#[0-9A-Fa-f]+$/) print name, val
    }
  ' "$src"
}

tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
tokens light >"$tmp/light"
tokens dark >"$tmp/dark"
[ -s "$tmp/light" ] || die "$src has no colour tokens in its light block"
[ -s "$tmp/dark" ] || die "$src has no colour tokens in its :root block"
cut -d' ' -f1 "$tmp/light" | sort >"$tmp/light.names"
cut -d' ' -f1 "$tmp/dark" | sort >"$tmp/dark.names"
dup="$({ uniq -d "$tmp/light.names"; uniq -d "$tmp/dark.names"; } | tr '\n' ' ')"
[ -z "$dup" ] || die "$src names a colour token twice in one mode: ${dup% }"
only="$(comm -3 "$tmp/light.names" "$tmp/dark.names" | tr -d '\t' | tr '\n' ' ')"
[ -z "$only" ] || die "$src has a colour token in one mode only: ${only% }"

rule() { # MODE FILE: the generated rule, from the light block's order
  local mode="$1" vals="$2" name val
  echo ":root[data-theme=\"$mode\"] {"
  while read -r name _; do
    val="$(awk -v n="$name" '$1 == n { print $2 }' "$vals")"
    echo "  $name: $val;"
  done <"$tmp/light"
  echo "  color-scheme: $mode;"
  echo "}"
}

{
  echo "/* Copy of ouroboric $REL at $commit, sha256 $sha. Written by scripts/tokens-copy.sh: do not edit. */"
  cat -- "$src"
  [ -z "$(tail -c 1 -- "$src")" ] || echo
  rule light "$tmp/light"
  rule dark "$tmp/dark"
} >"$tmp/out"

if [ "$check" -eq 1 ]; then
  if cmp -s "$tmp/out" "$file"; then exit 0; fi
  echo "tokens-copy: $file is not the current copy; update it with: scripts/tokens-copy.sh $file" >&2
  exit 1
fi
cat -- "$tmp/out" >"$file"
