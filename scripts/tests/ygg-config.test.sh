#!/usr/bin/env bash
# Tests for lib/ygg-config.sh.   scripts/tests/ygg-config.test.sh
# shellcheck disable=SC2329 # check calls same by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/.."
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi
}
# shellcheck source-path=SCRIPTDIR source=../lib/ygg-config.sh
. "$S/lib/ygg-config.sh" || { echo "FAIL lib/ygg-config.sh cannot be sourced"; exit 1; }
same() { # NAME INPUT WANT: the whole file after the strip is WANT
  printf '%s' "$2" >"$T/f"; ygg_strip_mounts "$T/f"; [ "$(cat "$T/f"; echo x)" = "$3
x" ]
}
check "flow entries" same x $'sandbox:\n  engine: unix:///s\n  mounts:\n    - { host: /h, engine: /e }\ngrader:\n  timeout: 1m\n' $'sandbox:\n  engine: unix:///s\ngrader:\n  timeout: 1m'
check "two entries" same x $'sandbox:\n  mounts:\n    - { host: /a, engine: /b }\n    - { host: /c, engine: /d }\n  engine: unix:///s\n' $'sandbox:\n  engine: unix:///s'
check "block entries" same x $'sandbox:\n  mounts:\n    - host: /a\n      engine: /b\n  engine: unix:///s\n' $'sandbox:\n  engine: unix:///s'
check "entries at the key's own indent" same x $'sandbox:\n  mounts:\n  - { host: /a, engine: /b }\n  engine: unix:///s\n' $'sandbox:\n  engine: unix:///s'
check "no mounts: the file is as it was" same x $'sandbox:\n  engine: unix:///s\n' $'sandbox:\n  engine: unix:///s'
check "mounts: last in the file" same x $'sandbox:\n  engine: unix:///s\n  mounts:\n    - { host: /a, engine: /b }\n' $'sandbox:\n  engine: unix:///s'
check "a comment after the key" same x $'sandbox:\n  mounts:   # the bind mount\n    - { host: /a, engine: /b }\nrealms:\n  dir: /r\n' $'sandbox:\nrealms:\n  dir: /r'
check "blank lines that end the block are kept" same x $'sandbox:\n  mounts:\n    - { host: /a, engine: /b }\n\nrealms:\n  dir: /r\n' $'sandbox:\n\nrealms:\n  dir: /r'
check "a key that only contains the word is kept" same x $'notes: mounts: are optional\nmounts_note: x\n' $'notes: mounts: are optional\nmounts_note: x'
[ "$fail" -eq 0 ] && echo "ygg-config.test.sh: all ok" || echo "ygg-config.test.sh: FAILURES"
exit "$fail"
