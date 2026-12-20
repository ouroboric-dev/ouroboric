#!/usr/bin/env bash
# Copy each CI base image of scripts/ci-images.json to the organisation's mirror on ghcr.io, by digest, so a CI job's
# `container: image:` is pulled from GitHub's own registry (design 2026-12-20-ci-image-mirror-design). The digest of
# the copy is the digest of the source, so the pin of OU-WI-05 does not change. An image the mirror already holds at
# its digest is left alone; a tag is never overwritten with another digest without saying so.
#   mirror-images.sh [--dry-run] [--list FILE]
# The list is a JSON array of {name, source, tag (optional), digest, mirror}. The mirror tag is `tag`, or
# `sha256-` and the first 12 hex digits of the digest when there is none. A mirror name must start with
# ghcr.io/ouroboric-dev/mirror/. Every entry is checked before any copy: exit 2 and nothing copied when one is bad.
# GHCR_USER and GHCR_TOKEN, when set, log in to ghcr.io (the token goes in on standard input, never printed).
# Needs jq and skopeo. Exit 0 done (or the plan, with --dry-run), 1 a copy ended with another digest, 2 refused.
# Test: scripts/tests/mirror-images.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIST="$HERE/ci-images.json"
dry=false
die() { echo "mirror-images: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry=true; shift ;;
    --list) [ $# -ge 2 ] || die "--list needs a file"; LIST="$2"; shift 2 ;;
    *) die "usage: mirror-images.sh [--dry-run] [--list FILE]" ;;
  esac
done
[ -f "$LIST" ] || die "no list at $LIST"
jq -e 'type == "array" and length > 0' "$LIST" >/dev/null 2>&1 || die "$LIST is not a non-empty JSON array"

rows="$(jq -r '.[] | [.name // "", .source // "", .tag // "", .digest // "", .mirror // ""] | join("|")' "$LIST")"
while IFS='|' read -r name source tag digest mirror; do
  [ -n "$name" ] && [ -n "$source" ] && [ -n "$mirror" ] || die "an entry of $LIST lacks name, source or mirror"
  [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || die "$name: the digest is not a full sha256 digest: $digest"
  [[ "$mirror" == ghcr.io/ouroboric-dev/mirror/* ]] || die "$name: the mirror must start with ghcr.io/ouroboric-dev/mirror/: $mirror"
done <<<"$rows"

if [ -n "${GHCR_TOKEN:-}" ] && ! $dry; then
  printf '%s' "$GHCR_TOKEN" | skopeo login ghcr.io -u "${GHCR_USER:?GHCR_USER is needed with GHCR_TOKEN}" --password-stdin >/dev/null
fi

bad=0
while IFS='|' read -r name source tag digest mirror; do
  [ -n "$tag" ] || tag="sha256-${digest:7:12}"
  dest="$mirror:$tag"
  have="$(skopeo inspect --format '{{.Digest}}' "docker://$dest" 2>/dev/null || true)"
  if [ "$have" = "$digest" ]; then echo "ok    $name: $dest is at $digest"; continue; fi
  if $dry; then echo "would copy $source@$digest to $dest (the mirror has: ${have:-nothing})"; continue; fi
  echo "copy  $source@$digest to $dest"
  skopeo copy --all --preserve-digests "docker://$source@$digest" "docker://$dest"
  now="$(skopeo inspect --format '{{.Digest}}' "docker://$dest" 2>/dev/null || true)"
  if [ "$now" != "$digest" ]; then
    echo "mirror-images: $dest has the digest ${now:-none} after the copy; the list says $digest" >&2
    bad=1
  fi
done <<<"$rows"
exit "$bad"
