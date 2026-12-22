#!/usr/bin/env bash
# The GPU of the factory's engine, set up once and checked again after a driver update or on a new machine.
#   ygg-gpu.sh check [--folder DIR]   report what is missing, or run a CUDA container on the engine and print
#                                     `gpu: <name> <memory>`
#   ygg-gpu.sh setup [--folder DIR]   generate the CDI spec where it is missing or stale (one `sudo nvidia-ctk cdi
#                                     generate`), then run check
# A thin wrapper of `ygg gpu check|setup` (B-522, B-524), run in the engine's environment (ygg-engine.sh). What the
# check and the setup do, the messages (`missing: toolkit`, `missing: spec`, `missing: stale spec`) and the exit codes
# (0 ready; 1 setup or the CUDA container failed; 2 the engine does not answer or bad usage; 3 not ready) are ygg's;
# its README says it. DIR is the work folder (--folder, YGG_FOLDER, then config.yaml: lib/ygg-home.sh). The toolkit is
# the operator's to install: neither this script nor ygg installs it. YGG_CMD names ygg (default: the one on PATH);
# YGG_ENGINE_SH replaces the ygg-engine.sh next to this script, for tests. YGG_GPU_TOOLKIT, YGG_GPU_IMAGE,
# YGG_CDI_DIRS, YGG_NVIDIA_CTK and YGG_SUDO reach ygg through the environment.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source-path=SCRIPTDIR source=lib/ygg-home.sh
. "$HERE/lib/ygg-home.sh"
engine_sh="${YGG_ENGINE_SH:-$HERE/ygg-engine.sh}"
usage() { echo "usage: ygg-gpu.sh setup|check [--folder DIR]" >&2; exit 2; }
[ $# -ge 1 ] || usage
mode="$1"; shift
case "$mode" in setup | check) ;; *) usage ;; esac
dir=""
while [ $# -gt 0 ]; do
  case "$1" in
    --folder) [ $# -ge 2 ] || usage; dir="$2"; shift 2 ;;
    *) usage ;;
  esac
done
dir="$(ygg_folder "$dir")" || exit 2
# shellcheck disable=SC2086 # YGG_CMD may be several words
exec "$engine_sh" run --folder "$dir" -- ${YGG_CMD:-ygg} gpu "$mode" --folder "$dir"
