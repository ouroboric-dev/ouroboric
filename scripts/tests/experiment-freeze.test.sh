#!/usr/bin/env bash
# Tests for experiment-freeze.py: a finished run's outputs become a replay script that pauses at the tasks.
#   scripts/tests/experiment-freeze.test.sh
# shellcheck disable=SC2329,SC2016  # the python texts hold literal quotes
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
FRZ() { uv run --no-project --quiet --with PyYAML==6.0.4 python -I "$SCRIPTS/experiment-freeze.py" "$@"; }
O="$T/outputs"; mkdir -p "$O"
printf '{"title": "D"}\n' > "$O/design.json"
printf '{"title": "S",  "x": 1}\n' > "$O/spec.json"
printf '{"tasks": [{"id": "demo-T001"}, {"id": "demo-T002"}]}\n' > "$O/plan.json"
printf '{"id": "home"}\n' > "$O/ui-screen-home.json"
printf '{"done": true}\n' > "$O/demo-t001-implement.json"
printf '{"r": 1}\n' > "$O/demo-t001-implement-quality.json"
printf '{"retro": 1}\n' > "$O/retro.json"
FRZ --outputs "$O" --out "$T/replay.yaml" > "$T/out.txt" 2>&1; rc=$?
py() { uv run --no-project --quiet --with PyYAML==6.0.4 python -I -c "import yaml, json, sys; d = yaml.safe_load(open(sys.argv[1]))
$1" "$T/replay.yaml"; }
check "it writes the replay and exits 0" bash -c "[ $rc -eq 0 ] && test -s '$T/replay.yaml'"
check "each upstream output is one ok answer holding the same JSON, white space removed" py '
s = d["steps"]
assert set(s) >= {"design", "spec", "plan", "ui-screen-home"}, set(s)
r = s["spec"][0]["result"]; assert r["status"] == "ok" and json.loads(r["output"]) == {"title": "S", "x": 1} and " " not in r["output"].replace("S", ""), r'
check "the task nodes and the retro are not replayed as answers: the task nodes pause with a quota error" py '
s = d["steps"]
assert "retro" not in s and "demo-t001-implement-quality" not in s
assert s["demo-t001-implement"][0] == {"error": "pause here: the freeze ends at the tasks", "kind": "quota"}
assert s["demo-t002-implement"][0]["kind"] == "quota", s["demo-t002-implement"]'
big="$T/big"; mkdir -p "$big"; cp "$O"/*.json "$big/"
python3 -I -c "import json; json.dump({'tasks': [{'id': 'demo-T001'}], 'pad': 'x' * 300000}, open('$big/plan.json', 'w'))"
FRZ --outputs "$big" --out "$T/big.yaml" > /dev/null 2>&1
big_ok() { grep -q '"submits": true' "$T/big.yaml" && grep -q '"submitted":' "$T/big.yaml"; }
check "an output over 262,144 bytes is a submitted document and the script says submits" big_ok
FRZ --outputs "$O" --out "$T/img.yaml" --images > /dev/null 2>&1
check "--images says images: true" grep -q '"images": true' "$T/img.yaml"
FRZ --outputs "$T/nope" --out "$T/x.yaml" > "$T/e.txt" 2>&1; rc=$?
check "a missing outputs folder is exit 2" bash -c "[ $rc -eq 2 ]"
rm -f "$O/plan.json"; FRZ --outputs "$O" --out "$T/y.yaml" > "$T/e2.txt" 2>&1; rc=$?
check "a run with no plan has nothing to pause at: exit 2 and it says so" bash -c "[ $rc -eq 2 ] && grep -qi plan '$T/e2.txt'"
# --realms DIR: the realms moved on since the source run, and the run refuses a spec that pins an older realm version.
R="$T/realms"; mkdir -p "$R/helheim-go" "$R/niflheim-local"
printf 'name: helheim-go\nversion: 0.2.0\n' > "$R/helheim-go/pack.yaml"
printf 'name: niflheim-local\n# a comment\nversion: 0.3.0\ncompose_version: "2.40.3"\n' > "$R/niflheim-local/pack.yaml"
O2="$T/outputs2"; mkdir -p "$O2"; cp "$O"/*.json "$O2/"; printf '{"tasks": [{"id": "demo-T001"}]}\n' > "$O2/plan.json"
printf '{"title": "S", "leaves": {"runtime": {"realm": "niflheim-local", "realm_version": "0.1.0"}, "leaves": {"repos/api": {"realm": "helheim-go", "realm_version": "0.1.0", "description": "d"}}}}\n' > "$O2/spec.json"
FRZ --outputs "$O2" --out "$T/re.yaml" --realms "$R" > "$T/re.txt" 2>&1; rc=$?
re_ok() { uv run --no-project --quiet --with PyYAML==6.0.4 python -I -c "
import yaml, json, sys
d = yaml.safe_load(open(sys.argv[1])); s = json.loads(d['steps']['spec'][0]['result']['output'])
assert s['leaves']['runtime']['realm_version'] == '0.3.0' and s['leaves']['leaves']['repos/api']['realm_version'] == '0.2.0', s
assert s['leaves']['leaves']['repos/api']['description'] == 'd' and s['title'] == 'S'" "$T/re.yaml"; }
check "--realms sets each leaf's realm_version in the spec to the store's version, and nothing else" bash -c "[ $rc -eq 0 ]" 
check "the spec of the replay holds the store's versions" re_ok
FRZ --outputs "$O2" --out "$T/re2.yaml" --realms "$T/none" > "$T/re2.txt" 2>&1; rc=$?
check "a realms folder that is missing is exit 2" bash -c "[ $rc -eq 2 ]"
# --describe-contracts: the realm's contract check (vacuum) fails an openapi.yaml whose info has no description, and the plan's
# contract texts have none, so a task with a contract could never land.
O3="$T/outputs3"; mkdir -p "$O3"; cp "$O"/*.json "$O3/"
python3 -I -c "
import json
c1 = 'openapi: 3.0.3\ninfo:\n  title: slotbook\n  version: 1.0.0\nservers:\n  - url: /\npaths:\n  /api/x:\n    get: {}\n'
c2 = 'openapi: 3.0.3\ninfo:\n  title: slotbook\n  description: kept\n  version: 1.0.0\npaths:\n  /api/y:\n    get: {}\n'
json.dump({'tasks': [{'id': 'demo-T001'}, {'id': 'demo-T002', 'contract': c1}, {'id': 'demo-T003', 'contract': c2}]}, open('$O3/plan.json', 'w'))"
FRZ --outputs "$O3" --out "$T/dc.yaml" --describe-contracts > "$T/dc.txt" 2>&1; rc=$?
dc_ok() { uv run --no-project --quiet --with PyYAML==6.0.4 python -I -c "
import yaml, json, sys
d = yaml.safe_load(open(sys.argv[1])); p = {t['id']: t for t in json.loads(d['steps']['plan'][0]['result']['output'])['tasks']}
assert 'contract' not in p['demo-T001']
c = yaml.safe_load(p['demo-T002']['contract']); assert c['info']['description'] and c['info']['title'] == 'slotbook' and c['servers'] == [{'url': '/'}], c
assert p['demo-T003']['contract'].count('description') == 1 + 2, p['demo-T003']['contract']  # its own, and the two of healthz
h = c['paths']['/api/healthz']['get']; assert h['operationId'] == 'getHealth' and set(h['responses']) == {'200', '503'}, h" "$T/dc.yaml"; }
check "--describe-contracts gives a contract's info a description when it has none, keeps one it has, and keeps the template's /api/healthz" bash -c "[ $rc -eq 0 ]"
check "the plan of the replay holds the described contracts" dc_ok
exit "$fail"
