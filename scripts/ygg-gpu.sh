#!/usr/bin/env bash
# The GPU of the factory's engine, set up once and checked again after a driver update or on a new machine. The
# engine resolves a CDI device, so the NVIDIA container toolkit must be installed and a CDI spec must name the
# driver's files as they are now.
#   ygg-gpu.sh check [--folder DIR]   report what is missing, or run a CUDA container through ygg-engine.sh and print
#                                     `gpu: <name> <memory>`
#   ygg-gpu.sh setup [--folder DIR]   generate the CDI spec where it is missing or stale (one `sudo nvidia-ctk cdi
#                                     generate`), then run check
# DIR is the work folder (--folder, YGG_FOLDER, then config.yaml: lib/ygg-home.sh); it is passed to ygg-engine.sh.
# The toolkit is the operator's to install with their own package manager (the NVIDIA install guide lists them): this
# script never installs it. YGG_GPU_TOOLKIT (default 1.20.1) is the lowest version it accepts.
# The spec is the first nvidia.yaml in the folders of YGG_CDI_DIRS (default /var/run/cdi:/etc/cdi), and it is stale
# when a hostPath it names does not exist (a driver update moved the files). `setup` writes it where it found one,
# else /etc/cdi/nvidia.yaml, with `sudo "$ctk" cdi generate --output=FILE`; where sudo fails or is not there it
# prints that command, for the operator to run as root, and exits 1.
# Exit codes: 0 ready; 1 setup or the CUDA container failed; 2 the engine does not answer, no work folder, or bad
# usage; 3 not ready: `missing: toolkit`, `missing: spec` or `missing: stale spec`, with what fixes it.
# The engine is checked first, by setup too, before anything is changed. It never starts, stops or re-creates the
# engine, and sets no engine variable (ygg-engine.sh does).
# Pinned: the CUDA image YGG_GPU_IMAGE (by digest). Tests: YGG_ENGINE_SH replaces the ygg-engine.sh next to this script,
# YGG_NVIDIA_CTK the nvidia-ctk and YGG_SUDO the sudo.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=yggdrasil-scripts.sh
. "$HERE/yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YGG_SCRIPTS/lib/ygg-home.sh"
engine_sh="${YGG_ENGINE_SH:-$YGG_SCRIPTS/ygg-engine.sh}"
ver="${YGG_GPU_TOOLKIT:-1.20.1}"
image="${YGG_GPU_IMAGE:-docker.io/nvidia/cuda@sha256:59436e8ac61921052d8f420be8b8cb8b117f1d7cc643397a289e37aaa0b83ea1}"
cdi_dirs="${YGG_CDI_DIRS:-/var/run/cdi:/etc/cdi}"
ctk="${YGG_NVIDIA_CTK:-nvidia-ctk}" sudo_cmd="${YGG_SUDO:-sudo}"
guide=https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html

usage() { echo "usage: ygg-gpu.sh setup|check [--folder DIR]" >&2; exit 2; }
[ $# -ge 1 ] || usage
mode="$1"; shift
case "$mode" in setup | check) ;; *) usage ;; esac
dir="" given=0
while [ $# -gt 0 ]; do
  case "$1" in
    --folder) [ $# -ge 2 ] || usage; dir="$2"; given=1; shift 2 ;;
    *) usage ;;
  esac
done
dir="$(ygg_folder "$dir")" || exit 2

# The engine must answer before anything else is read or changed.
err="$(mktemp)"; rc=0
"$engine_sh" check --folder "$dir" >/dev/null 2>"$err" || rc=$?
if [ "$rc" -ne 0 ]; then cat "$err" >&2; rm -f -- "$err"; echo "ygg-gpu: the engine does not answer" >&2; exit 2; fi
rm -f -- "$err"

# state: set st to ok, toolkit, spec or "stale spec"; spec_file is the spec that was found.
st="" spec_file=""
state() {
  local have d f p
  command -v "$ctk" >/dev/null 2>&1 || { st=toolkit; return; }
  have="$("$ctk" --version 2>/dev/null | sed -n 's/.*version \([0-9][0-9.]*\).*/\1/p' | head -n 1)" || true
  if [ -z "$have" ] || [ "$(printf '%s\n%s\n' "$ver" "$have" | sort -V | head -n 1)" != "$ver" ]; then st=toolkit; return; fi
  while IFS= read -r d; do
    [ -n "$d" ] && [ -s "$d/nvidia.yaml" ] && { spec_file="$d/nvidia.yaml"; break; }
  done < <(printf '%s\n' "$cdi_dirs" | tr ':' '\n')
  [ -n "$spec_file" ] || { st=spec; return; }
  while IFS= read -r f; do
    p="${f#*hostPath:}"; p="${p#"${p%%[![:space:]]*}"}"; p="${p%"${p##*[![:space:]]}"}"; p="${p#[\"\']}"; p="${p%[\"\']}"
    [ -z "$p" ] || [ -e "$p" ] || { st="stale spec"; return; }
  done < <(grep 'hostPath:' "$spec_file" || true)
  st=ok
}

fix_cmd() {
  printf '%s setup' "$0"
  [ "$given" -eq 0 ] || printf ' --folder %q' "$dir"
}

do_check() {
  local out
  state
  case "$st" in
    ok) ;;
    toolkit)
      echo "missing: toolkit"
      echo "fix: install the NVIDIA container toolkit $ver or later with your package manager ($guide), then run: $(fix_cmd)"
      exit 3 ;;
    *)
      echo "missing: $st"
      echo "fix: $(fix_cmd)"
      exit 3 ;;
  esac
  out="$("$engine_sh" run --folder "$dir" -- podman run --rm --device nvidia.com/gpu=all "$image" \
    nvidia-smi --query-gpu=name,memory.total --format=csv,noheader 2>&1)" || {
    echo "ygg-gpu: the CUDA container failed (after a driver update, run: $(fix_cmd)):" >&2; printf '%s\n' "$out" >&2; exit 1
  }
  echo "gpu: $(printf '%s\n' "$out" | tail -n 1 | sed 's/, / /')"
}

if [ "$mode" = setup ]; then
  state
  if [ "$st" = spec ] || [ "$st" = "stale spec" ]; then
    target="${spec_file:-/etc/cdi/nvidia.yaml}"
    echo "ygg-gpu: generating the CDI spec ($st) in $target"
    if ! command -v "$sudo_cmd" >/dev/null 2>&1 || ! "$sudo_cmd" "$ctk" cdi generate --output="$target" >/dev/null; then
      echo "ygg-gpu: could not generate the spec; run this as root, then run check again:" >&2
      echo "  $ctk cdi generate --output=$target" >&2
      exit 1
    fi
  fi
fi
do_check
