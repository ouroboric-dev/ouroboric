#!/usr/bin/env bash
# One run of the change graph on one backlog item (backlog-run-flow BR-T02). Agent-run.
#   scripts/ygg-backlog-run.sh [--folder DIR] [--config FILE] [--source REPO] [--ref REF] [--yggdrasil DIR]
#                              [--dry-run] [--any-ygg] B-nnn
# It makes a fresh clone of the umbrella REPO (default: this tree's `origin`) at REF (default `main`) with its
# submodules, so the run's project is the released pin and never your working copy; writes the brief of the item
# there (backlog-brief.py, read from the clone's own backlog); puts the umbrella and every leaf on a local branch
# main at the commit it is pinned at (a submodule update leaves them detached, and Odin lands on main); and starts
#   ygg run --project CLONE/products/yggdrasil --config FILE --graph voluspa/change --brief BRIEF
# with its output on the screen and in run.txt. Everything is in DIR/backlog-B-nnn-XXXXXX/ (clone/, brief.md,
# run.txt); DIR defaults to ~/ygg-it, FILE to DIR/factory.yaml (the operator's config, outside the clone). The script
# approves nothing: a stop at an approval point (exit 3) is read and answered by a person with `ygg approve` or
# `ygg review`, as ygg's own lines say. It exits with ygg's exit code: 0 done, 3 stopped, anything else a failure;
# 2 when it refused before ygg started (the item is not one a run can take, the config is missing, the ygg is not the
# one built from the clone's odin: ygg-build.sh builds it; --any-ygg skips that check). A refusal leaves no folder.
# --dry-run checks the item against --yggdrasil (default: this tree's), prints what it would do, and makes and starts
# nothing. YGG_CMD replaces `ygg` (a test's stub). It costs what the roles of the config cost: look at the config
# before a run that is not on a local model.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=ygg-build-facts.sh
. "$HERE/ygg-build-facts.sh"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-leaf.sh
. "$HERE/lib/ygg-leaf.sh"
dir="$HOME/ygg-it" config="" source="" ref=main umbrella="$(ygg_default_umbrella "$HERE")" dry=0 any_ygg=0 item=""
usage() { echo "usage: ygg-backlog-run.sh [--folder DIR] [--config FILE] [--source REPO] [--ref REF] [--yggdrasil DIR] [--dry-run] [--any-ygg] B-nnn" >&2; exit 2; }
fail() { echo "backlog-run: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --config) [ $# -ge 2 ] || usage; config="$2"; shift 2 ;;
    --source) [ $# -ge 2 ] || usage; source="$2"; shift 2 ;;
    --ref) [ $# -ge 2 ] || usage; ref="$2"; shift 2 ;;
    --yggdrasil) [ $# -ge 2 ] || usage; umbrella="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --any-ygg) any_ygg=1; shift ;;
    -*) usage ;;
    *) [ -z "$item" ] || usage; item="$1"; shift ;;
  esac
done
[ -n "$item" ] || usage
[[ $item =~ ^B-[0-9]+$ ]] || fail "'$item' is not a backlog item id (B-nnn)"
for tool in git python3; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
mkdir -p -- "$dir" 2>/dev/null
dir="$(cd "$dir" 2>/dev/null && pwd)" || fail "no folder $dir (--folder)"
[ -n "$config" ] || config="$dir/factory.yaml"
[ -f "$config" ] || fail "the config $config is missing (--config): it names the roles, the engine and the caps of the run"
config="$(cd "$(dirname "$config")" && pwd)/$(basename "$config")"
if [ -z "$source" ]; then
  source="$(git -C "$HERE/.." remote get-url origin 2>/dev/null)" || fail "this tree has no origin to clone; give --source REPO"
fi
read -r -a ygg <<<"${YGG_CMD:-ygg}"
brief_py="$HERE/backlog-brief.py"

if [ "$dry" = 1 ]; then
  umbrella="$(cd "$umbrella" 2>/dev/null && pwd)" || fail "no folder $umbrella (--yggdrasil)"
  python3 -I "$brief_py" --yggdrasil "$umbrella" "$item" >/dev/null || exit 2
  ygg_guard backlog-run "$(ygg_leaf "$umbrella" odin)" "$any_ygg" 1 "${YGG_CMD:-}"
  echo "backlog-run: dry run: $item can be run; nothing is made or started."
  echo "backlog-run: it would clone $source at $ref into a new folder under $dir, write the brief there, then run:"
  echo "  ${ygg[*]} run --project <clone>/products/yggdrasil --config $config --graph voluspa/change --brief <brief>"
  exit 0
fi

work="$(mktemp -d "$dir/backlog-$item-XXXXXX")" || fail "cannot make a folder in $dir"
refuse() { rm -rf -- "$work"; fail "$*"; }
git clone -q --branch "$ref" -- "$source" "$work/clone" 2>"$work/clone.err" || { m="$(cat "$work/clone.err")"; refuse "cannot clone $source at $ref: $m"; }
proj="$work/clone/products/yggdrasil"
[ -d "$proj" ] || refuse "$source at $ref has no products/yggdrasil"
git -C "$work/clone" submodule update --init --recursive -q -- products/yggdrasil 2>"$work/clone.err" || { m="$(cat "$work/clone.err")"; refuse "cannot check out the submodules of products/yggdrasil: $m"; }
# A submodule update leaves each repo on a detached HEAD with no branch main, and Odin lands on a leaf's main and
# commits the pointer on the umbrella's: every repo of the project gets a local main at the commit it is pinned at.
git -C "$proj" checkout -q -B main HEAD 2>"$work/clone.err" || { m="$(cat "$work/clone.err")"; refuse "cannot put the umbrella on a branch main: $m"; }
git -C "$proj" submodule foreach --recursive -q 'git checkout -q -B main HEAD' >/dev/null 2>"$work/clone.err" || { m="$(cat "$work/clone.err")"; refuse "cannot put the leaves on a branch main: $m"; }
python3 -I "$brief_py" --yggdrasil "$proj" --out "$work/brief.md" "$item" 2>"$work/brief.err" || { m="$(sed 's/^backlog-brief: //' "$work/brief.err")"; refuse "$m"; }
ygg_guard backlog-run "$(ygg_leaf "$proj" odin)" "$any_ygg" 0 "${YGG_CMD:-}" || { rm -rf -- "$work"; exit 2; }
rm -f -- "$work/clone.err" "$work/brief.err"

echo "backlog-run: $item: running the change graph in $work"
"${ygg[@]}" run --project "$proj" --config "$config" --graph voluspa/change --brief "$work/brief.md" 2>&1 | tee "$work/run.txt"
rc="${PIPESTATUS[0]}"
case "$rc" in
  0) echo "backlog-run: $item: the run is done. Its folder: $work" ;;
  3) echo "backlog-run: $item: the run stopped at an approval point. This script approves nothing: read the gate file, then answer with the ygg line above. Its folder: $work" ;;
  *) echo "backlog-run: $item: the run failed (exit $rc). Its folder: $work" ;;
esac
exit "$rc"
