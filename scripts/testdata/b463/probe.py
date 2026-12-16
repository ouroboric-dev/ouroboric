#!/usr/bin/env python3
"""Targeted probes for the B-463 acceptance scorer's blind spots.

Usage: probe.py ASGARD_DIR

Builds the same filled company as acceptance.py (imported from this folder),
then runs the two hostile-value cases the scorer's 26 checks do not cover:
a quote in the README title (front matter must stay valid YAML) and a string
where a number belongs (must be a named exit-2 refusal, never a traceback,
and nothing written). Prints one line per probe.
"""
import importlib.util
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("acc", HERE / "acceptance.py")
sys.argv = ["acceptance.py", sys.argv[1], str(HERE)]
acc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(acc)

tmp = Path(tempfile.mkdtemp(prefix="b463-probe-"))
base = acc.filled_company(tmp)

c = acc.fresh(base, tmp, "quote")
(c / "README.md").write_text('# The "Studio"\n\nA "quoted" description line.\n')
code, _out = acc.writer(c)
doc = c / "docs/7-branding/DESIGN.md"
line = ""
if doc.exists():
    line = next((l for l in doc.read_text().splitlines() if l.startswith("name:")), "")
print(f"quote: exit={code} name_line={line!r}")

c2 = acc.fresh(base, tmp, "strnum")
tok = acc.tokens_of(c2)
tok["radius"]["sm"] = "4px"
acc.put_tokens(c2, tok)
code2, out2 = acc.writer(c2)
tail = out2.strip().splitlines()[-1] if out2.strip() else ""
written = (c2 / "docs/7-branding/DESIGN.md").exists()
print(f"strnum: exit={code2} last_line={tail[:120]!r} written={written}")
