"""Read, write and check the context sidecar of an Impeccable record.   scripts/impeccable_context.py

A record `<name>.md` has a sidecar `<name>.md.context.yaml` (schema impeccable.record-context/v1). The file is a small
subset of YAML, read and written here with the standard library only:

  - block mappings indented by two spaces;
  - flow lists of plain scalars: [a, b];
  - flow mappings of plain scalars: {how: generated, since: 1d15h};
  - plain scalars made of [A-Za-z0-9._/:+-] (and underscore), and double-quoted scalars with JSON escapes.

Every value is a string. Anything else (tabs, anchors, tags, block scalars, multi-line scalars) raises ValueError.
"""
import json
import os
import re
import sys

SCHEMA = "impeccable.record-context/v1"
HOWS = ("generated", "faked-in-browser", "live")
SAW = ("none", "memory", "earlier-report", "unknown")

TOP_ORDER = ("schema", "build", "subject", "scope", "impeccable", "judge_saw", "compares_with", "note")
BUILD_ORDER = ("tree", "commit")
SUBJECT_ORDER = ("fixture", "fixture_source", "runs", "states")
STATE_ORDER = ("how", "since", "last_visit")
ALWAYS_QUOTED = ("note", "scope")

STATE_NAME = re.compile(r"[A-Za-z0-9_-]+")
PLAIN = re.compile(r"[A-Za-z0-9._/:+_-]+")
KEY = re.compile(r"([A-Za-z0-9_-]+):(?: (.*))?$")
HEX40 = re.compile(r"[0-9a-f]{40}")
UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", re.I)


# ---------------------------------------------------------------- reading

def _fail(n, msg):
    raise ValueError("line %d: %s" % (n, msg))


def _strip_comment(s, n):
    """Cut a trailing ' # comment' that is outside double quotes."""
    quoted = False
    i = 0
    while i < len(s):
        c = s[i]
        if quoted:
            if c == "\\":
                i += 1
            elif c == '"':
                quoted = False
        elif c == '"':
            quoted = True
        elif c == "#" and (i == 0 or s[i - 1] in " \t"):
            return s[:i].rstrip()
        i += 1
    if quoted:
        _fail(n, "unterminated double-quoted scalar")
    return s.rstrip()


def _scalar(s, n):
    s = s.strip()
    if s.startswith('"'):
        try:
            v = json.loads(s)
        except ValueError:
            _fail(n, "bad double-quoted scalar")
        if not isinstance(v, str):
            _fail(n, "bad double-quoted scalar")
        return v
    if PLAIN.fullmatch(s):
        return s
    _fail(n, "not a plain or double-quoted scalar: " + s)


def _split_flow(inner, n):
    """Split a flow body on commas that are outside double quotes."""
    parts, cur, quoted, i = [], "", False, 0
    while i < len(inner):
        c = inner[i]
        if quoted:
            cur += c
            if c == "\\" and i + 1 < len(inner):
                i += 1
                cur += inner[i]
            elif c == '"':
                quoted = False
        elif c == '"':
            quoted = True
            cur += c
        elif c == ",":
            parts.append(cur)
            cur = ""
        elif c in "[]{}":
            _fail(n, "nested flow collections are not supported")
        else:
            cur += c
        i += 1
    if quoted:
        _fail(n, "unterminated double-quoted scalar")
    if cur.strip() or parts:
        parts.append(cur)
    return parts


def _value(s, n):
    if s.startswith("["):
        if not s.endswith("]"):
            _fail(n, "flow list is not closed on its line")
        return [_scalar(p, n) for p in _split_flow(s[1:-1], n)]
    if s.startswith("{"):
        if not s.endswith("}"):
            _fail(n, "flow mapping is not closed on its line")
        out = {}
        for p in _split_flow(s[1:-1], n):
            k, sep, v = p.strip().partition(": ")
            if not sep or not re.fullmatch(r"[A-Za-z0-9_-]+", k):
                _fail(n, "flow mapping entry is not 'key: value'")
            if k in out:
                _fail(n, "duplicate key " + k)
            out[k] = _scalar(v, n)
        return out
    return _scalar(s, n)


