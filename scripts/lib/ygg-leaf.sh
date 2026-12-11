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
