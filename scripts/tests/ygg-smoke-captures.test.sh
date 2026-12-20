#!/usr/bin/env bash
# Tests for ygg-smoke-captures.sh (change reviewer-screenshots, RS-T13).   scripts/tests/ygg-smoke-captures.test.sh
# A stub `ygg` stands in for the factory and its engine: it writes the run folder, the ledger, the kept pictures with
# their manifest and the transcripts a real run leaves, with the faults a case asks for. A stub `podman` stands in for
# the engine in the case that runs the engine check. No model, no engine, no network, no money. The test's folder is
# left in TMPDIR.
# shellcheck disable=SC2329,SC2016 # check calls has and hasnt by name; the $ in the patterns is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The whole test runs under env -i, with PATH, HOME and GOPATH in its own folder (hermetic.sh).
# shellcheck source-path=SCRIPTDIR source=hermetic.sh
. "$HERE/hermetic.sh"
HERMETIC_TOOLS="git jq python3 sha256sum" hermetic_enter "$@"
S="$HERE/.."
F="$(cd "$S/testdata/smoke-captures" && pwd)"
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
# Each case has a folder of its own: nothing of an earlier case is reset or reused.
new_case() { C="$(mktemp -d "$T/case.XXXXXX")"; mkdir -p "$C/it"; printf 'sandbox:\n  engine: unix://%s/engine.sock\n' "$C" >"$C/it/factory.yaml"; export FAKE_ARGS_LOG="$C/args"; : >"$C/args"; }
run() {
  hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }
  "$@" >"$T/out" 2>&1; rc=$?
}
smoke() { run "$S/ygg-smoke-captures.sh" --folder "$C/it" --yggdrasil "$T/umbrella" --any-ygg "$@"; }
has() { grep -q -F -- "$1" "$T/out"; }
hasnt() { ! grep -q -F -- "$1" "$T/out"; }
passes() { grep -q -E -- "^PASS  .*$1" "$T/out"; }
fails() { grep -q -E -- "^FAIL  .*$1" "$T/out"; }
runs() { [ "$(grep -c '^run ' "$C/args")" -eq "$1" ]; }
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export YGG_ENGINE_CHECK=0 # the engine environment has its own test (ygg-engine.test.sh), and one case here

# A made-up umbrella: the files the script looks for. Its scripted adapter says that it reads images.
U="$T/umbrella"
mkdir -p "$U/voluspa/software" "$U/midgard-react/testdata/design-input" "$U/midgard-react/templates/web" "$U/odin" "$U/gleipnir/scripted"
printf 'name: software\n' >"$U/voluspa/software/pack.yaml"
printf 'name: midgard-react\nleaf:\n  captures: screens\nchecks:\n  screens: [/opt/ygg/checks/web-screens.sh]\n' >"$U/midgard-react/pack.yaml"
printf '{"$comment": "Example Studio design tokens."}\n' >"$U/midgard-react/testdata/design-input/tokens.json"
printf 'package scripted\n\nfunc (a *Agent) ReadsImages() bool { return a.script.Images }\n' >"$U/gleipnir/scripted/scripted.go"

