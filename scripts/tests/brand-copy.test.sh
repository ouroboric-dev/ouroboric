#!/usr/bin/env bash
# Tests for brand_copy.py.   scripts/tests/brand-copy.test.sh
# Each case builds a brand source (an ouroboric-like folder with docs/7-branding/DESIGN.md and identity/tokens.css)
# and a product folder in a temp dir, runs the script on them, and checks the result. One case serves the source as a
# bare git repo over file://, as a product's lint fetches ouroboric's main. Standard library only.
# shellcheck disable=SC2329  # the case functions are called by check
set -uo pipefail
export PYTHONDONTWRITEBYTECODE=1
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
bc() { python3 -I -B "$SCRIPTS/brand_copy.py" "$@"; }

# source <dir>: a brand source with a header of four brand groups and one other, a preamble, and three sections
source_at() {
  mkdir -p "$1/docs/7-branding/identity"
  cat >"$1/docs/7-branding/DESIGN.md" <<'EOF'
---
name: Acme
description: The Acme brand.
colors:
  bg: "#000000"
  accent: "#FF4F00"
typography:
  ui:
    fontFamily: "Inter, sans-serif"
rounded:
  md: "2px"
spacing:
  space-1: "8px"
components:
  diagram-gate:
    backgroundColor: "{colors.accent}"
---

# Design System: Acme

Scope: the brand itself; this preamble is not copied.

## Overview

**Creative North Star: "The Ring"**

## Colors

### Named Rules

**The One Gate Rule.** Orange marks a decision.

```md
## Not a heading: inside a code fence
```

## Do's and Don'ts

- **Don't** use orange for errors.
EOF
  printf ':root { --bg: #000000; }\n' >"$1/docs/7-branding/identity/tokens.css"
}
# product <dir>: a product DESIGN.md with its own header and sections, and a tokens copy of the source at <src>
product_at() {
  mkdir -p "$1/page"
  cat >"$1/DESIGN.md" <<'EOF'
---
name: Viewer
description: A product.
components:
  value-button:
    textColor: "#FFFFFF"
---

# Design System: Viewer

## Overview

The product's own direction.

## Layout

**The Overview First Rule.** A pack opens closed.
EOF
  local sum
  sum="$(sha256sum "$2/docs/7-branding/identity/tokens.css" | cut -d' ' -f1)"
  printf '/* Copy of ouroboric docs/7-branding/identity/tokens.css at 0123456789abcdef0123456789abcdef01234567, sha256 %s. Written by scripts/tokens-copy.sh: do not edit. */\n:root { --bg: #000000; }\n' "$sum" >"$1/page/tokens.css"
}
fresh() { rm -rf -- "${T:?}/${1:?}"; source_at "$T/$1/src"; product_at "$T/$1/prod" "$T/$1/src"; }