def loads(text):
    lines = []
    for n, raw in enumerate(text.split("\n"), 1):
        if "\t" in raw[: len(raw) - len(raw.lstrip(" \t"))]:
            _fail(n, "tab in indentation")
        if raw.strip() == "" or raw.lstrip().startswith("#"):
            continue
        body = raw.lstrip(" ")
        indent = len(raw) - len(body)
        lines.append((n, indent, _strip_comment(body, n)))
    if not lines:
        return {}
    pos = [0]

    def block(indent):
        out = {}
        while pos[0] < len(lines):
            n, ind, body = lines[pos[0]]
            if ind < indent:
                break
            if ind > indent:
                _fail(n, "unexpected indentation")
            m = KEY.match(body)
            if not m:
                _fail(n, "not a 'key: value' line (multi-line scalars are not supported): " + body)
            key, rest = m.group(1), m.group(2)
            if rest is not None:
                rest = rest.strip()
            if key in out:
                _fail(n, "duplicate key " + key)
            pos[0] += 1
            if rest is None or rest == "":
                if pos[0] < len(lines) and lines[pos[0]][1] > indent:
                    out[key] = block(lines[pos[0]][1])
                else:
                    _fail(n, "key '%s' has no value" % key)
            else:
                out[key] = _value(rest, n)
        return out

    first_indent = lines[0][1]
    if first_indent != 0:
        _fail(lines[0][0], "unexpected indentation")
    return block(0)


# ---------------------------------------------------------------- writing

def _quote(v):
    return json.dumps(v, ensure_ascii=False)


def _dump_scalar(v, always_quote=False):
    if not isinstance(v, str):
        return _quote(v)
    if not always_quote and PLAIN.fullmatch(v):
        return v
    return _quote(v)


def _dump_inline(v, always_quote=False):
    if isinstance(v, list):
        return "[" + ", ".join(_dump_scalar(x) for x in v) + "]"
    if isinstance(v, dict):
        order = [k for k in STATE_ORDER if k in v] + [k for k in v if k not in STATE_ORDER]
        return "{" + ", ".join("%s: %s" % (k, _dump_scalar(v[k])) for k in order) + "}"
    return _dump_scalar(v, always_quote)


def _dump_block(d, order, indent, nested):
    """nested: {key: (order, nested)} for keys whose dict value is written as a block."""
    pad = " " * indent
    keys = [k for k in order if k in d] + [k for k in d if k not in order]
    out = []
    for k in keys:
        v = d[k]
        if k in nested and isinstance(v, dict):
            sub_order, sub_nested = nested[k]
            out.append("%s%s:\n" % (pad, k))
            out.append(_dump_block(v, sub_order, indent + 2, sub_nested))
        else:
            out.append("%s%s: %s\n" % (pad, k, _dump_inline(v, k in ALWAYS_QUOTED)))
    return "".join(out)


def dumps(ctx):
    keys = [k for k in TOP_ORDER if k in ctx] + [k for k in ctx if k not in TOP_ORDER]
    text = []
    for k in keys:
        v = ctx[k]
        if k == "build" and isinstance(v, dict):
            text.append("build:\n" + _dump_block(v, BUILD_ORDER, 2, {}))
        elif k == "subject" and isinstance(v, dict):
            # states is a block mapping whose values are flow mappings
            text.append("subject:\n" + _dump_block(v, SUBJECT_ORDER, 2, {"states": ((), {})}))
        else:
            text.append("%s: %s\n" % (k, _dump_inline(v, k in ALWAYS_QUOTED)))
    return "".join(text)


# ---------------------------------------------------------------- checking

def _hash_problem(path, v, problems):
    if not isinstance(v, str) or not HEX40.fullmatch(v):
        problems.append(path + ": not a full 40-hex hash")


def _names_operator(text, names):
    # git grep -w: a word is made of letters, digits and underscores (as impeccable-record.py does).
    return any(re.search(r"(?<![A-Za-z0-9_])" + re.escape(n) + r"(?![A-Za-z0-9_])", text, re.I) for n in names)


def _unknown_ok(v):
    return v == "unknown"


def _check_list(path, v, problems):
    if _unknown_ok(v):
        return
    if not isinstance(v, list) or not all(isinstance(x, str) for x in v):
        problems.append(path + ": not a list of plain values")


def _check_str(path, v, problems):
    if not isinstance(v, str):
        problems.append(path + ": not a single value")