# The stub ygg. `run` is given the project, the config and the brief. It writes what a real run of the task leaves:
# the ledger line of the capture, the kept folder with its manifest and 24 pictures, and a transcript for each of the
# three reviewers. FAKE_FEW: 23 pictures are kept. FAKE_NO_MANIFEST, FAKE_BAD_SHA, FAKE_NOT_PNG, FAKE_BIG: a fault of the
# kept folder. FAKE_ORDER: two pictures are in another order in the manifest. FAKE_NO_IMAGES: the quality reviewer's
# session gets no image. FAKE_SIMPLICITY: the simplicity reviewer gets them too. FAKE_SHORT_LIST: the spec-compliance
# reviewer gets 23. FAKE_PLAIN_PROMPT: the quality reviewer's prompt does not list them. FAKE_COMMITTED: a picture is in
# the leaf's history. FAKE_ONE_VIEW: the task has one view. FAKE_RUN_RC: the run's exit.
cat >"$T/bin/fake-ygg" <<'EOF'
#!/usr/bin/env bash
set -eu
echo "$*" >>"$FAKE_ARGS_LOG"
[ "$1" = run ] || { echo "built"; exit 0; }
proj=''
while [ $# -gt 0 ]; do case "$1" in --project) proj="$2" ;; esac; shift; done
id=20261206-000001-aaaaaa
R="$proj/.factory/runs/$id"
node=status-t001-implement
K="$R/captures/$node/1"
mkdir -p "$R/logs" "$R/transcripts" "$K" "$proj/repos/web"
W="$proj/repos/web"
git -C "$W" init -q -b main
echo "# web" >"$W/README.md"
[ -z "${FAKE_COMMITTED:-}" ] || cp /dev/null "$W/status._.light.390.built.png"
git -C "$W" add .
git -C "$W" -c user.name=t -c user.email=t@example.invalid commit -q -m first
python3 -I - "$K" "$R" "$node" <<'PY'
import hashlib, json, os, struct, sys, zlib
k, r, node = sys.argv[1:4]
env = os.environ.get
views = [{"id": "status", "address": "/status", "prototype": "status.html"}]
if not env("FAKE_ONE_VIEW"):
    views.append({"id": "status", "state": "unavailable", "address": "/status", "prototype": "status.unavailable.html",
                  "answer": {"method": "GET", "path": "/api/healthz", "status": 503}})
names = []
for v in views:
    for m in ("light", "dark"):
        for w in (390, 820, 1280):
            for side in ("built", "prototype"):
                names.append("%s.%s.%s.%d.%s.png" % (v["id"], v.get("state") or "_", m, w, side))
def png(w, h, tag):
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"tEXt", b"x" + tag.encode()) + chunk(b"IEND", b"")
files = []
for n in names:
    w = int(n.split(".")[3])
    data = png(w, 900, n)
    if env("FAKE_NOT_PNG") and n == names[3]: data = b"GIF89a" + b"x" * 40
    if env("FAKE_BIG") and n == names[4]: data = png(w, 900, n) + b"0" * (2 * 1024 * 1024 + 1)
    open(os.path.join(k, n), "wb").write(data)
    sha = hashlib.sha256(data).hexdigest()
    if env("FAKE_BAD_SHA") and n == names[5]: sha = "0" * 64
    files.append({"name": n, "sha256": sha, "bytes": len(data), "width": w, "height": 932})
if env("FAKE_FEW"):
    files = files[:-1]
    os.remove(os.path.join(k, names[-1]))
if env("FAKE_ORDER"):
    files[0], files[1] = files[1], files[0]
if not env("FAKE_NO_MANIFEST"):
    json.dump({"node": node, "attempt": 1, "commit": "a" * 40, "views": views, "files": files}, open(os.path.join(k, "manifest.json"), "w"))
count = len(files)
with open(os.path.join(r, "ledger.jsonl"), "w") as f:
    f.write(json.dumps({"event": "check_result", "ygg.node.id": node, "ygg.attempt": 1, "ygg.result": "screens: exit 0"}) + "\n")
    f.write(json.dumps({"event": "check_result", "ygg.node.id": node, "ygg.attempt": 1, "ygg.result": "screens: kept %d pictures" % count,
                        "ygg.note": "in captures/%s/1/manifest.json" % node}) + "\n")
