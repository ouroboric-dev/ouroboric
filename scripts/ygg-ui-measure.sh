#!/usr/bin/env bash
# Measure the prototype pages of a UI design against the rules of "the measured check" (change ui-design-quality,
# UI-Q01). It reads the file that `ygg run review --export` wrote, draws each prototype page in a headless browser and
# prints, for each page, what the rules find. Its numbers are the measurements that settle the delta's guesses.
#   ygg-ui-measure.sh EXPORT.html [--json] [--shots DIR] [--light-logo FILE]... [--dark-logo FILE]... [--env DIR]
#                     [--paragraph-words N] [--page-words N] [--side PX] [--pressables PX] [--link-height PX]
#                     [--blocks PX] [--line-chars N] [--target PX]
# A prototype page is an iframe of the export titled "Prototype of <name>" that holds the page in srcdoc. A state's
# page is named <screen>.<state>. Each page is drawn at 390 and 1280 pixels wide in light mode, and at 390 in dark
# mode (its <html> takes data-theme="dark"). The page's own scripts never run and nothing is fetched.
# The static rules, read once for a page:
#   page-frame          the page is not one main with its content in one ds-page
#   paragraph-words     a paragraph of main over --paragraph-words (30)
#   page-words          the words of main, headings and labels counted, over --page-words (90)
#   filled-buttons      more than one filled button in one section (those in no section count together)
#   link-beside-button  a link and a button that follow each other outside a ds-row or a ds-stack
# The rendered rules, read at each width in light mode:
#   wider-than-window    content wider than the window; it names what is widest
#   touches-the-side     text, a picture or a control nearer the window's side than --side (12)
#   long-line            a paragraph line wider than --line-chars (65) characters, each the width of a zero
#   pressables-too-near  two of a, button, input, select and textarea nearer than --pressables (8)
#   low-target           a button or a field lower than --target (default: the page's token --target, else 44)
#   low-link             a link that stands alone, not in a line of text, lower than --link-height (24)
#   blocks-touch         two blocks of main that follow each other nearer than --blocks (4)
# The rule of the logo, read at 390 in each mode, only when the logo files are given (the export does not say which
# picture is a logo, so a picture is compared with the files by its content):
#   logo-of-the-mode    a picture that is a --light-logo file is shown in dark mode, or a --dark-logo file in light
# Each fault is one finding: a fault seen at both widths names both. A finding names its rule, its widths and its
# element (the tag, the classes and the first words). --json prints the findings, the thresholds used, the browser
# and the totals as JSON; without it they are lines of text. --shots DIR writes the pictures of every draw:
# DIR/<page>.light.390.png, <page>.light.1280.png and <page>.dark.390.png.
# Needs: a headless browser. It installs none and downloads nothing. It uses the pinned Playwright and Chromium that
# asgard's brand tools set up (asgard/scripts/brand.sh setup, which downloads them once): the newest complete folder
# of ${XDG_CACHE_HOME:-$HOME/.cache}/asgard/brand that holds venv/bin/python and browsers/. --env DIR, or
# YGG_UI_MEASURE_ENV, names another folder of that shape. Also python3, to say what is wrong when no browser is found.
# Exit 0: it measured, with findings or with none. 2: refused (a wrong argument, a file that cannot be read, a file
# that holds no prototype page). 3: it could not measure, for no browser is set up; the message says how to set it up.
# 4: it could not measure, for the browser failed on a page. Nothing is printed on standard output unless it measured.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
env_dir="${YGG_UI_MEASURE_ENV:-}"
args=()
while [ $# -gt 0 ]; do
  case "$1" in
    --env) [ $# -ge 2 ] || { echo "ygg-ui-measure.sh: --env needs a folder" >&2; exit 2; }; env_dir="$2"; shift 2 ;;
    *) args+=("$1"); shift ;;
  esac
done
usable() { [ -x "$1/venv/bin/python" ] && [ -d "$1/browsers" ]; }
if [ -z "$env_dir" ]; then
  for d in "${XDG_CACHE_HOME:-$HOME/.cache}"/asgard/brand/*/; do
    d="${d%/}"
    if [ ! -f "$d/.complete" ] || ! usable "$d"; then continue; fi
    if [ -z "$env_dir" ] || [ "$d/.complete" -nt "$env_dir/.complete" ]; then env_dir="$d"; fi
  done
  missing="no headless browser is set up. Run asgard/scripts/brand.sh setup (it downloads the pinned Playwright and its Chromium once), or name a folder that holds venv/bin/python and browsers/ with --env DIR or YGG_UI_MEASURE_ENV"
else
  missing="$env_dir does not hold venv/bin/python and browsers/. asgard/scripts/brand.sh setup makes a folder that does"
fi
if [ -n "$env_dir" ] && usable "$env_dir"; then
  exec env PLAYWRIGHT_BROWSERS_PATH="$env_dir/browsers" "$env_dir/venv/bin/python" -I -B "$HERE/ygg-ui-measure.py" ${args[@]+"${args[@]}"}
fi
# No browser: the arguments and the export are still read, so what is wrong with them is said first.
command -v python3 >/dev/null 2>&1 || { echo "ygg-ui-measure.sh: cannot measure: $missing" >&2; exit 3; }
exec env YGG_UI_MEASURE_MISSING="$missing" python3 -I -B "$HERE/ygg-ui-measure.py" ${args[@]+"${args[@]}"}
