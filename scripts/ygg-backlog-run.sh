#!/usr/bin/env bash
# One run of the change graph on one backlog item (backlog-run-flow BR-T02). Agent-run.
#   scripts/ygg-backlog-run.sh [--folder DIR] [--config FILE] [--source REPO] [--ref REF] [--ygg-ref REF] [--yggdrasil DIR]
#                              [--dry-run] [--any-ygg] B-nnn
# It makes the project of the run afresh: a clone of yggdrasil of its own (not a submodule of the umbrella: Gleipnir's
# sandbox wants each leaf's git dir inside <project>/.git/modules) at the commit the umbrella REPO (default: this
# tree's `origin`) at REF (default `main`) pins for products/yggdrasil, with its submodules, so the run works on the
# released pin and never on your working copy; writes the brief of the item (backlog-brief.py, read from the project's
# own backlog) and makes it the root of its own tree (one local commit that adds root: true to its umbrella.yaml;
# Odin runs a tree from its root); puts the project and every leaf on a local branch main at the commit each is pinned at (a submodule
# update leaves them detached, and Odin lands on main); and starts
#   ygg run --project PROJECT --config FILE --graph voluspa/change --brief BRIEF --disposable-clone
# (--disposable-clone marks the clone this script made as safe for `ygg run rm --level clone` to delete whole)
# with its output on the screen and in run.txt. Everything is in DIR/backlog-B-nnn-XXXXXX/ (project/, brief.md,
# run.txt); DIR defaults to ~/ygg-it, FILE to DIR/factory.yaml (the operator's config, outside the project). The script
# approves nothing: a stop at an approval point (exit 3) is read and answered by a person with `ygg run approve` or
# `ygg run review`, as ygg's own lines say. It exits with ygg's exit code: 0 done, 3 stopped, anything else a failure;
# 2 when it refused before ygg started (the item is not one a run can take, the config is missing, the ygg is not the
# one built from the project's odin: ygg-build.sh builds it; --any-ygg skips that check). A refusal leaves no folder.
# --ygg-ref REF puts the project at that ref of yggdrasil (a branch, a tag or a commit) instead of the pin: for a pilot
# while the pin is stale (the leaves' checks and configs are the ones the pin holds), never for a release.
# --dry-run checks the item against --yggdrasil (default: this tree's), prints what it would do, and makes and starts
# nothing. YGG_CMD replaces `ygg` (a test's stub). It costs what the roles of the config cost: look at the config
# before a run that is not on a local model.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=yggdrasil-scripts.sh
. "$HERE/yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-home.sh"
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/ygg-build-facts.sh"
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-leaf.sh"
dir="" config="" source="" ref=main yref="" umbrella="$(ygg_default_umbrella "$YGG_SCRIPTS")" dry=0 any_ygg=0 item=""
usage() { echo "usage: ygg-backlog-run.sh [--folder DIR] [--config FILE] [--source REPO] [--ref REF] [--ygg-ref REF] [--yggdrasil DIR] [--dry-run] [--any-ygg] B-nnn" >&2; exit 2; }
fail() { echo "backlog-run: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --config) [ $# -ge 2 ] || usage; config="$2"; shift 2 ;;
    --source) [ $# -ge 2 ] || usage; source="$2"; shift 2 ;;
    --ref) [ $# -ge 2 ] || usage; ref="$2"; shift 2 ;;
    --ygg-ref) [ $# -ge 2 ] || usage; yref="$2"; shift 2 ;;
    --yggdrasil) [ $# -ge 2 ] || usage; umbrella="$2"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --any-ygg) any_ygg=1; shift ;;
    -*) usage ;;
    *) [ -z "$item" ] || usage; item="$1"; shift ;;
  esac
done
dir="$(ygg_folder "$dir")" || exit 2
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
  echo "  ${ygg[*]} run --project <project> --config $config --graph voluspa/change --brief <brief> --disposable-clone"
  exit 0
fi