def transcript(who, listed, delivered):
    prompt = "# Review\n\n## Input: task\n\nThe status page.\n"
    if listed:
        entries = [{"screen": n.split(".")[0], "state": "" if n.split(".")[1] == "_" else n.split(".")[1], "address": "/status",
                    "mode": n.split(".")[2], "width": int(n.split(".")[3]), "side": n.split(".")[4],
                    "picture": ".ygg-inputs/screens/" + n} for n in listed]
        prompt += "\n## Input: screens\n\nThese %d pictures are the built screens.\n\n```json\n%s\n```\n" % (len(entries), json.dumps(entries, indent=2))
    doc = {"role": "reviewer", "node": node + "-" + who, "attempt": 1, "prompt": prompt}
    if delivered:
        doc["images"] = [".ygg-inputs/screens/" + n for n in delivered]
        doc["image_bytes"] = [f["bytes"] for f in files][:len(delivered)]
    json.dump(doc, open(os.path.join(r, "transcripts", "%s-%s-1.json" % (node, who)), "w"))
transcript("spec-compliance", names, names[:-1] if env("FAKE_SHORT_LIST") else names)
transcript("quality", [] if env("FAKE_PLAIN_PROMPT") else names, [] if env("FAKE_NO_IMAGES") else names)
transcript("simplicity", names if env("FAKE_SIMPLICITY") else [], names if env("FAKE_SIMPLICITY") else [])
PY
echo "Run $id is done."
exit "${FAKE_RUN_RC:-0}"
EOF
chmod +x "$T/bin/fake-ygg"
export YGG_CMD="$T/bin/fake-ygg"
printf '#!/bin/sh\necho 0.89.0\n' >"$T/bin/devcontainer"; chmod +x "$T/bin/devcontainer"

# --- a good run ---
new_case; smoke
check "a good run: exit 0" [ "$rc" -eq 0 ]
check "a good run: every check passed, none failed" has "smoke-captures: every check passed"
check "a good run: no FAIL line" hasnt "FAIL  "
check "ygg ran once" runs 1
check "the run ended done" passes "ygg run ended done"
check "the ledger says 24 pictures were kept" passes "the ledger says the capture kept 24 pictures"
check "the manifest lists 24 pictures of 2 views, in the order of the reviewers' list" passes "the manifest lists 24 pictures"
check "each picture is a PNG of the manifest's hash and bounds" passes "each of the 24 pictures is a PNG"
check "the spec-compliance reviewer's session got the 24 pictures" passes "spec-compliance reviewer.* 24 pictures"
check "the quality reviewer's session got the 24 pictures" passes "quality reviewer.* 24 pictures"
check "the simplicity reviewer got none" passes "simplicity reviewer got no picture"
check "no picture is in the leaf's history" passes "no picture is in the web leaf's history"
check "the pictures were copied" passes "the 24 pictures are copied to"
W="$(find "$C/it" -mindepth 1 -maxdepth 1 -type d -name 'smoke-captures-*')"
check "the folder of the pictures is printed" has "smoke-captures: the pictures are in $W/pictures"
check "24 files are in the folder of the pictures" [ "$(find "$W/pictures" -name '*.png' | wc -l)" -eq 24 ]
check "the report is kept" grep -q '^PASS  ' "$W/report.txt"
P="$W/project"
check "the run used the project of Example Studio" grep -q '^owner: example-studio$' "$P/umbrella.yaml"
check "the run is of the software graph" [ "$(grep -c -F -- "--graph software " "$C/args")" -eq 1 ]
check "the run was given the design input" [ "$(grep -c -F -- "--design $U/midgard-react/testdata/design-input" "$C/args")" -eq 1 ]
check "the brief is the smoke's" grep -q -F -- "--brief $F/brief.md" "$C/args"
check "every role is scripted" [ "$(grep -c 'agent: scripted, model: none, options: { script: ' "$W/factory.yaml")" -eq 5 ]
check "no other agent" bash -c '! grep -E "agent: (claude-code|opencode)" "$1"' _ "$W/factory.yaml"
check "the designer role is there" grep -q "^  designer: " "$W/factory.yaml"
check "the operator's engine" grep -q -F "engine: unix://$C/engine.sock" "$W/factory.yaml"
check "realms and graphs of the umbrella" grep -q -F "dir: $U/voluspa" "$W/factory.yaml"
check "the operator's factory.yaml is as it was" [ "$(wc -l <"$C/it/factory.yaml")" -eq 2 ]
check "no image is built unless asked" bash -c '! grep -q "^sandbox build" "$1"' _ "$C/args"

