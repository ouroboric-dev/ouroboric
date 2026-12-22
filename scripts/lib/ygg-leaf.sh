#!/usr/bin/env bash
# Sourced: ygg_leaf UMBRELLA NAME prints the folder of the leaf NAME of the yggdrasil umbrella: UMBRELLA/<path>,
# with the path the umbrella's .gitmodules gives the submodule named NAME (engine/odin once the leaves are
# grouped), else UMBRELLA/NAME (a flat layout, or no .gitmodules). Exit 0 in both cases. It reads the name exactly
# and needs no repository.
#   . "$(dirname "$0")/lib/ygg-leaf.sh"
ygg_leaf() {
  local p
  p="$(git config --file "$1/.gitmodules" --get "submodule.$2.path" 2>/dev/null)" || p=""
  printf '%s\n' "$1/${p:-$2}"
}

# ygg_default_umbrella HERE prints the umbrella a script uses when no --yggdrasil is given; HERE is the scripts
# folder. The sibling clone ($HERE/../../yggdrasil) when it has a .gitmodules; else, in a single clone of ouroboric
# (the tree root), $HERE/../products/yggdrasil when that has one; else the sibling path, which the caller's error
# then names.
ygg_default_umbrella() {
  if [ ! -f "$1/../../yggdrasil/.gitmodules" ] && [ -f "$1/../products/yggdrasil/.gitmodules" ]; then
    printf '%s\n' "$1/../products/yggdrasil"
  else
    printf '%s\n' "$1/../../yggdrasil"
  fi
}
