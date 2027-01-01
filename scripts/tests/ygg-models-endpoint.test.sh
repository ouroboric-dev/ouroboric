#!/usr/bin/env bash
# Tests for `ygg-models.sh endpoint` (model-endpoints T042).   scripts/tests/ygg-models-endpoint.test.sh
# It prints the server's entry for the `endpoints` of a config, from the model list alone: no engine and no server is
# asked, so the fakes of podman, curl and the scripts beside it only write down a call. Like the experiment tests it
# runs PyYAML through uv, which the hermetic folder of ygg-models.test.sh has not.
# shellcheck disable=SC2329,SC2016 # run calls models by name; the $ in the patterns is literal
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
M="$HERE/../ygg-models.sh"
T="$(mktemp -d)"; trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out" "$T/err"; fi; }
run() { "$@" >"$T/out" 2>"$T/err"; rc=$?; }
export YGG_HOME="$T/ygg-home"; mkdir -p "$YGG_HOME" "$T/bin" "$T/dir"
: >"$T/dir/factory.yaml"
for c in podman curl engine.sh gpu.sh; do printf '#!/bin/sh\necho "%s $*" >>"%s/touched"\nexit 1\n' "$c" "$T" >"$T/bin/$c"; done
cat >"$T/bin/ygg" <<E2
#!/bin/sh
echo "\$*" >>"$T/ygg.calls"
[ "\$1 \$2" = "models server" ] || { echo "\$*" >>"$T/touched"; exit 1; }
! grep -q made-up-fault "\$5" || { echo "ygg: \$5: made up" >&2; exit 2; }
printf 'NAME=n\nNETWORK=n\nPORT=8089\nHOST_PORT=8077\nWEIGHTS=/w\nSTATE=/s\nENGINE_WEIGHTS=/w\nENGINE_STATE=/s\n'
E2
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" YGG_CMD="$T/bin/ygg" YGG_ENGINE_SH="$T/bin/engine.sh" YGG_GPU_SH="$T/bin/gpu.sh"
models() { "$M" --models "$T/models.yaml" --folder "$T/dir" "$@"; }

cat >"$T/models.yaml" <<'E2'
server: { name: n, network: n, port: 8089, host_port: 8077, weights: /w, state: /s }
models:
  glimmer-4b:
    file: g.gguf
    context: 102400
    output: 32768
    args: { reasoning-effort: low }
    price: { input: 0.10, output: 0.40, cache_read: 0.02 }
  "1e3":
    file: h.gguf
    context: 8192
    output: 1024
    price: { input: 0, output: 0 }
E2
run models endpoint
check "endpoint: exit 0" test "$rc" -eq 0
cat >"$T/want" <<'E2'
endpoints:
  home:
    url: http://127.0.0.1:8077/v1
    paid: false
    private: true
    models:
      "1e3": { context: 8192, output: 1024, price: { input: 0, output: 0 } }
      "glimmer-4b": { context: 102400, output: 32768, price: { input: 0.1, output: 0.4, cache_read: 0.02 } }
E2
check "it prints the entry of the config: the address, the sizes and the price of each model" diff "$T/want" "$T/out"
check "what the list can't say is said beside it, not in it" bash -c 'grep -q "efforts" "$1" && grep -q "images" "$1"' _ "$T/err"
check "the list is judged by ygg first" grep -q -x "models server --config $T/dir/factory.yaml $T/models.yaml" "$T/ygg.calls"
check "no engine, no container and no server is asked" test ! -e "$T/touched"
check "nothing is written" test -z "$(find "$YGG_HOME" -type f)"

run "$M" --models "$HERE/../testdata/models/models.example.yaml" --folder "$T/dir" endpoint
check "the example list has an entry too" grep -q -x '      "qwen3.8-27b": { context: 102400, output: 32768, price: { input: 0.1, output: 0.4 } }' "$T/out"
cat >"$T/models.yaml" <<'E2'
models:
  many: { file: g, context: 100001, output: 1024, args: { parallel: "4" }, price: { input: 0, output: 0 } }
  shared: { file: g, context: 100001, output: 1024, args: { parallel: 4, kv-unified: "true" }, price: { input: 0, output: 0 } }
E2
run models endpoint
check "with parallel above 1 the context is one request's part, with a remark" grep -q -x '      "many": { context: 25000, .* }  # the 100001 of the list divided by its parallel 4, which each request can use at least' "$T/out"
check "but not when the requests share it" grep -q -x '      "shared": { context: 100001, .* }' "$T/out"
echo "# made-up-fault" >>"$T/models.yaml"
run models endpoint
check "a list that ygg refuses: its reason, no entry and a failure" bash -c '[ "$1" -ne 0 ] && [ ! -s "$2" ] && grep -q "made up" "$3"' _ "$rc" "$T/out" "$T/err"
run models endpoint more
check "endpoint takes no argument" test "$rc" -eq 2
check "the usage names it" grep -q "|endpoint" "$T/err"
check "still nothing was asked" test ! -e "$T/touched"
[ "$fail" -eq 0 ] && echo "all ok"
exit "$fail"