write_inserts_both_blocks() {
  fresh w1
  bc --source "$T/w1/src" "$T/w1/prod/DESIGN.md" >/dev/null || return 1
  local f="$T/w1/prod/DESIGN.md"
  grep -q '^# brand:start ouroboric docs/7-branding/DESIGN.md sha256 [0-9a-f]\{64\}' "$f" &&
    grep -q '^# brand:end$' "$f" &&
    grep -q '^<!-- brand:start ouroboric docs/7-branding/DESIGN.md sha256 [0-9a-f]\{64\}' "$f" &&
    grep -q '^<!-- brand:end -->$' "$f" &&
    grep -q '^## Brand: Acme$' "$f"
}
header_takes_the_four_groups_only() {
  fresh w2
  bc --source "$T/w2/src" "$T/w2/prod/DESIGN.md" >/dev/null || return 1
  local head
  head="$(sed -n '/^# brand:start/,/^# brand:end/p' "$T/w2/prod/DESIGN.md")"
  grep -q '^colors:' <<<"$head" && grep -q '^typography:' <<<"$head" && grep -q '^rounded:' <<<"$head" &&
    grep -q '^spacing:' <<<"$head" && ! grep -q 'diagram-gate' <<<"$head" && ! grep -q '^name:' <<<"$head"
}
header_block_sits_in_the_front_matter() {
  fresh w3
  bc --source "$T/w3/src" "$T/w3/prod/DESIGN.md" >/dev/null || return 1
  # the front matter is lines 1 .. the second "---"; the block is inside it, and the product's keys stay
  awk 'NR==1 && $0!="---" {exit 1} NR>1 && $0=="---" {print NR; exit}' "$T/w3/prod/DESIGN.md" >"$T/w3/end" || return 1
  local end start
  end="$(cat "$T/w3/end")"
  start="$(grep -n '^# brand:start' "$T/w3/prod/DESIGN.md" | cut -d: -f1)"
  [ -n "$end" ] && [ "$start" -lt "$end" ] && grep -q '^name: Viewer$' "$T/w3/prod/DESIGN.md" &&
    grep -q '^  value-button:$' "$T/w3/prod/DESIGN.md"
}
section_comes_before_the_first_product_section() {
  fresh w4
  bc --source "$T/w4/src" "$T/w4/prod/DESIGN.md" >/dev/null || return 1
  local brand own
  brand="$(grep -n '^## Brand: Acme$' "$T/w4/prod/DESIGN.md" | cut -d: -f1)"
  own="$(grep -n "^## Overview$" "$T/w4/prod/DESIGN.md" | cut -d: -f1)"
  [ -n "$brand" ] && [ -n "$own" ] && [ "$brand" -lt "$own" ]
}
headings_go_down_one_level_outside_fences() {
  fresh w5
  bc --source "$T/w5/src" "$T/w5/prod/DESIGN.md" >/dev/null || return 1
  local f="$T/w5/prod/DESIGN.md"
  grep -q '^### Overview$' "$f" && grep -q '^### Colors$' "$f" && grep -q '^#### Named Rules$' "$f" &&
    grep -q "^### Do's and Don'ts$" "$f" && grep -q '^## Not a heading: inside a code fence$' "$f" &&
    ! grep -q 'this preamble is not copied' "$f"
}
write_twice_changes_nothing() {
  fresh w6
  bc --source "$T/w6/src" "$T/w6/prod/DESIGN.md" >/dev/null || return 1
  cp "$T/w6/prod/DESIGN.md" "$T/w6/first"
  bc --source "$T/w6/src" "$T/w6/prod/DESIGN.md" >/dev/null || return 1
  cmp -s "$T/w6/first" "$T/w6/prod/DESIGN.md"
}
check_passes_after_write() {
  fresh c1
  bc --source "$T/c1/src" "$T/c1/prod/DESIGN.md" >/dev/null || return 1
  bc --check --source "$T/c1/src" --tokens "$T/c1/prod/page/tokens.css" "$T/c1/prod/DESIGN.md" >/dev/null
}
check_fails_when_the_brand_moved() {
  fresh c2
  bc --source "$T/c2/src" "$T/c2/prod/DESIGN.md" >/dev/null || return 1
  sed -i 's/marks a decision/marks a human decision/' "$T/c2/src/docs/7-branding/DESIGN.md"
  local out rc
  out="$(bc --check --source "$T/c2/src" "$T/c2/prod/DESIGN.md" 2>&1)"; rc=$?
  [ "$rc" -eq 1 ] && grep -q 'brand-copy' <<<"$out" && grep -qi 'behind the brand' <<<"$out"
}
check_fails_on_an_edit_inside_a_block() {
  fresh c3
  bc --source "$T/c3/src" "$T/c3/prod/DESIGN.md" >/dev/null || return 1
  sed -i 's/space-1: "8px"/space-1: "4px"/' "$T/c3/prod/DESIGN.md"
  bc --check --source "$T/c3/src" "$T/c3/prod/DESIGN.md" >/dev/null 2>&1
  [ $? -eq 1 ]
}
check_fails_on_a_brand_group_outside_the_block() {
  fresh c4
  bc --source "$T/c4/src" "$T/c4/prod/DESIGN.md" >/dev/null || return 1
  sed -i 's/^components:$/spacing:\n  map-gap: "6px"\ncomponents:/' "$T/c4/prod/DESIGN.md"
  local out rc
  out="$(bc --check --source "$T/c4/src" "$T/c4/prod/DESIGN.md" 2>&1)"; rc=$?
  [ "$rc" -eq 1 ] && grep -q 'spacing' <<<"$out"
}
check_fails_on_a_missing_block_and_write_restores_it() {
  fresh c5
  bc --source "$T/c5/src" "$T/c5/prod/DESIGN.md" >/dev/null || return 1
  sed -i '/^<!-- brand:start/,/^<!-- brand:end -->$/d' "$T/c5/prod/DESIGN.md"
  bc --check --source "$T/c5/src" "$T/c5/prod/DESIGN.md" >/dev/null 2>&1
  [ $? -eq 1 ] || return 1
  bc --source "$T/c5/src" "$T/c5/prod/DESIGN.md" >/dev/null &&
    bc --check --source "$T/c5/src" "$T/c5/prod/DESIGN.md" >/dev/null
}
check_fails_on_a_stale_tokens_copy() {
  fresh c6
  bc --source "$T/c6/src" "$T/c6/prod/DESIGN.md" >/dev/null || return 1
  printf ':root { --bg: #111111; }\n' >"$T/c6/src/docs/7-branding/identity/tokens.css"
  local out rc
  out="$(bc --check --source "$T/c6/src" --tokens "$T/c6/prod/page/tokens.css" "$T/c6/prod/DESIGN.md" 2>&1)"; rc=$?
  [ "$rc" -eq 1 ] && grep -q 'tokens-copy.sh' <<<"$out"
}
check_reads_the_brand_from_a_fetched_main() {
  fresh f1
  bc --source "$T/f1/src" "$T/f1/prod/DESIGN.md" >/dev/null || return 1
  mkdir -p "$T/f1/git/acme"
  git -C "$T/f1/src" init -q -b main && git -C "$T/f1/src" add -A &&
    git -C "$T/f1/src" -c user.name=t -c user.email=t@t commit -qm src &&
    git clone -q --bare "$T/f1/src" "$T/f1/git/acme/brand" || return 1
  bc --check --root acme/brand --github "file://$T/f1/git/" --tokens "$T/f1/prod/page/tokens.css" \
    "$T/f1/prod/DESIGN.md" >/dev/null
}
write_refuses_a_fetched_source() {
  fresh u1
  bc --root acme/brand "$T/u1/prod/DESIGN.md" >/dev/null 2>&1
  [ $? -eq 2 ]
}
usage_errors_exit_2() {
  fresh u2
  bc --check "$T/u2/prod/DESIGN.md" >/dev/null 2>&1; local a=$?
  bc --source "$T/u2/src" --source "$T/u2/src" "$T/u2/prod/DESIGN.md" >/dev/null 2>&1; local b=$?
  bc --check --source "$T/u2/src" "$T/u2/prod/MISSING.md" >/dev/null 2>&1; local c=$?
  [ "$a" -eq 2 ] && [ "$b" -eq 2 ] && [ "$c" -eq 2 ]
}

check "write puts the header block and the section in" write_inserts_both_blocks
check "the header block holds colors, typography, rounded and spacing only" header_takes_the_four_groups_only
check "the header block sits inside the front matter, with the product's keys" header_block_sits_in_the_front_matter
check "the brand section comes before the product's first section" section_comes_before_the_first_product_section
check "headings go down one level, not inside code fences; the preamble stays out" headings_go_down_one_level_outside_fences
check "writing twice changes nothing" write_twice_changes_nothing
check "--check passes right after a write" check_passes_after_write
check "--check fails when the brand moved, naming the command" check_fails_when_the_brand_moved
check "--check fails on an edit inside a block" check_fails_on_an_edit_inside_a_block
check "--check fails when the product's header sets a brand group" check_fails_on_a_brand_group_outside_the_block
check "--check fails on a missing block; a write restores it" check_fails_on_a_missing_block_and_write_restores_it
check "--check fails on a stale tokens copy, naming tokens-copy.sh" check_fails_on_a_stale_tokens_copy
check "--check reads the brand from a fetched main" check_reads_the_brand_from_a_fetched_main
check "a write refuses a fetched source" write_refuses_a_fetched_source
check "usage errors exit 2" usage_errors_exit_2
exit "$fail"
