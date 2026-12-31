#!/usr/bin/env bash
# No test and no test data names the port of the operator's model server.   scripts/tests/server-port.test.sh
# `ygg doctor` and `ygg endpoint models` call the endpoints of a config, and a script can call the server of a model list.
# So a made-up address has port 1 of 127.0.0.1, where nothing answers, or the port of a stand-in that the test started.
# One line may name the port: the host_port of the example list, which `ygg-models.sh setup` writes for an operator. A
# test gets that list through a fake ygg, which gives another port.
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
port=80""88 # in two parts, so that this file does not name it
names() { # FOLDER: each line that names the port, but for the one of the example list
  grep -r -n -I -w --exclude-dir=__pycache__ -- "$port" "$1" | grep -v -E "/models\.example\.yaml:[0-9]+:  host_port: $port( |\$)"
}
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
T="$(mktemp -d)"; trap 'rm -rf -- "$T"' EXIT
mkdir -p "$T/planted" "$T/clean"
printf 'url: http://127.0.0.1:%s/v1\n' "$port" >"$T/planted/factory.yaml"
printf '  host_port: %s  # a comment\nport: 1%s\n' "$port" "$port" >"$T/clean/models.example.yaml"
check "a planted address is found" test -n "$(names "$T/planted")"
check "the line of the example list, and a longer number, are none" test -z "$(names "$T/clean")"
found="$(names "$HERE"; names "$HERE/../testdata")"
[ -z "$found" ] || printf '%s\n' "$found" | cut -c1-200
check "no test and no test data names the port of the operator's model server" test -z "$found"
[ "$fail" -eq 0 ] && echo "all ok"
exit "$fail"
