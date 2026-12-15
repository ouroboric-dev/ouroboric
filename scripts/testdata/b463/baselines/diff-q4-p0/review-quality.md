# Review: `brand.sh design-md` (0ebbc9c + fcde594 on 398d74d)

**Verdict: FAIL** — one major (a structurally odd tokens.json can crash the writer *after* the DESIGN.md file has been created, stranding an empty file that the exists-rule then refuses to overwrite, or silently write a dishonest document), plus minors. The weight trap, YAML quoting, refusal-before-write ordering, key order, path handling and the tests themselves are sound.

## Findings

### quality-1 — major — `space` has no type check, and the file is opened before the content is built
`scripts/brand/designmd.py:100-103` refuses `space` only when missing or null. Two valid-JSON odd shapes then get through `validate` and hit the writer:

- `"space": 4` (int): `front_matter` crashes at `designmd.py:164` (`for step in tokens["space"]` → `TypeError: 'int' object is not iterable`). But `main` does `with open(..., "w", ...) as fh: fh.write(front_matter(...) + ...)` at `designmd.py:213-214` — the `open` runs **first**, so a 0-byte `docs/7-branding/DESIGN.md` is left behind. Exit code is 1 with a traceback, not the contract's exit-2 named refusal, and every later run is refused with `docs/7-branding/DESIGN.md: exists` — the company is stuck until someone deletes the file by hand. This directly violates the tool's stated premise ("refuse loudly instead of writing a dishonest or half-valid document").
- `"space": "16"` (string) or `"space": {}` (dict): passes validation, then iterates per character / per key and silently writes a dishonest `spacing:` list (one digit per line) or an empty one, exiting 0.

Smallest fix, two lines: in `validate`, add `elif not isinstance(tokens["space"], list): findings.append(f"{TOKENS}: space is not a list")` after the null branch; and in `main`, build the text before opening — `text = front_matter(name, description, tokens) + "\n" + body(tokens)` then `with open(...) as fh: fh.write(text)` — so no exception path can ever create the file. A refusal test with `space` set to `4` (asserting exit 2 and no DESIGN.md) would pin it, matching the style of the existing `dmnull`/`dmsp` blocks.

### quality-2 — minor — the "lands whole or not at all" comment overstates what the code does
`designmd.py:212-214`: the comment claims atomicity, but the write is a direct `open(DESIGN, "w")` + `write` with no temp-file + `os.replace`. A crash or full disk mid-write leaves a partial DESIGN.md, and the exists-rule then permanently refuses to rewrite it. With quality-1's fix (content built before open) the realistic exception path is gone, but a true "whole or not at all" needs write-to-`DESIGN.md.tmp` + `os.replace`; otherwise correct the comment. (The empty-file-on-crash case itself is quality-1.)

### quality-3 — minor — a missing README is reported as "no title"
`designmd.py:128-133`: when `README.md` does not exist, `first` stays `""` and the finding is `README.md: no title` — misleading, and inconsistent with how every other missing input is named (`tokens.json: missing`, `space is missing`, …). A company folder with tokens but no README gets a finding that sends the reader looking for a title in a file that isn't there. Fix: `if not os.path.isfile(readme_path): findings.append(f"{README}: missing")` and return, before the title check.