def problems(ctx, operator_names):
    out = []
    if not isinstance(ctx, dict):
        return ["not a mapping"]
    if "schema" not in ctx:
        out.append("schema: missing")
    elif ctx["schema"] != SCHEMA:
        out.append("schema: not " + SCHEMA)
    for k in ctx:
        if k not in TOP_ORDER:
            out.append("%s: not a field of %s" % (k, SCHEMA))

    build = ctx.get("build")
    if not isinstance(build, dict) or "tree" not in build:
        out.append("build.tree: required")
        build = build if isinstance(build, dict) else {}
    else:
        _hash_problem("build.tree", build["tree"], out)
    if "commit" in build and not _unknown_ok(build["commit"]):
        _hash_problem("build.commit", build["commit"], out)
    for k in build:
        if k not in BUILD_ORDER:
            out.append("build.%s: not a field of %s" % (k, SCHEMA))

    subject = ctx.get("subject", {})
    if not isinstance(subject, dict):
        out.append("subject: not a mapping")
        subject = {}
    for k in subject:
        if k not in SUBJECT_ORDER:
            out.append("subject.%s: not a field of %s" % (k, SCHEMA))
    if "fixture" in subject:
        _check_str("subject.fixture", subject["fixture"], out)
    if "fixture_source" in subject and not _unknown_ok(subject["fixture_source"]):
        _hash_problem("subject.fixture_source", subject["fixture_source"], out)
    if "runs" in subject:
        _check_list("subject.runs", subject["runs"], out)
    states = subject.get("states", {})
    if _unknown_ok(states):
        states = {}
    if not isinstance(states, dict):
        out.append("subject.states: not a mapping")
        states = {}
    for name, st in states.items():
        base = "subject.states." + name
        if not STATE_NAME.fullmatch(name):
            out.append(base + ": not a valid state name")
            continue
        if _unknown_ok(st):
            continue
        if not isinstance(st, dict):
            out.append(base + ": not a mapping")
            continue
        for k in st:
            if k not in STATE_ORDER:
                out.append("%s.%s: not a field of %s" % (base, k, SCHEMA))
        if "how" not in st:
            out.append(base + ".how: missing")
        elif st["how"] != "unknown" and st["how"] not in HOWS:
            out.append(base + ".how: not one of " + ", ".join(HOWS))
        for k in ("since", "last_visit"):
            if k in st:
                _check_str(base + "." + k, st[k], out)

    for k in ("scope", "impeccable", "note"):
        if k in ctx:
            _check_str(k, ctx[k], out)
    if "judge_saw" in ctx:
        saw = ctx["judge_saw"]
        if not _unknown_ok(saw):
            if not isinstance(saw, list) or not saw:
                out.append("judge_saw: not a list")
            else:
                for x in saw:
                    if x not in SAW:
                        out.append("judge_saw: %s is not one of %s" % (x, ", ".join(SAW)))
                if "none" in saw and len(saw) > 1:
                    out.append("judge_saw: none stands alone")
    if "compares_with" in ctx:
        _check_list("compares_with", ctx["compares_with"], out)

    text = dumps(ctx)
    if UUID.search(text):
        out.append("holds a session id")
    if re.search(r"claude\.ai", text, re.I):
        out.append("holds claude.ai")
    if "/tmp/claude-" in text:
        out.append("holds a scratchpad path")
    if re.search(r"Claude-Session", text, re.I):
        out.append("holds a Claude-Session trailer")
    if operator_names and _names_operator(text, operator_names):
        out.append("names the operator")
    return out


FORBIDDEN = ("holds a session id", "holds claude.ai", "holds a scratchpad path", "holds a Claude-Session trailer",
             "names the operator")


def forbidden(problem):
    """True when a problem from problems() is forbidden content rather than a field that is wrong."""
    return problem in FORBIDDEN


def context_path(record_path):
    return record_path + ".context.yaml"


def _same(x, y):
    """Equal for the comparison: absent on both sides, or the same value and neither is unknown."""
    if x is None and y is None:
        return True
    return x == y and x != "unknown" and x != ["unknown"]


