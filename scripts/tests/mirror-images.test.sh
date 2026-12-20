#!/usr/bin/env bash
# Tests for mirror-images.sh.   scripts/tests/mirror-images.test.sh
# A fake `skopeo` first on PATH logs each call and answers `inspect` from a folder of "registry" files, so no
# network or credentials are used.
# shellcheck disable=SC2329  # the case functions are called by check
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../mirror-images.sh"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }

D1=sha256:1111111111111111111111111111111111111111111111111111111111111111
D2=sha256:2222222222222222222222222222222222222222222222222222222222222222

mkdir -p "$T/bin" "$T/reg"
cat >"$T/bin/skopeo" <<'FAKE'
#!/usr/bin/env bash
# fake skopeo: `inspect --format {{.Digest}} docker://REF` prints the digest in $REG/<REF with / and : as _>, else
# fails; `copy` records the copy and makes the destination appear with the digest in $COPY_DIGEST (default: the source's).
echo "skopeo $*" >>"$FAKE_LOG"
key() { printf '%s' "${1#docker://}" | tr '/:@' '___'; }
case "$1" in
  login) cat >/dev/null; exit 0 ;;
  inspect) f="$REG/$(key "${@: -1}")"; [ -f "$f" ] && { cat "$f"; exit 0; }; exit 1 ;;
  copy)
    src="${@: -2:1}"; dst="${@: -1}"
    echo "${COPY_DIGEST:-${src##*@}}" >"$REG/$(key "${dst}")"
    exit 0 ;;
esac
exit 2
FAKE
chmod +x "$T/bin/skopeo"
export PATH="$T/bin:$PATH" REG="$T/reg" FAKE_LOG="$T/log"

# list <file> <digest> [mirror]: a one-image list.
list() {
  printf '[{"name":"golang","source":"public.ecr.aws/docker/library/golang","tag":"1.26-bookworm","digest":"%s","mirror":"%s"}]\n' \
    "$2" "${3:-ghcr.io/ouroboric-dev/mirror/golang}" >"$1"
}
run() { : >"$FAKE_LOG"; rm -f "$REG"/*; "$S" "$@" >"$T/out" 2>&1; echo $? >"$T/rc"; }

# run <script args>: a fresh log and registry, then a real run; its output is in $T/out and its exit code in $T/rc.
rcis() { [ "$(cat "$T/rc")" = "$1" ]; }
copies() { grep -c '^skopeo copy' "$FAKE_LOG"; }
said() { grep -q -- "$1" "$T/out"; }
logged() { grep -q -- "$1" "$FAKE_LOG"; }

list "$T/l1.json" "$D1"
run --list "$T/l1.json"
c1() { rcis 0 && [ "$(copies)" = 1 ]; }
check "a missing image is copied: exit 0, one copy" c1
check "the copy keeps every platform and the digest" logged \
  "copy --all --preserve-digests docker://public.ecr.aws/docker/library/golang@$D1 docker://ghcr.io/ouroboric-dev/mirror/golang:1.26-bookworm"

# The mirror already holds the tag at the digest.
: >"$FAKE_LOG"; rm -f "$REG"/*
echo "$D1" >"$REG/ghcr.io_ouroboric-dev_mirror_golang_1.26-bookworm"
"$S" --list "$T/l1.json" >"$T/out" 2>&1; echo $? >"$T/rc"
c2() { rcis 0 && [ "$(copies)" = 0 ]; }
check "an image already on the mirror at the digest: no copy, exit 0" c2

COPY_DIGEST=$D2 run --list "$T/l1.json"
c3() { rcis 1 && said 'digest'; }
check "a copy whose digest differs from the list: exit 1, says so" c3

run --dry-run --list "$T/l1.json"
c4() { rcis 0 && [ "$(copies)" = 0 ] && said 'would copy'; }
check "--dry-run copies nothing and says what it would copy" c4

list "$T/l2.json" "sha256:abc"
run --list "$T/l2.json"
c5() { rcis 2 && [ "$(copies)" = 0 ]; }
check "a digest that is not a full sha256: exit 2, nothing copied" c5

list "$T/l3.json" "$D1" "docker.io/library/golang"
run --list "$T/l3.json"
check "a mirror name outside ghcr.io/ouroboric-dev/mirror/: exit 2, nothing copied" c5

printf '[{"name":"node","source":"public.ecr.aws/docker/library/node","digest":"%s","mirror":"ghcr.io/ouroboric-dev/mirror/node"}]\n' "$D1" >"$T/l4.json"
run --list "$T/l4.json"
check "an image with no tag gets the tag sha256-<12 hex of the digest>" logged 'mirror/node:sha256-111111111111$'

run --list "$T/missing.json"
check "a missing list: exit 2" rcis 2

GHCR_USER=u GHCR_TOKEN=secret run --list "$T/l1.json"
c6() { logged 'skopeo login ghcr.io' && ! grep -q secret "$T/out" "$FAKE_LOG"; }
check "with GHCR_TOKEN it logs in to ghcr.io, and never prints the token" c6

# The shipped list passes the same checks (dry run).
run --dry-run
check "the shipped list passes its own checks" rcis 0

exit "$fail"