new_case; smoke --build
check "--build builds the web realm's images first" bash -c 'head -n 1 "$1" | grep -q "^sandbox build .*--realm midgard-react"' _ "$C/args"

# --- each fault is a failed check ---
new_case; FAKE_FEW=1 smoke
check "23 pictures kept: exit 1" [ "$rc" -eq 1 ]
check "23 pictures kept: the ledger line fails" fails "the ledger says the capture kept 24 pictures"
check "23 pictures kept: the manifest fails" fails "the manifest lists 24 pictures"
new_case; FAKE_NO_MANIFEST=1 smoke
check "no manifest: exit 1" [ "$rc" -eq 1 ]
check "no manifest fails" fails "the manifest lists 24 pictures"
new_case; FAKE_ORDER=1 smoke
check "pictures in another order fail" fails "the manifest lists 24 pictures"
new_case; FAKE_BAD_SHA=1 smoke
check "a picture that is not its hash fails" fails "each of the 24 pictures is a PNG"
new_case; FAKE_NOT_PNG=1 smoke
check "a picture that is no PNG fails" fails "each of the 24 pictures is a PNG"
new_case; FAKE_BIG=1 smoke
check "a picture over 2 MiB fails" fails "each of the 24 pictures is a PNG"
new_case; FAKE_NO_IMAGES=1 smoke
check "a reviewer that got no image: exit 1" [ "$rc" -eq 1 ]
check "a reviewer that got no image fails" fails "quality reviewer.* 24 pictures"
check "the other reviewer still passes" passes "spec-compliance reviewer.* 24 pictures"
new_case; FAKE_SHORT_LIST=1 smoke
check "a reviewer that got 23 pictures fails" fails "spec-compliance reviewer.* 24 pictures"
new_case; FAKE_PLAIN_PROMPT=1 smoke
check "a reviewer whose prompt does not list the pictures fails" fails "quality reviewer.* 24 pictures"
new_case; FAKE_SIMPLICITY=1 smoke
check "a simplicity reviewer that got pictures fails" fails "simplicity reviewer got no picture"
new_case; FAKE_COMMITTED=1 smoke
check "a picture in the leaf's history fails" fails "no picture is in the web leaf's history"
new_case; FAKE_ONE_VIEW=1 smoke
check "one view of the task is 12 pictures, not 24: exit 1" [ "$rc" -eq 1 ]
new_case; FAKE_RUN_RC=3 smoke
check "a run that stops: exit 1" [ "$rc" -eq 1 ]
check "a run that stops is named with its exit code" fails "ygg run ended done \(exit 3"

# --- refusals, before anything is made ---
made() { [ -n "$(find "$C/it" -maxdepth 1 -name 'smoke-captures-*')" ]; }
nothing_made() { ! made && [ ! -s "$C/args" ]; }
# --- a grouped umbrella (realms/, libraries/, engine/): the config's realms folder is <umbrella>/realms
# shellcheck source-path=SCRIPTDIR source=grouped-umbrella.sh
. "$HERE/grouped-umbrella.sh"
mv "$T/umbrella" "$T/flat"; group_umbrella "$T/flat" "$T/umbrella"
new_case; smoke
check "grouped umbrella: exit 0" [ "$rc" -eq 0 ]
check "grouped umbrella: realms.dir is the realms folder" bash -c 'grep -rh -A1 "^realms:" "$1" --include="*factory.yaml" | grep -q -x -F "  dir: $2/realms"' _ "$C/it" "$T/umbrella"
check "grouped umbrella: graphs.dir is in libraries/" bash -c 'grep -rh -A1 "^graphs:" "$1" --include="*factory.yaml" | grep -q -F "dir: $2/libraries/voluspa"' _ "$C/it" "$T/umbrella"
mv "$T/umbrella" "$T/grouped"; mv "$T/flat" "$T/umbrella"