work="$(mktemp -d "$dir/backlog-$item-XXXXXX")" || fail "cannot make a folder in $dir"
proj="$work/project"
chmod 755 "$work" # a sandbox's user reaches the project through it, as it does the folder of the smoke scripts
refuse() { rm -rf -- "$work"; fail "$*"; }
# The project is a clone of yggdrasil of its own, at the commit the umbrella REF pins: Gleipnir's sandbox wants a leaf's git
# dir inside <project>/.git/modules, and a project that is itself a submodule of the umbrella keeps its git dir (and its
# leaves') in the umbrella's .git/modules, outside it. The umbrella is cloned bare of files only to read the pin and the URL.
ouro="$work/ouroboric.tmp"
git clone -q --no-checkout --branch "$ref" -- "$source" "$ouro" 2>"$work/clone.err" || { m="$(cat "$work/clone.err")"; refuse "cannot clone $source at $ref: $m"; }
pin="$(git -C "$ouro" ls-tree HEAD products/yggdrasil 2>/dev/null | awk '$1 == "160000" {print $3}')"
[ -n "$pin" ] || refuse "$source at $ref has no products/yggdrasil submodule"
{ git -C "$ouro" checkout -q HEAD -- .gitmodules products/yggdrasil && git -C "$ouro" submodule init -q -- products/yggdrasil; } 2>"$work/clone.err" || { m="$(cat "$work/clone.err")"; refuse "cannot read the submodule products/yggdrasil of $source: $m"; }
ygg_url="$(git -C "$ouro" config --get submodule.products/yggdrasil.url)" || refuse "no URL for products/yggdrasil in $source"
git clone -q -- "$ygg_url" "$proj" 2>"$work/clone.err" || { m="$(cat "$work/clone.err")"; refuse "cannot clone $ygg_url: $m"; }
rm -rf -- "$ouro"
# Every repo of the project gets a local main at the commit it is pinned at (a submodule update leaves them detached,
# and Odin lands on a leaf's main and commits the pointer on the umbrella's).
target="$pin"
if [ -n "$yref" ]; then
  target="$(git -C "$proj" rev-parse -q --verify "origin/$yref^{commit}" 2>/dev/null || git -C "$proj" rev-parse -q --verify "$yref^{commit}" 2>/dev/null)" || refuse "no ref $yref in $ygg_url (--ygg-ref)"
  echo "backlog-run: the project is at $yref (${target:0:12}), not the pin (${pin:0:12}): a run from a ref is for a pilot, a release moves the pin"
fi
git -C "$proj" checkout -q -B main "$target" 2>"$work/clone.err" || { m="$(cat "$work/clone.err")"; refuse "cannot check out $target of $ygg_url: $m"; }
# Odin runs a tree from its root, and Gleipnir wants the root's own git dir: the project is made the root of its own tree,
# in one local commit that no pull request takes (phase 2 of ygg-run-prs.sh takes the run's documents and pointers only).
[ -f "$proj/umbrella.yaml" ] || refuse "the project has no umbrella.yaml at the pin $pin"
if ! grep -q -x 'root: true' "$proj/umbrella.yaml"; then
  { printf 'root: true\n'; cat "$proj/umbrella.yaml"; } >"$proj/umbrella.yaml.new" || refuse "cannot write the umbrella.yaml of the project"
  mv -- "$proj/umbrella.yaml.new" "$proj/umbrella.yaml"
  git -C "$proj" add umbrella.yaml
  git -C "$proj" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "ygg-backlog-run: run this project as the root of its own tree" || refuse "cannot make the project the root of its tree"
fi
git -C "$proj" submodule update --init --recursive -q 2>"$work/clone.err" || { m="$(cat "$work/clone.err")"; refuse "cannot check out the submodules of the project: $m"; }
git -C "$proj" submodule foreach --recursive -q 'git checkout -q -B main HEAD' >/dev/null 2>"$work/clone.err" || { m="$(cat "$work/clone.err")"; refuse "cannot put the leaves on a branch main: $m"; }
python3 -I "$brief_py" --yggdrasil "$proj" --out "$work/brief.md" "$item" 2>"$work/brief.err" || { m="$(sed 's/^backlog-brief: //' "$work/brief.err")"; refuse "$m"; }
ygg_guard backlog-run "$(ygg_leaf "$proj" odin)" "$any_ygg" 0 "${YGG_CMD:-}" || { rm -rf -- "$work"; exit 2; }
rm -f -- "$work/clone.err" "$work/brief.err"

echo "backlog-run: $item: running the change graph in $work"
"${ygg[@]}" run --project "$proj" --config "$config" --graph voluspa/change --brief "$work/brief.md" --disposable-clone 2>&1 | tee "$work/run.txt"
rc="${PIPESTATUS[0]}"
case "$rc" in
  0) echo "backlog-run: $item: the run is done. Its folder: $work" ;;
  3) echo "backlog-run: $item: the run stopped at an approval point. This script approves nothing: read the gate file, then answer with the ygg line above. Its folder: $work" ;;
  *) echo "backlog-run: $item: the run failed (exit $rc). Its folder: $work" ;;
esac
exit "$rc"
