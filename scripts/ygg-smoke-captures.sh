#!/usr/bin/env bash
# The capture smoke (change reviewer-screenshots, RS-T13): one run of the `software` graph with SCRIPTED agents on a real
# container engine, on one project of a made-up Example Studio with one web leaf. No model, no credentials, no money.
#   ygg-smoke-captures.sh [--build] [--folder DIR] [--yggdrasil DIR] [--design DIR] [--any-ygg]
# The run's one task builds one screen, status, that has one failure state, unavailable (the health check answers 503).
# The capture rung photographs 2 views, each built and as its prototype, in light and dark at 3 widths: 24 pictures.
# It prints PASS or FAIL for:
#   - the run ended done;
#   - the ledger says the capture kept 24 pictures;
#   - the manifest of the kept folder lists 24 pictures of the 2 views, in the order the reviewers read them;
#   - each picture is a PNG of the manifest's hash, within Odin's bounds (2 MiB, 1280 x 1632 pixels, 18 MiB in all);
#   - the transcript of the spec-compliance reviewer's session and of the quality reviewer's lists the 24 attached
#     pictures (Task.Images, in order, each a file of the session's folder of the size the manifest says) and the
#     prompt's section screens lists the same 24;
#   - the simplicity reviewer's session got none;
#   - no picture is in the web leaf's history (Odin never commits one).
# It then copies the 24 pictures to DIR/smoke-captures-<time>.*/pictures/ and prints that folder, for a person to look
# at. The script never opens a picture.
# The scripted adapter must say that it reads images, or Odin refuses the review (gungnir.ImageReader). The script
# refuses to start when gleipnir's scripted adapter (UMBRELLA/gleipnir/scripted/scripted.go) has no ReadsImages, and the
# scripted answers say `images: true`. The transcript's list of images is the adapter's too.
# Needs: DIR/factory.yaml (it names the engine in sandbox.engine; this script never writes it), what ygg-engine.sh
# checks (the engine up and rootless, the devcontainer CLI 0.89.0, the bind mount), jq, python3 and git. --yggdrasil
# is the folder that holds odin, voluspa, gleipnir and the realms (default: the yggdrasil folder beside this repo): it
# is the realm store, and its voluspa the graph store. --design is the design input of the run (default: the test
# design input of that midgard-react). --build first builds the web realm's sandbox images, which a first run needs
# and which takes many minutes. The ygg is the one from PATH, or YGG_CMD, built from that odin (ygg-build.sh;
# --any-ygg skips the check). Everything goes to a new folder DIR/smoke-captures-<time>.*, which is kept: the project,
# the config, the output of the run (run.txt), pictures/ and report.txt. The run's day budget is kept there too, apart
# from the operator's. Exit 0 every check passed, 1 a check failed, 2 refused before the run.
# Defaults: DIR=$HOME/ygg-it. For tests and other machines: YGG_CMD (how ygg runs), YGG_BIND (the bind mount,
# default /mnt/wsl/ygg-bind), YGG_CLI_VERSION (default 0.89.0) and YGG_ENGINE_CHECK=0 (skips ygg-engine.sh).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=ygg-build-facts.sh
. "$HERE/ygg-build-facts.sh"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-leaf.sh
. "$HERE/lib/ygg-leaf.sh"
dir="$HOME/ygg-it" umbrella="$(ygg_default_umbrella "$HERE")" design="" build=0 any_ygg=0
usage() { echo "usage: ygg-smoke-captures.sh [--build] [--folder DIR] [--yggdrasil DIR] [--design DIR] [--any-ygg]" >&2; exit 2; }
fail() { echo "smoke-captures: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    --yggdrasil) [ $# -ge 2 ] || usage; umbrella="$2"; shift 2 ;;
    --design) [ $# -ge 2 ] || usage; design="$2"; shift 2 ;;
    --build) build=1; shift ;;
    --any-ygg) any_ygg=1; shift ;;
    *) usage ;;
  esac
done
bind="${YGG_BIND:-/mnt/wsl/ygg-bind}"
export PATH="$dir/dc/node_modules/.bin:$PATH"
if [ "${YGG_ENGINE_CHECK:-1}" = 1 ]; then
  engine_env="$("$HERE/ygg-engine.sh" env --folder "$dir")" || exit 2
  eval "$engine_env"
