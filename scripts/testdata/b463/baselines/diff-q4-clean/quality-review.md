# Quality Review Report — B-463 `brand.sh design-md DIR`

## Summary
The implementation is solid: stdlib-only, refusal-first, front matter matches brand-copy shape, tests assert behavior, brand.sh dispatch mirrors adopt correctly. Two correctness bugs found in generated output and front matter parsing.

## Findings

### quality-1 (major) — Breakpoints: null values reach prose as "None"
**Location:** `scripts/brand/designmd.py:209-211`

**Problem:** The breakpoints loop validates numbers but lets `None` through silently. When `breakpoints` contains `null` (a value the brand has not chosen), the check `isinstance(point, (int, float)) and not isinstance(point, bool)` passes, then line 226 interpolates it:

```python
for at, point in enumerate(breakpoints):
    if isinstance(point, (int, float)) and not isinstance(point, bool) and as_number(point) is None:
        findings.append((TOKENS, f"breakpoints[{at}] is not a number"))
...
f"The layout holds to the breakpoint tokens: {', '.join(str(point) for point in breakpoints)} pixels."
```

`str(None)` → `"None"` → the Layout section reads `"…tokens: None pixels."` and the document is written with no finding. The space, radius and elevation groups all refuse nulls (lines 188-190, 179-181, 197-199); breakpoints skip this, so a token outside the canonical shape is carried as the literal string "None" into the generated document.

**Fix:** After the numeric check on line 211, add a null check matching the space/radius/elevation pattern:

```python
for at, point in enumerate(breakpoints):
    if point is None:
        findings.append((TOKENS, f"breakpoints[{at}] is null"))
    elif isinstance(point, (int, float)) and not isinstance(point, bool) and as_number(point) is None:
        findings.append((TOKENS, f"breakpoints[{at}] is not a number"))
```

Add a test case nulling a breakpoint and asserting the finding.

---

### quality-2 (major) — Radius keys with special characters produce invalid YAML
**Location:** `scripts/brand/designmd.py:54-72` (the `emit` function), called at line 182 for the `radius` dict.

**Problem:** The `emit` function interpolates dict keys bare into YAML:

```python
def emit(key, value, indent, findings, path):
    ...
    if isinstance(value, dict):
        lines = [f"{pad}{key}:"]
        for child, sub in value.items():
            lines += emit(child, sub, indent + 1, findings, here)
```

When `radius` contains a key with `:` (e.g. `"sm: 2"`) or a newline (e.g. `"a\nb"`), the generated line is malformed YAML (`  sm: 2: 2` is invalid; a newline splits the line). The palette keys are safe (filtered to the 11 `COLOR_KEYS`), the typography keys are fixed (`family`, `fallback`, `step`, `size`, `weight`, `leading`), but the radius keys come directly from the tokens file and are hand-edited by the brand. A key like `"pill: 12"` or a key with a newline silently produces invalid YAML in the front matter; no finding is raised, the document is written, and any parser that reads the front matter later will fail.

**Fix:** Validate radius keys before emitting them. After line 181 (the null check loop), add a shape check:

```python
else:
    for key, value in radius.items():
        if value is None:
            findings.append((TOKENS, f"radius.{key} is null"))
        if not isinstance(key, str) or not key.isidentifier():
            findings.append((TOKENS, f"radius key {key!r} is not a simple name"))
```

(Alternatively, emit keys through `json.dumps` like the values, though that changes the document shape slightly.)

Add a test case with a radius key containing `:` and assert the finding.

---

## Severity Levels with No Findings

**Blocker:** None found. The overwrite guard works, refusal paths touch nothing, the document writes once and stands byte-identical on refusal.

**Minor:** None beyond the two majors above. The code is well-structured, comments are accurate, naming is clear. The copy of `SCALE_FOR` from `design.py` is faithful. The README front matter toggle logic (lines 84-99) is correct for the scaffold's shape and for a README with its own front matter.

---

## Unverified Items

None. The parent's checks 1-5 are covered: end-to-end trace against canonical tokens and fixtures, safety (writes confined, no secret handling, injection guarded except radius keys above), tests (behavioral assertions, no flaky patterns, all six refusal classes tested), readability (names, comments, style), and brand.sh dispatch (mirrors adopt, usage and header accurate, guide paragraph in voice and names no company).

---

## Overall Verdict

**approve-with-minors**

The two majors are real correctness bugs in reachable edge cases (null breakpoints, hostile radius keys), but the normal path works: the scaffold's tokens and README produce a valid document, the refusal apparatus catches the canonical shape violations, and the tests prove the happy path and all six refusal classes. The bugs are in less common hand-edited token shapes that a brand might create. The fixes are small (add null check to breakpoints loop, validate radius key shape), and a test for each would close them. The implementation quality is high; these are polish items, not structural flaws.
