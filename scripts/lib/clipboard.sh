#!/usr/bin/env bash
# The clipboard of a Linux desktop, for the `--clip` options of the scripts. Sourced.
#   ygg_clip_name   prints the tool that would copy (wl-copy or xclip) and returns 0, or prints nothing and returns 1
#   ygg_clip        copies its standard input; returns 0 when copied, 1 when there is no tool (the input is still read)
# wl-copy is used in a Wayland session (WAYLAND_DISPLAY set); xclip in an X session (DISPLAY set), also under XWayland
# when wl-copy is not installed. Both stay in the background to serve the selection: their output goes to /dev/null so
# that they never hold the pipe of the caller.
ygg_clip_name() {
  if [ -n "${WAYLAND_DISPLAY:-}" ] && command -v wl-copy >/dev/null 2>&1; then echo wl-copy; return 0; fi
  if [ -n "${DISPLAY:-}" ] && command -v xclip >/dev/null 2>&1; then echo xclip; return 0; fi
  return 1
}
ygg_clip() {
  local tool
  tool="$(ygg_clip_name)" || { cat >/dev/null; return 1; }
  case "$tool" in
    wl-copy) wl-copy >/dev/null 2>&1 ;;
    xclip) xclip -selection clipboard >/dev/null 2>&1 ;;
  esac
}