fi
dir="$(cd "$dir" 2>/dev/null && pwd)" || fail "no folder $dir (--folder)"
[ -f "$dir/factory.yaml" ] || fail "$dir/factory.yaml is missing; it names the engine (sandbox.engine)"
engine="$(sed -n 's/^[[:space:]]*engine:[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$dir/factory.yaml" | head -n 1)"
case "$engine" in unix://*) ;; *) fail "sandbox.engine in $dir/factory.yaml is '${engine:-missing}'; it must be a unix:// URL" ;; esac
for tool in jq python3 git sha256sum; do command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed"; done
umbrella="$(cd "$umbrella" 2>/dev/null && pwd)" || fail "no folder $umbrella (--yggdrasil)"
odin="$(ygg_leaf "$umbrella" odin)" voluspa="$(ygg_leaf "$umbrella" voluspa)" midgard="$(ygg_leaf "$umbrella" midgard-react)"
realms_dir="$(dirname "$midgard")" # the folder of the realms: the umbrella, or its realms/
gleipnir="$(ygg_leaf "$umbrella" gleipnir)"
for f in "$odin" "$voluspa/software/pack.yaml" "$midgard/pack.yaml" "$gleipnir/scripted/scripted.go"; do
  [ -e "$f" ] || fail "$f is missing (--yggdrasil)"
done
grep -q '^  captures:' "$midgard/pack.yaml" || fail "$midgard/pack.yaml has no leaf.captures: this midgard-react has no capture rung"
grep -q 'ReadsImages' "$gleipnir/scripted/scripted.go" || fail "the scripted adapter in $gleipnir/scripted/scripted.go has no ReadsImages (gungnir.ImageReader): Odin refuses a review that is given pictures to an adapter that cannot say it reads them"
[ -n "$design" ] || design="$midgard/testdata/design-input"
design="$(cd "$design" 2>/dev/null && pwd)" || fail "no design input at $design (--design)"
ygg_guard smoke-captures "$odin" "$any_ygg" 0 "${YGG_CMD:-}" || exit 2
ygg="${YGG_CMD:-ygg}"
data="$HERE/testdata/smoke-captures"

work="$(mktemp -d "$dir/smoke-captures-$(date +%Y%m%d-%H%M%S).XXXX")"
chmod 755 "$work"
echo "smoke-captures: made $work"
project="$work/project"
mkdir -p "$project" "$work/state"
export XDG_STATE_HOME="$work/state"
git -C "$project" init -q -b main
printf 'root: true\nowner: example-studio\nvisibility: private\n' >"$project/umbrella.yaml"
git -C "$project" add umbrella.yaml
git -C "$project" -c user.name=ygg -c user.email=ygg@example.invalid commit -q -m "the project of Example Studio"

role="{ agent: scripted, model: none, options: { script: $data/script.yaml } }"
cat >"$work/factory.yaml" <<EOF
mode: unattended
privacy: strict
gates:
  design: auto
  ui: auto
roles:
  planner: $role
  designer: $role
  implementer: $role
  reviewer: $role
  retrospective: $role
budget:
  per_run: { tokens: 1000000, turns: 1000 }
  per_day: { tokens: 2000000, turns: 2000 }
sandbox:
  engine: $engine
  mounts:
    - { host: $dir, engine: $bind }
realms:
  dir: $realms_dir
graphs:
  dir: $voluspa
EOF

results=() bad=0
verdict() { # verdict RC DESCRIPTION: PASS when RC is 0
  local line="PASS  $2"
  [ "$1" -eq 0 ] || { line="FAIL  $2"; bad=1; }
  echo "$line"
  results+=("$line")
}
check() { # check DESCRIPTION COMMAND...: PASS when the command succeeds
  local d="$1" rc=0
  shift
  "$@" >/dev/null 2>&1 || rc=$?
  verdict "$rc" "$d"
}
note() { echo "NOTE  $*"; results+=("NOTE  $*"); }

if [ "$build" -eq 1 ]; then
  eval "$ygg sandbox build --config '$work/factory.yaml' --realm midgard-react"
fi

before="$(find "$project/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort || true)"
set +e
eval "$ygg run --project '$project' --config '$work/factory.yaml' --graph software --brief '$data/brief.md' --design '$design'" 2>&1 | tee "$work/run.txt"
run_rc="${PIPESTATUS[0]}"
set -e
after="$(find "$project/.factory/runs" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort || true)"
R="$(comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after") | grep . | tail -n 1 || true)"
rc=0
{ [ "$run_rc" -eq 0 ] && [ -n "$R" ]; } || rc=1
verdict "$rc" "ygg run ended done (exit $run_rc, run ${R##*/}; its output is $work/run.txt)"

