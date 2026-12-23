#!/usr/bin/env bash
# Report what each repo's guardrails.yaml guards, and flag a pattern that matches nothing.
#   guardrails-map.sh [--yggdrasil DIR] REPO_DIR...
# Runs gungnir's `guardrails check` on each REPO_DIR, from the umbrella's gungnir leaf (found through the umbrella's
# .gitmodules, so engine/gungnir once the leaves are grouped): it builds ./cmd/guardrails (GOWORK=off go build) into
# a temporary folder, then runs the binary.
# DIR is the umbrella (default: the yggdrasil folder beside this repo). Each REPO_DIR is made absolute first, since
# the command runs in gungnir; the output is the command's own, one line per guarded entry:
#   REPO_DIR<TAB>PATTERN<TAB>N files<TAB>WHY            and <TAB>UNMATCHED at the end when N is 0,
#   REPO_DIR: guards nothing                             when the repo has no guardrails.yaml.
# Exit code: the command's (0 all match, 1 a pattern matches nothing or a file is invalid), 2 for a usage error or
# a missing umbrella, gungnir or repo folder, or a gungnir that does not build (so a build failure is never taken for
# the 1 of an unmatched pattern). It writes nothing and uses the network only if go has to download.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=yggdrasil-scripts.sh
. "$HERE/yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-leaf.sh"
ygg_dir="$(ygg_default_umbrella "$YGG_SCRIPTS")"
usage() { echo "usage: guardrails-map.sh [--yggdrasil DIR] REPO_DIR..." >&2; exit 2; }
fail() { echo "guardrails-map: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --yggdrasil) [ $# -ge 2 ] || usage; ygg_dir="$2"; shift 2 ;;
    --) shift; break ;;
    -*) usage ;;
    *) break ;;
  esac
done
[ $# -gt 0 ] || usage
command -v go >/dev/null 2>&1 || fail "go is not installed"
[ -d "$ygg_dir" ] || fail "no umbrella folder at $ygg_dir (--yggdrasil)"
gungnir="$(ygg_leaf "$ygg_dir" gungnir)"
[ -d "$gungnir/cmd/guardrails" ] || fail "$gungnir/cmd/guardrails is missing"
repos=()
for d in "$@"; do
  [ -d "$d" ] || fail "no repo folder at $d"
  repos+=("$(cd "$d" && pwd)")
done
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
(cd "$gungnir" && GOWORK=off go build -o "$tmp/guardrails" ./cmd/guardrails) || fail "$gungnir/cmd/guardrails does not build"
rc=0
"$tmp/guardrails" check "${repos[@]}" || rc=$?
exit "$rc"
