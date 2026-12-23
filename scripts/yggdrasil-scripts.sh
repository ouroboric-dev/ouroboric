#!/usr/bin/env bash
# Sourced by the scripts of this umbrella: sets YGG_SCRIPTS to the scripts/ folder of yggdrasil, where the helpers they
# source and call live (ygg-engine.sh, ygg-build.sh, lib/ygg-home.sh and the rest; B-541, B-567).
#   . "$HERE/yggdrasil-scripts.sh"        # HERE is this scripts folder (a test in tests/ sets YGG_SCRIPTS_FROM to it first)
# Looked for, in this order, the first folder that has lib/:
#   1. YGG_SCRIPTS, when set (it is then the only place looked in);
#   2. HERE/../products/yggdrasil/scripts: this checkout's own submodule;
#   3. the same folder of the umbrella's main checkout, found through git's common dir: a fresh `git worktree add` of the
#      umbrella has an empty products/yggdrasil, and an agent works in such a worktree, so its scripts (as-bot.sh above all)
#      must run there. The main checkout is the human's: its folder is read, never changed.
# Exit 2 with the way to get the helpers when none is found, so a script never fails with a bare "No such file".
_ygg_scripts_find() {
  local here="$1" d common root
  if [ -n "${YGG_SCRIPTS+x}" ]; then
    [ -d "$YGG_SCRIPTS/lib" ] && printf '%s\n' "$YGG_SCRIPTS"
    return
  fi
  d="$here/../products/yggdrasil/scripts"
  if [ -d "$d/lib" ]; then printf '%s\n' "$d"; return; fi
  common="$(git -C "$here" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
  case "$common" in
    */.git) root="${common%/.git}" ;;
    *) return 1 ;;
  esac
  d="$root/products/yggdrasil/scripts"
  if [ -d "$d/lib" ]; then printf '%s\n' "$d"; fi
}
if ! YGG_SCRIPTS="$(_ygg_scripts_find "${YGG_SCRIPTS_FROM:-${HERE:?yggdrasil-scripts.sh needs HERE (the scripts folder)}}")" || [ -z "$YGG_SCRIPTS" ]; then
  echo "$(basename "$0"): its helpers are in products/yggdrasil/scripts and none was found: run git submodule update --init products/yggdrasil in the umbrella's main checkout, or set YGG_SCRIPTS to that folder" >&2
  exit 2
fi
export YGG_SCRIPTS
unset -f _ygg_scripts_find