node=status-t001-implement
pictures="$work/pictures"
if [ -n "$R" ]; then
  # The attempt whose capture the ledger reports (the last one that kept pictures).
  kept="$(jq -r -s --arg n "$node" '[.[] | select(.event == "check_result" and ."ygg.node.id" == $n and (."ygg.result" | startswith("screens: kept ")))] | last | "\(."ygg.attempt") \(."ygg.result")"' "$R/ledger.jsonl" 2>/dev/null || true)"
  attempt="${kept%% *}"
  case "$attempt" in '' | null | *[!0-9]*) attempt=1 ;; esac
  folder="$R/captures/$node/$attempt"
  # shellcheck disable=SC2016 # the $ are jq's
  check "the ledger says the capture kept 24 pictures (the node $node, attempt $attempt)" \
    jq -e -s --arg n "$node" --argjson a "$attempt" \
    'any(.[]; .event == "check_result" and ."ygg.node.id" == $n and ."ygg.attempt" == $a and ."ygg.result" == "screens: kept 24 pictures")' "$R/ledger.jsonl"

  # judge CHECK: Python reads the kept folder and the transcripts. It builds the expected names itself, never from the folder.
  judge() {
    python3 -I - "$@" <<'PY'
import hashlib, json, os, re, struct, sys
what, folder = sys.argv[1], sys.argv[2]
want_views = [
    {"id": "status", "address": "/status", "prototype": "status.html"},
    {"id": "status", "state": "unavailable", "address": "/status", "prototype": "status.unavailable.html",
     "answer": {"method": "GET", "path": "/api/healthz", "status": 503}},
]
names = ["%s.%s.%s.%d.%s.png" % (v["id"], v.get("state") or "_", m, w, s)
         for v in want_views for m in ("light", "dark") for w in (390, 820, 1280) for s in ("built", "prototype")]
manifest = json.load(open(os.path.join(folder, "manifest.json")))
files = manifest["files"]
if what == "manifest":
    ok = len(files) == 24 and [f["name"] for f in files] == names and manifest["views"] == want_views
    sys.exit(0 if ok else 1)
if what == "files":
    total = 0
    for f in files:
        data = open(os.path.join(folder, f["name"]), "rb").read()
        total += len(data)
        if len(data) > 2 << 20 or hashlib.sha256(data).hexdigest() != f["sha256"] or len(data) != f["bytes"]:
            sys.exit(1)
        if data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
            sys.exit(1)
        w, h = struct.unpack(">II", data[16:24])
        if not (0 < w <= 1280 and 0 < h <= 1632):
            sys.exit(1)
    sys.exit(0 if total <= 18 << 20 and len(files) == 24 else 1)
# a reviewer's transcript: what, folder, path of the transcript
t = json.load(open(sys.argv[3]))
if what == "reviewer":
    want = [".ygg-inputs/screens/" + n for n in names]
    if t.get("images") != want or t.get("image_bytes") != [f["bytes"] for f in files]:
        sys.exit(1)
    m = re.search(r"^## Input: screens\n(.*?)(?=^## Input: |\Z)", t["prompt"], re.M | re.S)
    if not m:
        sys.exit(1)
    block = re.findall(r"^```json\n(.*?)^```$", m.group(1), re.M | re.S)
    listed = [i for b in block for i in json.loads(b)]
    sys.exit(0 if [i.get("picture") for i in listed] == want else 1)
if what == "none":
    sys.exit(0 if not t.get("images") and "## Input: screens" not in t["prompt"] else 1)
sys.exit(2)
PY
  }
  check "the manifest lists 24 pictures of the 2 views (the screen, and its state unavailable with the answer GET /api/healthz 503), in the order of the reviewers' list ($folder/manifest.json)" \
    judge manifest "$folder"
  check "each of the 24 pictures is a PNG of the manifest's hash, within 2 MiB, 1280 x 1632 pixels and 18 MiB in all" judge files "$folder"
  for who in spec-compliance quality; do
    check "the $who reviewer's session got the 24 pictures, attached in order, and its prompt lists them ($R/transcripts/$node-$who-$attempt.json)" \
      judge reviewer "$folder" "$R/transcripts/$node-$who-$attempt.json"
  done
  check "the simplicity reviewer got no picture and no section screens" judge none "$folder" "$R/transcripts/$node-simplicity-$attempt.json"
  leaked="$(git -C "$project/repos/web" log --all --name-only --format= 2>/dev/null | grep -c -E '\.(light|dark)\.[0-9]+\.(built|prototype)\.png$' || true)"
  check "no picture is in the web leaf's history (Odin never commits one)" [ "$leaked" = 0 ]

  # The copy for a person. Odin's own check made the hash sure, so the script copies only what the manifest names.
  mkdir "$pictures"
  copied=0
  while IFS= read -r name; do
    [ -f "$folder/$name" ] && cp -- "$folder/$name" "$pictures/$name" && copied=$((copied + 1))
  done < <(jq -r '.files[].name' "$folder/manifest.json" 2>/dev/null || true)
  check "the $copied pictures are copied to $pictures (24 expected)" [ "$copied" -eq 24 ]
  note "pictures: $(du -sk "$pictures" | cut -f1) KiB in $copied files; the largest is $(find "$pictures" -type f -printf '%s %f\n' | sort -n | tail -n 1)"
fi

echo
echo "smoke-captures: the folder is $work"
[ ! -d "$pictures" ] || echo "smoke-captures: the pictures are in $pictures"
printf '%s\n' "${results[@]}" >"$work/report.txt"
echo "smoke-captures: the report is $work/report.txt"
if [ "$bad" -ne 0 ]; then echo "smoke-captures: a check failed"; exit 1; fi
echo "smoke-captures: every check passed"
