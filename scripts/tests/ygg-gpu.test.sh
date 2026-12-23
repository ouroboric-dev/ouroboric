#!/usr/bin/env bash
# Tests for ygg-gpu.sh.   scripts/tests/ygg-gpu.test.sh
# A fake `nvidia-ctk` (its version and what `cdi generate` writes), a fake `sudo` that logs and runs its command, a
# folder of CDI specs (YGG_CDI_DIRS) and a fake ygg-engine.sh (YGG_ENGINE_SH) stand in for the real tools. The whole
# test runs under env -i (hermetic.sh): no real GPU, engine or sudo is ever reached.
# shellcheck disable=SC2329 # check calls has by name
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
YGG_SCRIPTS_FROM="$HERE/.." # the umbrella's scripts folder
# shellcheck source-path=SCRIPTDIR/.. source=yggdrasil-scripts.sh
. "$HERE/../yggdrasil-scripts.sh" # sets YGG_SCRIPTS: the helpers moved to yggdrasil (B-541, B-567)
YT="$YGG_SCRIPTS/tests"
HERMETIC_PASS="${HERMETIC_PASS:+$HERMETIC_PASS }YGG_SCRIPTS" # the second, env -i run finds the helpers where the first did
# shellcheck source=/dev/null # the helper is in yggdrasil, an empty folder in a fresh checkout
. "$YT/hermetic.sh"
hermetic_enter "$@"
S="$HERE/.."
trap 'rm -rf -- "$T"' EXIT
fail=0
check() {
  local d="$1"; shift
  if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; [ -z "${VERBOSE:-}" ] || sed 's/^/     | /' "$T/out"; fi
}
run() {
  hermetic_path_ok "$PATH" || { echo "FAIL the test's PATH leaves its folder: $PATH"; exit 3; }
  "$@" >"$T/out" 2>&1; rc=$?
}
has() { grep -q -F -- "$1" "$T/out"; }

