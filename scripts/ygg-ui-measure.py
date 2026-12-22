"""Draw the prototype pages of a `ygg run review --export` file and print what the rules of ygg-ui-measure.js find.

Run by ygg-ui-measure.sh, which says how to call it and what it needs. The arguments are read and the export is
opened before the browser is asked for, so a wrong argument is said first (exit 2), then a missing browser (exit 3).
"""
import argparse
import base64
import hashlib
import html.parser
import json
import os
import re
import sys
import urllib.parse

ME = "ygg-ui-measure.sh"
WINDOWS = ((390, 844), (1280, 800))  # the phone and the desktop of the review page
DARK = (390, 844)
RULES = ("page-frame", "paragraph-words", "page-words", "filled-buttons", "link-beside-button", "wider-than-window",
         "touches-the-side", "long-line", "pressables-too-near", "low-target", "low-link", "blocks-touch",
         "logo-of-the-mode")
STATIC = set(RULES[:5])
THRESHOLDS = (  # the flag, its name in the result, the delta's guess, what it is
    ("--paragraph-words", "paragraph_words", 30, "the most words of a paragraph"),
    ("--page-words", "page_words", 90, "the most words of a page, headings and labels counted"),
    ("--side", "side", 12, "the least pixels between content and the side of the window"),
    ("--pressables", "pressables", 8, "the least pixels between two elements a person presses"),
    ("--link-height", "link_height", 24, "the least height in pixels of a link that stands alone"),
    ("--blocks", "blocks", 4, "the least pixels between two blocks that follow each other"),
    ("--line-chars", "line_chars", 65, "the most characters of a paragraph line"),
)


def stop(code, text):
    print("%s: %s" % (ME, text), file=sys.stderr)
    sys.exit(code)


class Export(html.parser.HTMLParser):
    """The prototype pages of a review page: each iframe titled "Prototype of ..." that holds its page in srcdoc."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.screen, self.pages, self.seen = "", [], {}

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag == "section" and a.get("data-screen"):
            self.screen = a["data-screen"]
        title = a.get("title") or ""
        if tag != "iframe" or not title.startswith("Prototype of ") or not a.get("srcdoc"):
            return
        # A state's frame is titled with the state alone: its page is named <screen>.<state>, as Odin names its file.
        name = title[len("Prototype of "):]
        if name.endswith(" state") and self.screen:
            name = self.screen + "." + name[:-len(" state")]
        self.seen[name] = self.seen.get(name, 0) + 1
        if self.seen[name] > 1:
            name += "-%d" % self.seen[name]
        self.pages.append({"name": name, "title": title, "source": a["srcdoc"]})


def picture_hash(src):
    """The SHA-256 of the picture a data: address holds, or None for any other address."""
    if not src.startswith("data:") or "," not in src:
        return None
    head, data = src.split(",", 1)
    try:
        raw = base64.b64decode(data) if head.endswith(";base64") else urllib.parse.unquote_to_bytes(data)
    except ValueError:
        return None
    return hashlib.sha256(raw).hexdigest()


def arguments():
    p = argparse.ArgumentParser(prog=ME, add_help=False, usage="%(prog)s EXPORT.html [--json] [--shots DIR] "
                                "[--light-logo FILE]... [--dark-logo FILE]... [--env DIR] [a threshold N]...")
    p.add_argument("export")
    p.add_argument("--json", action="store_true")
    p.add_argument("--shots")
    p.add_argument("--light-logo", action="append", default=[])
    p.add_argument("--dark-logo", action="append", default=[])
    p.add_argument("--target", type=float)
    for flag, _, guess, _ in THRESHOLDS:
        p.add_argument(flag, type=float, default=guess)
    return p.parse_args()


def number(n):
    return int(n) if n is not None and float(n).is_integer() else n


def draw(browser, rules, cfg, page, found, window, mode, logos, shots):
    """Draw one page in one window and one mode, and add what the rules find to found, by the key of each fault."""
    # The page's own scripts never run, as in the export's sandboxed frame, and nothing is fetched: an export holds
    # its styles, fonts and pictures inline. Dark mode is the mode a person set: the system stays light.
    context = browser.new_context(viewport={"width": window[0], "height": window[1]}, java_script_enabled=False,
                                  color_scheme="light")
    context.route("**/*", lambda route: route.abort())
    tab = context.new_page()
    tab.set_content(page["source"], wait_until="load")
    if mode == "dark":
        tab.evaluate("() => { document.documentElement.dataset.theme = 'dark'; }")
    tab.evaluate("() => document.fonts.ready.then(() => true)")
    drawn = tab.evaluate(rules, dict(cfg, static=(mode == "light" and window == WINDOWS[0])))
    page["target"] = number(drawn["target"])
    # In dark mode only the logo is read: the layout is that of light mode.
    for f in drawn["findings"] if mode == "light" else []:
        one = found.setdefault(f["key"], dict(f, widths=[], mode="", value={}))
        if f["rule"] in STATIC:
            one["value"] = f["value"]
        else:
            one["mode"] = mode
            one["widths"].append(window[0])
            one["value"][str(window[0])] = f["value"]
    if window == DARK:
        other = "dark" if mode == "light" else "light"
        for pic in drawn["pictures"]:
            if picture_hash(pic["src"]) in logos[other]:
                found["logo-of-the-mode %s %s" % (mode, pic["key"])] = {
                    "rule": "logo-of-the-mode", "widths": [window[0]], "mode": mode, "element": pic["element"],
                    "what": "%s is the logo of %s mode, shown in %s mode" % (pic["element"], other, mode), "value": {}}
    if shots:
        slug = re.sub(r"[^A-Za-z0-9._-]+", "-", page["name"])
        tab.screenshot(path=os.path.join(shots, "%s.%s.%d.png" % (slug, mode, window[0])), full_page=True)
    context.close()


def measure(pages, cfg, logos, shots):
    """Give each page its findings, each fault once, in the order of RULES. It returns the browser's name."""
    from playwright.sync_api import Error, sync_playwright

    rules = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "ygg-ui-measure.js"), encoding="utf-8").read()
    if shots:
        os.makedirs(shots, exist_ok=True)
    with sync_playwright() as p:
        try:
            browser = p.chromium.launch()
        except Error as e:
            stop(3, "cannot measure: the headless browser did not start: %s" % str(e).splitlines()[0])
        try:
            for page in pages:
                found = {}
                for window in WINDOWS:
                    draw(browser, rules, cfg, page, found, window, "light", logos, shots)
                draw(browser, rules, cfg, page, found, DARK, "dark", logos, shots)
                page["findings"] = sorted(found.values(), key=lambda f: RULES.index(f["rule"]))
                for f in page["findings"]:
                    f.pop("key", None)
        except Error as e:
            stop(4, "cannot measure: the browser failed on the page %s: %s" % (page["name"], str(e).splitlines()[0]))
        version = "chromium " + browser.version
        browser.close()
    return version