def not_comparable(kind_a, a, kind_b, b):
    """The dotted names of the fields that differ or are unknown on either side, in the order of design section 7.

    build and judge_saw are never compared. Empty means the two records can be compared.
    """
    out = []
    if kind_a != kind_b or kind_a == "unknown":
        out.append("kind")
    sa, sb = a.get("subject") or {}, b.get("subject") or {}
    for f in ("fixture", "runs"):
        if not _same(sa.get(f), sb.get(f)):
            out.append("subject." + f)
    ta, tb = sa.get("states"), sb.get("states")
    if ta == "unknown" or tb == "unknown":
        out.append("subject.states")
    else:
        ta, tb = ta or {}, tb or {}
        if set(ta) != set(tb):
            out.append("subject.states")
        else:
            for f in STATE_ORDER:
                for name in sorted(ta):
                    x, y = ta[name], tb[name]
                    if x == "unknown" or y == "unknown":
                        out.append("subject.states.%s.%s" % (name, f))
                    elif not _same(x.get(f), y.get(f)):
                        out.append("subject.states.%s.%s" % (name, f))
    if not _same(sa.get("fixture_source"), sb.get("fixture_source")):
        out.append("subject.fixture_source")
    for f in ("scope", "impeccable"):
        if not _same(a.get(f), b.get(f)):
            out.append(f)
    return out


# ---------------------------------------------------------------- comparing two records

def compare_args(argv):
    """(old, new, anyway) from the arguments after the script name; --anyway may stand anywhere. None on a wrong count."""
    args = [a for a in argv if a != "--anyway"]
    if len(args) != 2:
        return None
    return args[0], args[1], len(args) != len(argv)


def check_comparable(kind, old, new, anyway):
    """Run the comparison check of the design (section 7) on two record paths of the given kind.

    Prints NOT COMPARABLE lines and exits 1; with anyway it prints WARNING lines and returns.
    """
    lines, ctxs = [], []  # lines: (text after NOT COMPARABLE: , text after WARNING: )
    for path in (old, new):
        ctx = None
        try:
            with open(context_path(path), encoding="utf-8") as f:
                text = f.read()
        except OSError:
            msg = "no context for " + path
            lines.append((msg, msg))
        else:
            try:
                ctx = loads(text)
                found = problems(ctx, [])
                if found:
                    ctx = None
                    msg = "bad context for %s: %s" % (path, found[0])
                    lines.append((msg, msg))
            except ValueError as e:
                ctx = None
                msg = "bad context for %s: %s" % (path, e)
                lines.append((msg, msg))
        ctxs.append(ctx)
    if all(ctxs):
        fields = not_comparable(kind, ctxs[0], kind, ctxs[1])
        for path in (old, new):
            folder = os.path.basename(os.path.dirname(os.path.abspath(path)))
            if folder in KINDS and folder != kind and "kind" not in fields:
                fields.insert(0, "kind")
        if fields:
            joined = ", ".join(fields)
            lines.append((joined, "not comparable: " + joined))
    if not lines:
        return
    if anyway:
        for _, warn in lines:
            print("WARNING: " + warn)
        return
    for strict, _ in lines:
        print("NOT COMPARABLE: " + strict)
    sys.exit(1)


# ---------------------------------------------------------------- the index

KINDS = ("critique", "audit")
INDEX_PATH = os.path.join(".impeccable", "records", "README.md")
INDEX_HEAD = ("<!-- Generated by scripts/impeccable-record.py from the records and their sidecars. Do not edit. -->\n"
              "# Impeccable records\n\n"
              "| Date | Kind | Score | Build (tree, commit) | Subject | States | Judge saw | Compares with |\n"
              "| --- | --- | --- | --- | --- | --- | --- | --- |\n")
TIMESTAMP = re.compile(r"(\d{4}-\d\d-\d\d)T(\d\d)-(\d\d)-\d\dZ")


def list_records(records_dir):
    """[(kind, file name)] of the records under records_dir, in folder and name order."""
    out = []
    for kind in KINDS:
        folder = os.path.join(records_dir, kind)
        if os.path.isdir(folder):
            out += [(kind, n) for n in sorted(os.listdir(folder))
                    if n.endswith(".md") and os.path.isfile(os.path.join(folder, n))]
    return out


