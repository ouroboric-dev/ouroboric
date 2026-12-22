#!/usr/bin/env bash
# Tests for ygg-ui-measure.sh (change ui-design-quality, UI-Q01).   scripts/tests/ygg-ui-measure.test.sh
# The pages are hand-written, in scripts/testdata/ui-measure: two screens of a made-up Example Studio. `home` is clean.
# `booking` and its state `full` hold one fault for each rule, named in a comment beside it. The test wraps them in
# an export as `ygg run review --export` writes one (each page whole, escaped, in the srcdoc of an iframe, its stylesheet
# and its pictures inline) and runs the script on it. No model, no engine, no network, no money.
# The measured cases draw the pages, so they need the headless browser the script uses (its header says which). On a
# machine without it they are SKIPPED, with a message, and the test still passes: only the refusals ran. The test's
# folder is left in TMPDIR.
# shellcheck disable=SC2329,SC2016 # check calls the helpers by name; the $ in the bash -c texts and jq filters is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../ygg-ui-measure.sh"
F="$(cd "$HERE/../testdata/ui-measure" && pwd)"
T="$(mktemp -d)"
fail=0 skipped=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/err"; fi
}
run() { "$@" >"$T/out" 2>"$T/err"; rc=$?; }
says() { grep -q -F -- "$1" "$T/err"; }
silent() { [ ! -s "$T/out" ]; }

# The export, as Odin's review page holds its prototypes.
python3 -I - "$F" "$T/export.html" <<'PY'
import base64, html, sys
src, out = sys.argv[1:3]
css = open(src + "/site.css", encoding="utf-8").read()
def page(name):
    s = open("%s/%s.html" % (src, name), encoding="utf-8").read()
    s = s.replace('<link rel="stylesheet" href="site.css">', "<style>\n" + css + "</style>")
    for picture in ("logo/logo.svg", "logo/logo-dark.svg"):
        data = base64.b64encode(open(src + "/" + picture, "rb").read()).decode()
        s = s.replace(' src="%s"' % picture, ' src="data:image/svg+xml;base64,%s"' % data)
    return html.escape(s)
frame = '<div class="stage"><iframe sandbox="" title="Prototype of %s" srcdoc="%s"></iframe></div>\n'
doc = '<!DOCTYPE html>\n<html lang="en">\n<head><meta charset="utf-8"><title>UI review: Example Studio</title></head>\n'
doc += '<body data-offline="true">\n<main>\n'
doc += '<section class="card" data-screen="home">\n<h2>Screen 1: Home</h2>\n' + frame % ("home", page("home")) + "</section>\n"
doc += '<section class="card" data-screen="booking">\n<h2>Screen 2: Book a session</h2>\n' + frame % ("booking", page("booking"))
doc += "<h3>Failure state: full</h3>\n" + frame % ("full state", page("booking.full")) + "</section>\n"
doc += "</main>\n</body>\n</html>\n"
open(out, "w", encoding="utf-8").write(doc)
PY
E="$T/export.html"
LOGOS=(--light-logo "$F/logo/logo.svg" --dark-logo "$F/logo/logo-dark.svg")

# --- refusals: they need no browser ---
run "$S"
check "no export: exit 2" [ "$rc" -eq 2 ]
run "$S" "$E" --nonsense
check "an unknown option: exit 2" [ "$rc" -eq 2 ]
run "$S" "$T/absent.html"
check "a missing file: exit 2" [ "$rc" -eq 2 ]
check "and says so" says "absent.html"
printf '<!DOCTYPE html>\n<html lang="en"><body><p>Example Studio</p></body></html>\n' >"$T/plain.html"
run "$S" "$T/plain.html"
check "a file that holds no prototype page: exit 2" [ "$rc" -eq 2 ]
check "and says what an export holds" says "no prototype page"
run "$S" "$E" --side wide
check "a threshold that is no number: exit 2" [ "$rc" -eq 2 ]
run "$S" "$E" --light-logo "$T/absent.svg"
check "a logo file that is missing: exit 2" [ "$rc" -eq 2 ]
mkdir "$T/empty"
run "$S" "$E" --json --env "$T/empty"
check "no browser in the folder of --env: exit 3, it could not measure" [ "$rc" -eq 3 ]
check "and says how to set the browser up" says "brand.sh setup"
check "and prints no result" silent
YGG_UI_MEASURE_ENV="$T/empty" run "$S" "$E" --json
check "no browser in the folder of YGG_UI_MEASURE_ENV: exit 3" [ "$rc" -eq 3 ]
mkdir -p "$T/bare/venv/bin" "$T/bare/browsers"
ln -s "$(command -v python3)" "$T/bare/venv/bin/python"
run "$S" "$E" --json --env "$T/bare"
check "a Python without Playwright in the folder of --env: exit 3" [ "$rc" -eq 3 ]
check "and says so" says "Playwright"
check "and prints no result" silent

