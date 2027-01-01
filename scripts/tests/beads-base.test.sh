#!/usr/bin/env bash
# Tests for scripts/beads.sh base-image and scripts/publish-beads-base.sh.
# A fake ygg-engine.sh first on PATH logs each call and answers `image
# exists` from a file, so no engine, network or credentials are used.
# shellcheck disable=SC2329  # the case functions are called by check
# shellcheck disable=SC2016  # the bash -c strings take $1 by design
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BEADS="$HERE/../beads.sh"
PUBLISH="$HERE/../publish-beads-base.sh"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }

mkdir -p "$T/bin"
cat >"$T/bin/fake-engine.sh" <<'FAKE'
#!/usr/bin/env bash
# Logs the call; `check` answers 0; `run -- podman image exists REF`
# answers 0 when REF is listed in $FAKE_IMAGES, 1 otherwise.
echo "$*" >> "$FAKE_ENGINE_LOG"
if [ "$1" = "check" ]; then exit 0; fi
if [ "$1" = "run" ] && [ "$2" = "--" ] && [ "$3" = "podman" ] && [ "$4" = "image" ] && [ "$5" = "exists" ]; then
  grep -qxF "$6" "$FAKE_IMAGES" 2>/dev/null
  exit $?
fi
exit 0
FAKE
chmod +x "$T/bin/fake-engine.sh"

export YGG_ENGINE_SH="$T/bin/fake-engine.sh"
export FAKE_ENGINE_LOG="$T/engine.log"
export FAKE_IMAGES="$T/images"
: > "$FAKE_ENGINE_LOG"
: > "$FAKE_IMAGES"

# --- beads.sh base-image: two refs, one 12-hex recipe id -----------------
out="$(YGG_ENGINE_SH='' "$BEADS" base-image 2>/dev/null)" || { echo "FAIL base-image runs"; fail=1; }
local_ref="$(printf '%s\n' "$out" | sed -n '1p')"
ghcr_ref="$(printf '%s\n' "$out" | sed -n '2p')"
check "base-image prints two lines" test "$(printf '%s\n' "$out" | wc -l)" -eq 2
check "base-image local ref shape" bash -c '[[ "$1" =~ ^localhost/ouroboric-beads-base:[0-9a-f]{12}$ ]]' _ "$local_ref"
check "base-image ghcr ref shape" bash -c '[[ "$1" =~ ^ghcr\.io/ouroboric-dev/board-beads-base:bd1\.4\.2-[0-9a-f]{12}$ ]]' _ "$ghcr_ref"
check "base-image refs share one recipe id" test "${local_ref##*:}" = "${ghcr_ref##*bd1.4.2-}"

# --- publish --dry-run: prints tag and push, calls no engine -------------
: > "$FAKE_ENGINE_LOG"
dry="$(YGG_ENGINE_SH='' "$PUBLISH" --dry-run 2>&1)" || { echo "FAIL publish --dry-run runs"; fail=1; }
check "dry-run prints the tag command" grep -qF "podman tag $local_ref $ghcr_ref" <<<"$dry"
check "dry-run prints the push command" grep -qF "podman push $ghcr_ref" <<<"$dry"
check "dry-run calls no engine" test ! -s "$FAKE_ENGINE_LOG"

# --- publish with the local image present: tag + push, no setup ----------
: > "$FAKE_ENGINE_LOG"
printf '%s\n' "$local_ref" > "$FAKE_IMAGES"
PUBLISH_BEADS_BASE_SETUP="true" "$PUBLISH" >/dev/null 2>&1 || { echo "FAIL publish with image present"; fail=1; }
check "publish tags local to ghcr" grep -qF "run -- podman tag $local_ref $ghcr_ref" "$FAKE_ENGINE_LOG"
check "publish pushes ghcr only" bash -c 'grep -c "run -- podman push" "$1" | grep -qx 1' _ "$FAKE_ENGINE_LOG"
check "publish pushes the ghcr ref" grep -qF "run -- podman push $ghcr_ref" "$FAKE_ENGINE_LOG"

# --- publish --no-build with the image absent: refuse, no push -----------
: > "$FAKE_ENGINE_LOG"
: > "$FAKE_IMAGES"
PUBLISH_BEADS_BASE_SETUP="true" "$PUBLISH" --no-build >/dev/null 2>&1 && { echo "FAIL --no-build refuses when image absent"; fail=1; } || echo "ok   --no-build refuses when image absent"
check "--no-build pushes nothing" bash -c '! grep -q "run -- podman push" "$1"' _ "$FAKE_ENGINE_LOG"

# --- publish with the image absent builds first ---------------------------
: > "$FAKE_ENGINE_LOG"
: > "$FAKE_IMAGES"
PUBLISH_BEADS_BASE_SETUP="printf 'setup ran\n' >> $FAKE_ENGINE_LOG; printf '%s\n' '$local_ref' >> $FAKE_IMAGES" "$PUBLISH" >/dev/null 2>&1 || { echo "FAIL publish builds when image absent"; fail=1; }
check "publish builds first when image absent" grep -qxF "setup ran" "$FAKE_ENGINE_LOG"
check "publish pushes after the build" grep -qF "run -- podman push $ghcr_ref" "$FAKE_ENGINE_LOG"

exit "$fail"
