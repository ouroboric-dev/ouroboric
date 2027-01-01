#!/usr/bin/env bash
# Publish the bd base image to GHCR: the intermediate image
# scripts/beads.sh build_image builds from the pinned Scotty
# dashboard, which the board's Containerfile builds from. The
# final ouroboric-beads image is not pushed: only the base is
# needed outside this tree.
#
#   scripts/publish-beads-base.sh [--dry-run] [--no-build]
#
# --dry-run prints the tag and push commands and runs no engine
# command. --no-build refuses (exit 2) when the local base image
# is absent, instead of building it with scripts/beads.sh setup.
# GHCR_USER and GHCR_TOKEN in the environment log in first; with
# neither set the engine's existing login is assumed. The token
# is never printed. Every engine call goes through
# ygg-engine.sh; CONTAINER_HOST is never set here.
# Test: scripts/tests/beads-base.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=yggdrasil-scripts.sh
. "$HERE/yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the engine helper
engine_sh="${YGG_ENGINE_SH:-$YGG_SCRIPTS/ygg-engine.sh}"
BEADS="${BEADS_SH:-$HERE/beads.sh}"
# The setup command, overridable so tests can stub the build.
# shellcheck disable=SC2034
SETUP_CMD="${PUBLISH_BEADS_BASE_SETUP:-$BEADS setup}"

die() { echo "publish-beads-base: $*" >&2; exit 2; }

dry_run=0 no_build=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry_run=1 ;;
    --no-build) no_build=1 ;;
    *) die "unknown argument: $arg" ;;
  esac
done

mapfile -t refs < <("$BEADS" base-image) || die "scripts/beads.sh base-image failed"
local_ref="${refs[0]:-}"
ghcr_ref="${refs[1]:-}"
[ -n "$local_ref" ] && [ -n "$ghcr_ref" ] || die "scripts/beads.sh base-image printed no refs"

image_exists() { "$engine_sh" run -- podman image exists "$local_ref" >/dev/null 2>&1; }

if [ "$dry_run" -eq 1 ]; then
  echo "podman tag $local_ref $ghcr_ref"
  echo "podman push $ghcr_ref"
  exit 0
fi

if ! image_exists; then
  if [ "$no_build" -eq 1 ]; then
    die "the local base image $local_ref is absent; run scripts/beads.sh setup first"
  fi
  # SETUP_CMD is a command line by design, run as written.
  eval "$SETUP_CMD"
  image_exists || die "the local base image $local_ref is still absent after setup"
fi

if [ -n "${GHCR_USER:-}" ] && [ -n "${GHCR_TOKEN:-}" ]; then
  printf '%s' "$GHCR_TOKEN" | "$engine_sh" run -- podman login ghcr.io \
    -u "$GHCR_USER" --password-stdin >/dev/null
fi

"$engine_sh" run -- podman tag "$local_ref" "$ghcr_ref"
"$engine_sh" run -- podman push "$ghcr_ref"
echo "published $ghcr_ref"