# --- the measured cases ---
J="$T/measure.json"
count() { jq -r --arg p "$1" --arg r "$2" '[.pages[] | select(.name == $p) | .findings[] | select(.rule == $r)] | length' "$J"; }
once() { [ "$(count "$1" "$2")" = 1 ]; }
never() { [ "$(count "$1" "$2")" = 0 ]; }
total() { [ "$(jq -r --arg p "$1" '.pages[] | select(.name == $p) | .findings | length' "$J")" = "$2" ]; }
# is PAGE RULE FILTER WANT: the finding of the rule on the page, read with the jq filter, is WANT
is() { [ "$(jq -r -c --arg p "$1" --arg r "$2" ".pages[] | select(.name == \$p) | .findings[] | select(.rule == \$r) | $3" "$J")" = "$4" ]; }
top() { [ "$(jq -r -c "$1" "$J")" = "$2" ]; }
measure() { run "$S" "$E" "$@"; cp "$T/out" "$J"; }

measure --json "${LOGOS[@]}" --shots "$T/shots"
if [ "$rc" -eq 3 ]; then
  skipped=1
  echo "SKIP the measured cases: the script could not measure (exit 3):"
  sed 's/^/     | /' "$T/err"
else
  check "the export is measured: exit 0, with findings" [ "$rc" -eq 0 ]
  check "the pages are the two screens and the state, in the export's order" top '[.pages[].name]' '["home","booking","booking.full"]'
  check "a state keeps its title" top '.pages[2].title' 'Prototype of full state'
  check "the clean page has no finding" total home 0
  check "a main that is itself the ds-page is the page frame: its content is not outside it" never home page-frame

  for r in paragraph-words filled-buttons link-beside-button touches-the-side low-target logo-of-the-mode; do
    check "booking: $r is reported once" once booking "$r"
  done
  check "booking: six findings, none of another rule" total booking 6
  for r in page-frame page-words wider-than-window long-line pressables-too-near low-link blocks-touch logo-of-the-mode; do
    check "booking.full: $r is reported once" once booking.full "$r"
  done
  check "booking.full: eight findings, none of another rule" total booking.full 8
  check "the totals count them" top '[.totals.pages, .totals.findings, .totals.rules["logo-of-the-mode"], .totals.rules["blocks-touch"]]' '[3,14,2,1]'

  check "a static rule names no width" is booking paragraph-words '[.widths, .mode]' '[[],""]'
  check "a fault at one width names that width" is booking touches-the-side '[.widths, .mode]' '[[390],"light"]'
  check "a fault at both widths is one finding that names both" is booking low-target .widths '[390,1280]'
  check "a fault of the wide window only" is booking.full long-line .widths '[1280]'
  check "a fault of the narrow window only" is booking.full wider-than-window .widths '[390]'
  check "the light logo in dark mode" is booking logo-of-the-mode '[.widths, .mode]' '[[390],"dark"]'
  check "the dark logo in light mode" is booking.full logo-of-the-mode '[.widths, .mode]' '[[390],"light"]'
  check "a finding names the element: its tag, its class and its first words" is booking touches-the-side .element '<h2.bleed> "Pick a day"'
  check "a finding of two elements names both" is booking link-beside-button .element '<a.ds-link> "Ask for another time" and <button.ds-btn> "Book two o'"'"'clock"'
  check "the paragraph's words are counted" is booking paragraph-words .value 37
  check "the page's words are counted" is booking.full page-words .value 111
  check "the button's height is measured against the page's target" is booking low-target '[.value["390"], .value["1280"]]' '[30,30]'
  check "and the target is the page's token" top '.pages[1].target' 44
  check "the page that is too wide says what is widest" is booking.full wider-than-window .element '<div.fixed> "Monday to Friday, nine to five"'
  check "the two links are 5 pixels apart" is booking.full pressables-too-near '.value["390"]' 5
  check "the lone link is 18 pixels high" is booking.full low-link '.value["1280"]' 18
  check "the blocks that touch are named" is booking.full blocks-touch .element '<h2> "Waiting list" and <p> "We write to you when a"'
  check "the thresholds are the delta's guesses" top '.config | [.paragraph_words, .page_words, .side, .pressables, .link_height, .blocks, .line_chars]' '[30,90,12,8,24,4,65]'
  check "the result names the browser" top '.browser | test("^chromium [0-9.]+$")' true

  pictures() { [ "$(find "$T/shots" -name '*.png' | wc -l)" -eq 9 ]; }
  pngs() { local f; for f in "$T/shots"/*.png; do [ "$(head -c 4 "$f" | tail -c 3)" = PNG ] || return 1; done; }
  check "--shots writes three pictures of each page" pictures
  check "one of each page at 390 and at 1280 in light mode, and at 390 in dark mode" bash -c 'for p in home booking booking.full; do for v in light.390 light.1280 dark.390; do [ -s "$1/$p.$v.png" ] || exit 1; done; done' _ "$T/shots"
  check "each is a PNG" pngs

  run "$S" "$E" "${LOGOS[@]}"
  cp "$T/out" "$T/text"
  check "the readable result: exit 0" [ "$rc" -eq 0 ]
  check "the clean page says so" grep -q -x 'home: no finding' "$T/text"
  check "a page says how many findings it has" grep -q -x 'booking: 6 findings' "$T/text"
  check "the state too" grep -q -x 'booking.full: 8 findings' "$T/text"
  check "one line for each finding" [ "$(grep -c '^  ' "$T/text")" -eq 14 ]
  check "a line names the rule, the width and the element" grep -q -E '^  touches-the-side +390 +<h2\.bleed> "Pick a day" ' "$T/text"
  check "a line names both widths" grep -q -E '^  low-target +390, 1280 +<button\.ds-btn\.small> "Hold" is 30px high' "$T/text"
  check "a static rule's line says static" grep -q -E '^  paragraph-words +static +<p> ' "$T/text"
  check "a line of dark mode says dark" grep -q -E '^  logo-of-the-mode +dark 390 +<img\.logo> "Example Studio" ' "$T/text"
  check "the last line counts the pages and the findings" [ "$(tail -n 1 "$T/text")" = "3 pages, 14 findings" ]

  measure --json
  for p in booking booking.full; do check "without the logo files the logo rule finds nothing in $p" never "$p" logo-of-the-mode; done
  check "and the other findings stay" top '[.pages[].findings | length]' '[0,5,7]'

  measure --json "${LOGOS[@]}" --paragraph-words 40 --page-words 200 --side 0 --pressables 4 --link-height 18 --blocks 0 --line-chars 200 --target 30
  check "looser thresholds: exit 0" [ "$rc" -eq 0 ]
  for r in paragraph-words touches-the-side low-target; do check "looser thresholds: booking has no $r" never booking "$r"; done
  for r in page-words long-line pressables-too-near low-link blocks-touch; do check "looser thresholds: booking.full has no $r" never booking.full "$r"; done
  check "the rules with no threshold stay" top '[.pages[].findings | length]' '[0,3,3]'
  check "the result holds the thresholds it used" top '.config | [.paragraph_words, .page_words, .side, .pressables, .link_height, .blocks, .line_chars, .target]' '[40,200,0,4,18,0,200,30]'

  measure --json --paragraph-words 10
  check "the clean page is measured too: a lower budget finds its paragraph" once home paragraph-words
fi

# --- the fixtures ---
check "the pages are of Example Studio" bash -c 'for p in home booking booking.full; do grep -q "Example Studio" "$1/$p.html" || exit 1; done' _ "$F"
check "the fixtures name no company of ours" bash -c '! grep -r -q -i "ouroboric" "$1"' _ "$F"

if [ "$fail" -ne 0 ]; then echo "ygg-ui-measure.test: FAILED (the folder $T is left)"; exit 1; fi
if [ "$skipped" -ne 0 ]; then echo "ygg-ui-measure.test: ok, but the measured cases were SKIPPED: no headless browser"; exit 0; fi
echo "ygg-ui-measure.test: ok"