### quality-4 — minor — "first non-empty prose line" also accepts list items, images and table rows
`designmd.py:136-139` skips only empty lines and lines starting with `#`. The gate decision pins the description as "the first non-empty **prose** line under the README title", but a README whose first post-title line is `- Start with [the map]…` (as the scaffold's own README line 6 is, should line 3 ever go), `![logo](…)`, `> quote` or `| a | b |` becomes the front-matter `description` verbatim. Fix: also skip lines starting with `- `, `* `, `> `, `|`, `` ` ``, `<`, or pin the accepted set explicitly if the looser rule is intended.

### nit (confirmed, not new) — no trailing newline
Confirmed via `git diff 398d74d..HEAD -- scripts/brand/designmd.py`: the diff ends `\ No newline at end of file` after `sys.exit(main(sys.argv[1:]))` (line 219). Known nit; not counted as a new finding.

## Checked and sound (no findings)

- **The weight trap is handled and honestly tested.** `designmd.py:158/182` writes `face['weight']` — the role's chosen singular field, matching `playground.py:219` (`weight: weightsOf(r).weight` beside `weights: shipped(r)`); the shipped list is never read anywhere in designmd.py. The test is a real trap: the fixture sets heading `weight: 700` with `weights: [400, 700]`, asserts `tokens…["weights"][0] == 400` in the test itself, then asserts the document says `weight: 700` — a `weights[0]` implementation fails it. Other roles asserted at 400.
- **YAML quoting.** `quoted()` (`designmd.py:30-31`) escapes `\` then `"`, correct for a double-quoted YAML scalar; `name` (README title, single line, quotes stripped) and `description` are quoted; all eleven colour values quoted. `name`/`description` cannot contain newlines (readline/`splitlines`). Top-level keys `name, description, colors, typography, rounded, spacing` all match a simple `^([A-Za-z][\w-]*):` reader, sub-keys are indented so they can't false-match; `accent-text`/`on-accent` are covered by `[\w-]*`. The test re-implements the reader contract itself (`brand.test.sh` python block), which is the right assertion.
- **Key order and mapping.** COLOURS/ROLES/RADII/SIZES/LINE_HEIGHTS and `SCALE_FOR` (`designmd.py:12-20`) match the plan's contract exactly (wordmark/display→display, heading→h2+heading, body→body+body, ui→small+body).
- **Nothing written on refusal.** All findings are collected (`designmd.py:203-211`) before any `open`; every refusal test uses `design_nothing`, which compares `git status --porcelain` against a pre-captured baseline — that proves nothing written *and* nothing modified. The `dmtokens` python edits happen before the baseline is captured, so the baselines are honest.
- **Per-role scale detection** (`designmd.py:86-87`) fires on the `fx role` fixture, whose values are dicts with `size` (`brand_fixtures.py:628-638`); the flat template scale (`templates/company/core/.../tokens.json:14-20`) passes it.
- **README edge cases.** CRLF is handled (`.strip()` on both title and description lines; `startswith("# ")` survives a trailing `\r`). A title-only README is refused with the gate-pinned wording. `first.splitlines() + fh.readlines()` handles a first line with no trailing newline.
- **brand.sh dispatch** (`scripts/brand.sh:180-185`) mirrors `adopt)` exactly: no `need_env`, `[ -n "$PY" ] || PY=python3`, `command -v` guard, `-I -B`. The usage string gains `design-md DIR` and the guide sentence names the command, so `guide.test.sh`'s coverage check stays true. The no-tools-environment test is honest: the symlinked PATH (bash, dirname, cat, sha256sum, cut, uname, python3) covers everything brand.sh touches at top level (lines 23-36) before the `design-md)` case, and `env -i` with an empty `XDG_CACHE_HOME` proves no environment is built.
- **Security.** No secrets read or printed; tokens.json content is never executed; every path is a constant joined under `os.path.abspath(argv[0])` — no traversal, no URL/key built from input; `-I` isolates the interpreter; reads are `encoding="utf-8"`.
- **Exit codes.** Usage and refusals return 2 via `refuse`; success 0. (The only non-2 exit is quality-1's crash path.)
- **House style.** Module docstring header, small functions, comment voice all match the sibling `scripts/brand/*.py`; the test block uses `use`/`check`/`says`/`dcode`/`design_nothing` per existing convention, with the SC2329 disables the file already uses. The guide sentence matches the surrounding voice.

One process note: the shell became read-restricted mid-review, so nothing beyond `git` could be run — this review rests on code reading plus the committed tests, per the assignment's constraints.