def front_matter(text):
    """The `key: value` lines of a record's front matter, values unquoted; {} when it has none."""
    m = re.match(r"---\n(.*?)\n---\n", text, re.S)
    out = {}
    for line in (m.group(1).split("\n") if m else []):
        k, sep, v = line.partition(":")
        v = v.strip()
        if sep and re.fullmatch(r"[A-Za-z0-9_]+", k):
            if len(v) >= 2 and v[0] == v[-1] == '"':
                v = v[1:-1]
            out[k] = v
    return out


def _timestamp(front):
    m = TIMESTAMP.fullmatch(front.get("timestamp", ""))
    return (m.group(1), "%s:%sZ" % (m.group(2), m.group(3))) if m else None


def valid_context(record_path):
    """The parsed sidecar of a record when it exists, parses and breaks no rule (the operator's name aside), else None."""
    try:
        with open(context_path(record_path), encoding="utf-8") as f:
            ctx = loads(f.read())
    except (OSError, ValueError):
        return None
    return ctx if not problems(ctx, []) else None


def _list(v):
    return v if isinstance(v, list) else []


def _subject_cell(ctx):
    subject = ctx.get("subject") or {}
    fixture, runs = subject.get("fixture"), subject.get("runs")
    parts = [fixture] if fixture else []
    if runs == "unknown":
        if not fixture:
            parts.append("unknown")
    elif _list(runs):
        parts.append(("run %s" if len(runs) == 1 else "runs %s") % ", ".join(runs))
    return ", ".join(parts)


def _states_cell(ctx):
    states = (ctx.get("subject") or {}).get("states")
    if states == "unknown":
        return "unknown"
    if not states:
        return ""
    groups, uncontrolled = {}, False
    for name, st in states.items():
        st = {} if st == "unknown" else st
        how = st.get("how", "unknown")
        label = name + (" " + st["since"] if "since" in st else "")
        groups.setdefault(how, []).append(label)
        uncontrolled = uncontrolled or "last_visit" not in st
    words = {"live": "live", "faked-in-browser": "faked", "generated": "generated"}
    cell = "; ".join("%s (%s)" % (", ".join(names), words.get(how, "unknown")) for how, names in groups.items())
    return cell + (" (last visit not controlled)" if uncontrolled else "")


def _saw_cell(ctx):
    saw = ctx.get("judge_saw")
    if saw is None:
        return ""
    saw = ["unknown"] if saw == "unknown" else saw
    return ", ".join(saw) + ("" if saw == ["none"] else " ⚠")


def _build_cell(ctx):
    build = ctx.get("build") or {}
    cell = build.get("tree", "unknown")[:7]
    commit = build.get("commit")
    return cell + (" (%s)" % commit[:7] if commit and commit != "unknown" else "")


def render_index(records_dir):
    """The text of .impeccable/records/README.md: one row per record. Empty when there are no records."""
    rows = []
    for kind, name in list_records(records_dir):
        with open(os.path.join(records_dir, kind, name), encoding="utf-8") as f:
            front = front_matter(f.read())
        rows.append((kind, name, front))
    if not rows:
        return ""

    def stamp(kind, name):
        return next((_timestamp(f) for k, n, f in rows if (k, n) == (kind, name)), None)

    def order(row):
        ts = _timestamp(row[2])
        return (ts is not None, ts or ("", ""), row[1], row[0])

    out = [INDEX_HEAD]
    for kind, name, front in sorted(rows, key=order):
        ts = _timestamp(front)
        ctx = valid_context(os.path.join(records_dir, kind, name))
        date = "%s %s" % ts if ts else name
        score = "%s/%s" % (front["total_score"], front["max_score"]) if "total_score" in front and "max_score" in front else "?"
        if ctx is None:
            cells = [score, "?", "?", "?", "?", "?"]
        else:
            with_ = []
            for other in _list(ctx.get("compares_with")):
                ots = stamp(kind, other)
                with_.append(other if not ots else (ots[1] if ts and ots[0] == ts[0] else "%s %s" % ots))
            cells = [score, _build_cell(ctx), _subject_cell(ctx), _states_cell(ctx), _saw_cell(ctx), ", ".join(with_)]
        cells = ["[%s](%s/%s)" % (date, kind, name), kind] + cells
        out.append("|" + "".join((" " + c.replace("|", "\\|") + " |") if c else " |" for c in cells) + "\n")
    return "".join(out)