C="$T/cdi" X="$T/hostfiles" LOG="$T/calls"
export YGG_SUDO="$T/bin/sudo" FAKE_T="$T" YGG_FOLDER="$T/work" YGG_HOME="$T/yhome" YGG_CDI_DIRS="$C:$T/cdi2" FAKE_LOG="$LOG" FAKE_X="$X" FAKE_C="$C"
cat >"$T/bin/nvidia-ctk" <<'FAKE'
#!/bin/sh
echo "nvidia-ctk $*" >>"$FAKE_LOG"
case "$1" in
  --version) echo "NVIDIA Container Toolkit CLI version $FAKE_VER"; echo "commit: abc" ;;
  cdi) # cdi generate --output=FILE: a spec that names the driver files that exist now
    out="${3#--output=}"
    case "$out" in "$FAKE_T"/*) ;; *) out="$FAKE_C/nvidia.yaml" ;; esac # never write outside the test folder
    mkdir -p "$(dirname "$out")"
    { echo "devices:"; for f in "$FAKE_X"/*; do echo "  - hostPath: $f"; done; } >"$out" ;;
  *) exit 64 ;;
esac
FAKE
cat >"$T/bin/sudo" <<'FAKE'
#!/bin/sh
echo "sudo $*" >>"$FAKE_LOG"
[ -z "$FAKE_SUDO_FAIL" ] || { echo "sudo: a password is required" >&2; exit 1; }
exec "$@"
FAKE
cat >"$T/engine.sh" <<'FAKE'
#!/bin/bash
echo "engine $*" >>"$FAKE_LOG"
[ -z "$FAKE_ENGINE_DOWN" ] || { echo "ygg-engine: the engine socket is not there" >&2; exit 2; }
[ "$1" != check ] || exit 0
[ "$1" = run ] || exit 64
[ -z "$FAKE_CUDA_FAIL" ] || { echo "Error: setting up CDI devices: unresolvable CDI devices nvidia.com/gpu=all" >&2; exit 125; }
echo "NVIDIA GeForce RTX 4090, 24564 MiB"
FAKE
chmod +x "$T/bin/nvidia-ctk" "$T/bin/sudo" "$T/engine.sh"
export YGG_ENGINE_SH="$T/engine.sh"

reset() { # toolkit-version|none   none|current|stale|second-dir
  rm -rf "$C" "$T/cdi2" "$X" "$LOG" ; mkdir -p "$X" "$T/work"; : >"$LOG"; touch "$X/libcuda.so" "$X/nvidia-smi"
  unset FAKE_VER FAKE_SUDO_FAIL FAKE_ENGINE_DOWN FAKE_CUDA_FAIL
  # a host may have the real nvidia-ctk on PATH: the script is pointed at the fake, or at nothing
  if [ "$1" = none ]; then export YGG_NVIDIA_CTK="$T/bin/absent"; else export YGG_NVIDIA_CTK="$T/bin/nvidia-ctk" FAKE_VER="$1"; fi
  case "$2" in
    current) mkdir -p "$C"; printf 'devices:\n  - hostPath: %s/libcuda.so\n  - hostPath: "%s/nvidia-smi"\n' "$X" "$X" >"$C/nvidia.yaml" ;;
    stale) mkdir -p "$C"; printf 'devices:\n  - hostPath: %s/libcuda.so\n  - hostPath: /gone/libnvidia.so\n' "$X" >"$C/nvidia.yaml" ;;
    second-dir) mkdir -p "$T/cdi2"; printf 'devices:\n  - hostPath: %s/libcuda.so\n' "$X" >"$T/cdi2/nvidia.yaml" ;;
    empty) mkdir -p "$C"; : >"$C/nvidia.yaml" ;;
  esac
  return 0
}
ran_cuda() { grep -q -F 'nvidia-smi' "$LOG"; }
generated() { grep -c -F 'nvidia-ctk cdi generate' "$LOG" || true; }

# --- check
reset 1.20.1 current
run "$S/ygg-gpu.sh" check
check "check with everything in place prints the GPU and exits 0" bash -c "[ $rc = 0 ] && grep -q -F 'gpu: NVIDIA GeForce RTX 4090 24564 MiB' '$T/out'"
check "it ran the CUDA image pinned by digest through ygg-engine, with the folder" bash -c "grep -q -F 'docker.io/nvidia/cuda@sha256:59436e8ac61921052d8f420be8b8cb8b117f1d7cc643397a289e37aaa0b83ea1' '$LOG' && grep -q -F -- 'engine run --folder $T/work' '$LOG'"
check "with the CDI device" grep -q -F -- '--device nvidia.com/gpu=all' "$LOG"
check "and asked nvidia-smi for the name and memory" grep -q -F -- 'nvidia-smi --query-gpu=name,memory.total --format=csv,noheader' "$LOG"
check "check never called sudo" bash -c "! grep -q '^sudo' '$LOG'"

reset 1.21.0 current
run "$S/ygg-gpu.sh" check
check "a toolkit newer than the pinned version is fine (it is a minimum)" bash -c "[ $rc = 0 ]"

reset none none
run "$S/ygg-gpu.sh" check
check "check without the toolkit exits 3, says missing: toolkit and points at NVIDIA's install guide" bash -c "[ $rc = 3 ] && grep -q -F 'missing: toolkit' '$T/out' && grep -q -F 'https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html' '$T/out'"
check "and does not run the container" bash -c "! grep -q nvidia-smi '$LOG'"
check "and names no package manager" bash -c "! grep -q -i -E 'dnf|apt|pacman|yum|zypper' '$T/out'"

reset 1.19.0 current
run "$S/ygg-gpu.sh" check
check "a toolkit older than the pinned version is missing: toolkit, and says which version is needed" bash -c "[ $rc = 3 ] && grep -q -F 'missing: toolkit' '$T/out' && grep -q -F '1.20.1' '$T/out'"

reset 1.20.1 none
run "$S/ygg-gpu.sh" check
check "check with the toolkit and no spec exits 3: missing: spec, and names setup" bash -c "[ $rc = 3 ] && grep -q -F 'missing: spec' '$T/out' && ! grep -q 'stale' '$T/out' && grep -q 'ygg-gpu.sh setup' '$T/out'"

reset 1.20.1 empty
run "$S/ygg-gpu.sh" check
check "an empty spec file is a missing spec" bash -c "[ $rc = 3 ] && grep -q -F 'missing: spec' '$T/out'"

reset 1.20.1 stale
run "$S/ygg-gpu.sh" check
check "a spec that names a host file that is gone (a driver update) is missing: stale spec" bash -c "[ $rc = 3 ] && grep -q -F 'missing: stale spec' '$T/out' && grep -q 'ygg-gpu.sh setup' '$T/out'"

reset 1.20.1 second-dir
run "$S/ygg-gpu.sh" check
check "a spec in the second CDI folder counts" bash -c "[ $rc = 0 ]"

reset 1.20.1 current
FAKE_ENGINE_DOWN=1 run "$S/ygg-gpu.sh" check
check "check exits 2 when the engine does not answer, and runs nothing else" bash -c "[ $rc = 2 ] && grep -q 'engine socket' '$T/out' && ! grep -q nvidia-ctk '$LOG'"

reset 1.20.1 current
FAKE_CUDA_FAIL=1 run "$S/ygg-gpu.sh" check
check "a CUDA container that fails is exit 1 and says what to do after a driver update" bash -c "[ $rc = 1 ] && grep -q 'unresolvable CDI' '$T/out' && grep -q 'ygg-gpu.sh setup' '$T/out'"

reset 1.20.1 stale
run "$S/ygg-gpu.sh" check --folder "$T/it2"
check "the printed fix keeps --folder when one was given" bash -c "grep -F 'fix: ' '$T/out' | grep -q -F -- '--folder $T/it2'"
reset 1.20.1 stale
run "$S/ygg-gpu.sh" check
check "and has no --folder when none was given" bash -c "grep -F 'fix: ' '$T/out' | grep -q -v -F -- '--folder'"

# --- setup
reset 1.20.1 none
run "$S/ygg-gpu.sh" setup
check "setup with no spec generates it once into /etc/cdi/nvidia.yaml through sudo, then runs check" bash -c "[ $rc = 0 ] && grep -q -E '^sudo .*nvidia-ctk cdi generate --output=/etc/cdi/nvidia.yaml' '$LOG' && grep -q 'gpu:' '$T/out'"

reset 1.20.1 stale
run "$S/ygg-gpu.sh" setup
check "setup with a stale spec generates it again into the file it found" bash -c "[ $rc = 0 ] && grep -q -E '^sudo .*nvidia-ctk cdi generate --output=$C/nvidia.yaml' '$LOG' && ! grep -q gone '$C/nvidia.yaml' && grep -q 'gpu:' '$T/out'"

reset 1.20.1 current
run "$S/ygg-gpu.sh" setup
check "setup with all in place changes nothing: no sudo, no generate" bash -c "[ $rc = 0 ] && ! grep -q -e '^sudo' -e 'cdi generate' '$LOG'"
check "and it still runs the check" ran_cuda

reset none none
run "$S/ygg-gpu.sh" setup
check "setup without the toolkit installs nothing: exit 3, the install guide, and no sudo" bash -c "[ $rc = 3 ] && grep -q 'install-guide' '$T/out' && ! grep -q '^sudo' '$LOG'"

reset 1.20.1 none
FAKE_SUDO_FAIL=1 run "$S/ygg-gpu.sh" setup
check "setup where sudo fails is exit 1 and prints the command to run by hand" bash -c "[ $rc = 1 ] && grep -q -F 'cdi generate --output=/etc/cdi/nvidia.yaml' '$T/out' && ! grep -q 'gpu: NVIDIA' '$T/out'"
reset 1.20.1 none
YGG_SUDO="$T/bin/absent-sudo" run "$S/ygg-gpu.sh" setup
check "setup on a host with no sudo is exit 1 and prints the command (run it as root)" bash -c "[ $rc = 1 ] && grep -q -F 'cdi generate --output=/etc/cdi/nvidia.yaml' '$T/out'"

reset 1.20.1 none
FAKE_ENGINE_DOWN=1 run "$S/ygg-gpu.sh" setup
check "setup with an engine that does not answer exits 2 before it changes anything" bash -c "[ $rc = 2 ] && ! grep -q -e '^sudo' -e nvidia-ctk '$LOG'"

# --- the work folder comes from the resolver, nothing is guessed
reset 1.20.1 current
run env -u YGG_FOLDER "$S/ygg-gpu.sh" check
check "with no work folder anywhere it stops with exit 2 and names ygg init" bash -c "[ $rc = 2 ] && grep -q 'ygg init' '$T/out' && [ ! -s '$LOG' ]"
run "$S/ygg-gpu.sh" check --machine x
check "--machine is gone: a usage error" bash -c "[ $rc = 2 ] && grep -q usage '$T/out'"
run "$S/ygg-gpu.sh" frobnicate
check "an unknown mode prints usage and exits 2" bash -c "[ $rc = 2 ] && grep -q usage '$T/out'"
check "no WSL, no Podman machine, no package manager in the script" bash -c "! grep -v '^[[:space:]]*#' '$S/ygg-gpu.sh' | grep -q -i -E 'wsl|machine|dnf|apt-get|pacman|yum|zypper'"
check "the script sets no CONTAINER_HOST itself" bash -c "! grep -q CONTAINER_HOST '$S/ygg-gpu.sh'"

hermetic_done
echo; [ "$fail" -eq 0 ] && echo "ygg-gpu.test.sh: all ok" || echo "ygg-gpu.test.sh: FAILURES"
exit "$fail"
