#!/usr/bin/env bash
# Sourced: helpers for the factory.yaml a script writes or copies for a run.
#   . "$(dirname "$0")/lib/ygg-config.sh"
#   ygg_strip_mounts FILE   removes the `mounts:` key and everything under it, in place, and leaves every other line as
#                           it was. On a native host the engine sees the host's own paths, so a run config has no
#                           mounts (an example config from a kit may still carry some). The block is the key's line,
#                           the lines indented deeper, and the `- ` lines at the key's own indent; blank lines that
#                           end it are kept.
ygg_strip_mounts() {
  local tmp
  tmp="$(mktemp "$1.XXXXXX")" || return 1
  awk '
    function indent(s) { match(s, /^ */); return RLENGTH }
    skipping {
      if ($0 ~ /^[ \t]*$/) { held = held $0 "\n"; next }
      i = indent($0)
      if (i > n || (i == n && $0 ~ /^ *- /)) { held = ""; next }
      skipping = 0
      printf "%s", held; held = ""
    }
    /^ *mounts:/ { n = indent($0); skipping = 1; held = ""; next }
    { print }
    END { if (skipping) printf "%s", held }
  ' "$1" >"$tmp" && cat "$tmp" >"$1"
  local rc=$?
  rm -f -- "$tmp"
  return "$rc"
}
