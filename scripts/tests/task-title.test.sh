#!/usr/bin/env bash
# Tests for the task PR-title workflow template.   scripts/tests/task-title.test.sh
# The regex is extracted from scripts/templates/ci/task.yml at test time, so the
# test checks the expression the workflow actually runs, not a copy of it.
# shellcheck disable=SC2329  # the case functions are called by check
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WF="$HERE/../templates/ci/task.yml"
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }

[ -f "$WF" ] || { echo "FAIL $WF: no such template"; exit 1; }
re="$(sed -n "s/.*grep -Eq '\\(.*\\)'.*/\\1/p" "$WF" | head -n 1)"
[ -n "$re" ] || { echo "FAIL $WF: no grep -Eq '...' expression to extract"; exit 1; }

check "the extracted expression is the ou- id regex" [ "$re" = '(^|[^A-Za-z0-9_])ou-[a-z0-9]{3,8}(\.[0-9]+)*([^A-Za-z0-9_.]|$)' ]
check "the workflow is named task" grep -qx 'name: task' "$WF"
check "the workflow has a job named task" grep -qx '  task:' "$WF"
check "the workflow runs on pull_request" grep -qx '  pull_request:' "$WF"
check "the workflow runs on opened, edited, reopened and synchronize" \
  grep -qxF '    types: [opened, edited, reopened, synchronize]' "$WF"

title_ok() { printf '%s' "$1" | grep -Eq -- "$re"; }
title_bad() { ! title_ok "$1"; } # the ! is a keyword, so it cannot go through check() as an argument
check "title with id in parentheses passes" title_ok "Add the frame (ou-e7q.1)"
check "title with bare id passes" title_ok "Add the frame ou-e7q.1"
check "title without id fails" title_bad "Add the frame"
check "org name alone fails" title_bad "Pin yggdrasil (ouroboric-dev)"
check "nested id ou-kjk.10 passes" title_ok "Fix the thing (ou-kjk.10)"
check "too-short suffix ou-ab fails" title_bad "Fix the thing (ou-ab)"
check "id inside a word fails" title_bad "Fix thou-abc"
check "id prefix longer than 8 fails" title_bad "Fix ou-abcdefghij"
check "trailing word character after suffix fails" title_bad "Fix ou-kjk.9x"
check "id followed by a word passes" title_ok "Fix ou-kjk.9 extra"

exit $fail