new_case; run "$S/ygg-smoke-captures.sh" --folder "$C/it" --yggdrasil "$T/umbrella"
check "a YGG_CMD of one file without build facts is refused: exit 2" [ "$rc" -eq 2 ]
check "and says why" has "no build facts"
check "and makes nothing" nothing_made
new_case; mkdir -p "$C/u/voluspa/software" "$C/u/midgard-react" "$C/u/odin" "$C/u/gleipnir/scripted"
cp "$U/voluspa/software/pack.yaml" "$C/u/voluspa/software/"
printf 'name: midgard-react\nchecks:\n  tokens: [x]\n' >"$C/u/midgard-react/pack.yaml"
cp "$U/gleipnir/scripted/scripted.go" "$C/u/gleipnir/scripted/"
run "$S/ygg-smoke-captures.sh" --folder "$C/it" --yggdrasil "$C/u" --any-ygg
check "a realm without the capture rung is refused: exit 2" [ "$rc" -eq 2 ]
check "and says which" has "captures"
check "and makes nothing" nothing_made
new_case; mkdir -p "$C/u/voluspa/software" "$C/u/midgard-react" "$C/u/odin" "$C/u/gleipnir/scripted"
cp "$U/voluspa/software/pack.yaml" "$C/u/voluspa/software/"; cp "$U/midgard-react/pack.yaml" "$C/u/midgard-react/"
printf 'package scripted\n' >"$C/u/gleipnir/scripted/scripted.go"
run "$S/ygg-smoke-captures.sh" --folder "$C/it" --yggdrasil "$C/u" --any-ygg
check "a scripted adapter that cannot say it reads images is refused: exit 2" [ "$rc" -eq 2 ]
check "and says so" has "ReadsImages"
check "and makes nothing" nothing_made
new_case; smoke --design "$C/absent"
check "a missing design input is refused" [ "$rc" -eq 2 ]
check "and makes nothing" nothing_made
new_case; smoke --nonsense
check "an unknown option is refused" [ "$rc" -eq 2 ]

# --- the engine check, against a stub engine that is not rootless ---
new_case
printf '#!/bin/sh\necho false\n' >"$C/podman"; chmod +x "$C/podman"
python3 -I -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$C/engine.sock"
OLDPATH="$PATH"; export PATH="$C:$PATH"
YGG_ENGINE_CHECK=1 smoke
export PATH="$OLDPATH"
check "an engine that is not rootless stops the smoke: exit 2" [ "$rc" -eq 2 ]
check "and says so" has "not rootless"
check "and makes nothing" nothing_made

# --- the fixtures ---
check "the scripted answers say Example Studio and read images" bash -c 'grep -q "Example Studio" "$1/script.yaml" && grep -q "^images: true$" "$1/script.yaml"' _ "$F"
check "every scripted session of the run is there" bash -c 'for k in design spec conformance ui-design plan reuse-review status-t001-implement status-t001-implement-spec-compliance status-t001-implement-simplicity status-t001-implement-quality retro; do grep -q "^  $k:$" "$1/script.yaml" || exit 1; done' _ "$F"
check "the plan's one task lists the screen and its state with the answer" bash -c 'grep -q "\"state\": \"unavailable\", \"answer\": {\"method\": \"GET\", \"path\": \"/api/healthz\", \"status\": 503}" "$1/script.yaml"' _ "$F"
check "the fixtures hold no real company's name" bash -c '! grep -q -i -E "talita|tali\.photo|ouroboric" "$1/script.yaml" "$1/brief.md"' _ "$F"

hermetic_done
if [ "$fail" -ne 0 ]; then echo "ygg-smoke-captures.test: FAILED (the folder $T is left)"; exit 1; fi
echo "ygg-smoke-captures.test: ok"