def main():
    args = arguments()
    cfg = {name: number(getattr(args, name)) for _, name, _, _ in THRESHOLDS}
    cfg["target"] = number(args.target)
    logos = {"light": set(), "dark": set()}
    for mode, files in (("light", args.light_logo), ("dark", args.dark_logo)):
        for f in files:
            try:
                logos[mode].add(hashlib.sha256(open(f, "rb").read()).hexdigest())
            except OSError as e:
                stop(2, "the logo file %s cannot be read: %s" % (f, e.strerror))
    try:
        text = open(args.export, encoding="utf-8").read()
    except (OSError, UnicodeDecodeError) as e:
        stop(2, "the export %s cannot be read: %s" % (args.export, getattr(e, "strerror", None) or e))
    export = Export()
    export.feed(text)
    pages = export.pages
    if not pages:
        stop(2, "%s holds no prototype page (an iframe titled \"Prototype of ...\" with its page in srcdoc): "
                "give the file that `ygg run review --export` wrote" % args.export)
    if os.environ.get("YGG_UI_MEASURE_MISSING"):
        stop(3, "cannot measure: " + os.environ["YGG_UI_MEASURE_MISSING"])
    try:
        import playwright  # noqa: F401
    except ImportError:
        stop(3, "cannot measure: the Python of the browser's folder (%s) has no Playwright; "
                "asgard/scripts/brand.sh setup makes a folder that has it" % sys.executable)
    version = measure(pages, cfg, logos, args.shots)

    count = {r: 0 for r in RULES}
    for page in pages:
        del page["source"]
        for f in page["findings"]:
            count[f["rule"]] += 1
    total = sum(count.values())
    if args.json:
        json.dump({"export": args.export, "browser": version,
                   "config": dict(cfg, widths=[w for w, _ in WINDOWS], dark_width=DARK[0]), "pages": pages,
                   "totals": {"pages": len(pages), "findings": total, "rules": count}}, sys.stdout, indent=1)
        print()
        return
    for page in pages:
        n = len(page["findings"])
        print("%s: %s" % (page["name"], "no finding" if n == 0 else "1 finding" if n == 1 else "%d findings" % n))
        for f in page["findings"]:
            at = ", ".join(str(w) for w in f["widths"])
            where = "static" if f["rule"] in STATIC else "dark " + at if f["mode"] == "dark" else at
            print("  %-20s %-10s %s" % (f["rule"], where, f["what"]))
    print("%d page%s, %d finding%s" % (len(pages), "" if len(pages) == 1 else "s", total, "" if total == 1 else "s"))


if __name__ == "__main__":
    main()
