#!/usr/bin/env bash
# Tests for check-repos.sh's ruleset check against a fake gh.   scripts/tests/check-repos.test.sh
# SHARD=<name>[,<name>…] runs only that section; unset runs all. A selection matching nothing fails at the end.
# Sections: ruleset settings shared agents services operator make compose ci reviewfix blocks sync images.
# shellcheck disable=SC2016 # the bash -c texts in the sync section are data: $1 and $2 are for the inner shell
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
SHARD_MATCHED=0
shard() { # NAME: true when SHARD is unset or names NAME; a match is recorded for the no-match failure at the end
  [ -z "${SHARD:-}" ] && return 0
  case ",$SHARD," in *",$1,"*) SHARD_MATCHED=1; return 0 ;; *) return 1 ;; esac
}
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
mkdir -p "$T/bin" "$T/GET" && cp "$HERE/fake-gh" "$T/bin/gh" && chmod +x "$T/bin/gh"
export PATH="$T/bin:$PATH" FAKE_GH_DIR="$T"
STD='{"type":"deletion"},{"type":"non_fast_forward"},{"type":"pull_request","parameters":{"allowed_merge_methods":["squash"],"required_approving_review_count":1,"dismiss_stale_reviews_on_push":true,"require_last_push_approval":true}}'
CHECK='{"type":"required_status_checks","parameters":{"strict_required_status_checks_policy":true,"required_status_checks":[{"context":"test","integration_id":15368}]}}'
OTHER='{"type":"required_status_checks","parameters":{"strict_required_status_checks_policy":true,"required_status_checks":[{"context":"test","integration_id":999}]}}'
LINT='{"type":"required_status_checks","parameters":{"strict_required_status_checks_policy":true,"required_status_checks":[{"context":"lint","integration_id":15368}]}}'
BOTH='{"type":"required_status_checks","parameters":{"strict_required_status_checks_policy":true,"required_status_checks":[{"context":"test","integration_id":15368},{"context":"lint","integration_id":15368}]}}'
TASK='{"type":"required_status_checks","parameters":{"strict_required_status_checks_policy":true,"required_status_checks":[{"context":"task","integration_id":15368}]}}'
# repo <name> <workflows: none|lint|ci|both|task> <rules json>
repo() {
  echo '[{"id":1,"name":"protect-main","enforcement":"active"}]' > "$T/GET/repos_ouroboric-dev_$1_rulesets.json"
  echo "{\"rules\":[$3]}" > "$T/GET/repos_ouroboric-dev_$1_rulesets_1.json"
  case "$2" in lint|both) echo '{"name":"lint.yml"}' > "$T/GET/repos_ouroboric-dev_$1_contents_.github_workflows_lint.yml.json" ;; esac
  case "$2" in ci|both) echo '{"name":"ci.yml"}' > "$T/GET/repos_ouroboric-dev_$1_contents_.github_workflows_ci.yml.json" ;; esac
  case "$2" in test|citest) echo '{"name":"test.yml"}' > "$T/GET/repos_ouroboric-dev_$1_contents_.github_workflows_test.yml.json" ;; esac
  case "$2" in citest) echo '{"name":"ci.yml"}' > "$T/GET/repos_ouroboric-dev_$1_contents_.github_workflows_ci.yml.json" ;; esac
  case "$2" in task) echo '{"name":"task.yml"}' > "$T/GET/repos_ouroboric-dev_$1_contents_.github_workflows_task.yml.json" ;; esac
  return 0
}
result() { "$HERE/../check-repos.sh" --check ruleset "$1" | cut -d' ' -f1; }

if shard ruleset; then
repo plain none "$STD";              check "no CI, standard rules: PASS" [ "$(result plain)" = PASS ]
repo unrequired ci "$STD";        check "CI, but its check isn't required: FAIL" [ "$(result unrequired)" = FAIL ]
repo required ci "$STD,$CHECK";   check "CI, and test from GitHub Actions is required: PASS" [ "$(result required)" = PASS ]
repo spoofable ci "$STD,$OTHER";  check "CI, but another app can satisfy the check: FAIL" [ "$(result spoofable)" = FAIL ]
repo stray none "$STD,$CHECK";       check "a required check with no CI to pass it: FAIL" [ "$(result stray)" = FAIL ]
repo lintreq lint "$STD,$LINT";    check "lint.yml, and lint is required: PASS" [ "$(result lintreq)" = PASS ]
repo bothreq both "$STD,$BOTH";    check "both workflows, lint and test required (any order): PASS" [ "$(result bothreq)" = PASS ]
repo lintmiss lint "$STD";         check "lint.yml, but lint is not required: FAIL" [ "$(result lintmiss)" = FAIL ]
repo lintstray none "$STD,$LINT";  check "lint required with no lint.yml: FAIL" [ "$(result lintstray)" = FAIL ]
repo testyml test "$STD,$CHECK";   check "test.yml, and test is required: PASS" [ "$(result testyml)" = PASS ]
repo testmiss test "$STD";         check "test.yml, but test is not required: FAIL" [ "$(result testmiss)" = FAIL ]
repo citest citest "$STD,$CHECK";  check "ci.yml and test.yml, test required once: PASS" [ "$(result citest)" = PASS ]
repo taskreq task "$STD,$TASK";    check "task.yml, and task from GitHub Actions is required: PASS" [ "$(result taskreq)" = PASS ]
repo taskmiss task "$STD";         check "task.yml, but task is not required: FAIL" [ "$(result taskmiss)" = FAIL ]
repo taskstray none "$STD,$TASK";  check "task required with no task.yml: FAIL" [ "$(result taskstray)" = FAIL ]

fi

# settings: a factory repo passes only with issues on, any other repo only with issues off.
# The fake answers the GraphQL query with one canned reply per FAKE_GH_DIR.
settings_result() { # <repo> <hasIssuesEnabled> [autoMergeAllowed, default true]
  local d; d="$(mktemp -d -p "$T")"; mkdir -p "$d/GET"
  echo "{\"data\":{\"repository\":{\"visibility\":\"PUBLIC\",\"hasIssuesEnabled\":$2,\"hasWikiEnabled\":false,\"mergeCommitAllowed\":false,\"rebaseMergeAllowed\":false,\"autoMergeAllowed\":${3:-true}}}}" > "$d/GET/graphql.json"
  FAKE_GH_DIR="$d" "$HERE/../check-repos.sh" --check settings "$1" | cut -d' ' -f1
}
if shard settings; then
check "settings, factory repo with issues on: PASS" [ "$(settings_result yggdrasil true)" = PASS ]
check "settings, factory repo with issues off: FAIL" [ "$(settings_result asgard false)" = FAIL ]
check "settings, other repo with issues off: PASS" [ "$(settings_result gungnir false)" = PASS ]
check "settings, other repo with issues on: FAIL" [ "$(settings_result ouroboric true)" = FAIL ]
check "settings, auto-merge off: FAIL" [ "$(settings_result gungnir false false)" = FAIL ]

fi

# shared: the realms carry one copy of each shared script, and helheim-go's is the source.
# A fixture umbrella: <helheim-go docs.sh|-> <midgard-react docs.sh|-|nodir> [<helheim-go protected-common|->] [<midgard-react protected-common|->]
# protected-common defaults to the same content in both realms; "-" leaves it out.
F=devcontainer/checks/docs.sh
PC=devcontainer/checks/protected-common
shared_root() {
  local d; d="$(mktemp -d -p "$T")"
  mkdir -p "$d/yggdrasil/helheim-go/devcontainer/checks"
  [ "$1" = - ] || printf '%s\n' "$1" > "$d/yggdrasil/helheim-go/$F"
  [ "${3-pc}" = - ] || printf '%s\n' "${3-pc}" > "$d/yggdrasil/helheim-go/$PC"
  if [ "$2" != nodir ]; then
    mkdir -p "$d/yggdrasil/midgard-react/devcontainer/checks"
    [ "$2" = - ] || printf '%s\n' "$2" > "$d/yggdrasil/midgard-react/$F"
    [ "${4-pc}" = - ] || printf '%s\n' "${4-pc}" > "$d/yggdrasil/midgard-react/$PC"
  fi
  echo "$d"
}
shared() { CHECK_REPOS_ROOT="$1" "$HERE/../check-repos.sh" --check shared "$2"; }

if shard shared; then
r="$(shared_root same same)"
check "shared, same file in both realms: PASS" [ "$(shared "$r" midgard-react)" = "PASS midgard-react shared" ]
check "shared, helheim-go against itself: PASS" [ "$(shared "$r" helheim-go)" = "PASS helheim-go shared" ]
r="$(shared_root same other)"
check "shared, one byte different: FAIL naming docs.sh" [ "$(shared "$r" midgard-react)" = "FAIL midgard-react shared: $F differs from helheim-go's" ]
r="$(shared_root same same pc other)"
check "shared, protected-common differs: FAIL naming protected-common" [ "$(shared "$r" midgard-react)" = "FAIL midgard-react shared: $PC differs from helheim-go's" ]
r="$(shared_root same same pc -)"
check "shared, protected-common missing in midgard-react: FAIL naming the path" [ "$(shared "$r" midgard-react)" = "FAIL midgard-react shared: $r/yggdrasil/midgard-react/$PC is missing" ]
r="$(shared_root same -)"
check "shared, file missing in midgard-react: FAIL naming the path" [ "$(shared "$r" midgard-react)" = "FAIL midgard-react shared: $r/yggdrasil/midgard-react/$F is missing" ]
r="$(shared_root same nodir)"
check "shared, midgard-react not checked out: FAIL naming the path" [ "$(shared "$r" midgard-react)" = "FAIL midgard-react shared: $r/yggdrasil/midgard-react/$F is missing" ]
check "shared, not a realm: PASS" [ "$(shared "$r" gungnir)" = "PASS gungnir shared: not a realm" ]
r="$(shared_root - same)"
check "shared, helheim-go's source missing: FAIL for midgard-react" [ "$(shared "$r" midgard-react)" = "FAIL midgard-react shared: $r/yggdrasil/helheim-go/$F is missing" ]
check "shared, helheim-go's source missing: FAIL for helheim-go" [ "$(shared "$r" helheim-go)" = "FAIL helheim-go shared: $r/yggdrasil/helheim-go/$F is missing" ]
# A hash that can't be computed must fail closed, not compare equal as two empty strings.
mkdir -p "$T/nohash" && printf '#!/bin/sh\nexit 1\n' > "$T/nohash/sha256sum" && chmod +x "$T/nohash/sha256sum"
r="$(shared_root same same)"
check "shared, sha256sum fails: FAIL naming the file" [ "$(PATH="$T/nohash:$PATH" shared "$r" midgard-react)" = "FAIL midgard-react shared: can't read $r/yggdrasil/helheim-go/$F" ]

fi

if shard agents; then
# agents: voluspa is a leaf, so it lives at <root>/yggdrasil/voluspa and must link the yggdrasil invariants.
mkdir -p "$T/vroot/yggdrasil/voluspa"
printf '# AGENTS.md: Voluspa\n\nInvariants: https://github.com/ouroboric-dev/yggdrasil/blob/main/AGENTS.md#invariants\n' > "$T/vroot/yggdrasil/voluspa/AGENTS.md"
check "agents, voluspa is a leaf under yggdrasil: PASS" [ "$(CHECK_REPOS_ROOT="$T/vroot" "$HERE/../check-repos.sh" --check agents voluspa)" = "PASS voluspa agents" ]

fi

# services: the services' versions live in niflheim-local's pack; mimir's Dockerfile and helheim-go's template CI copy them.
# A fixture root; each argument overrides a part: seaweed=<digest> pgci=<image> pgpkg=<package> shape=folded|inline|nopkg, and drop=<repo> leaves a clone out.
PGIMG=docker.io/library/postgres:18.4-bookworm@sha256:882236b897e39051d2368c5ccc6cda944904723506b2dfc97f2a8f5bc9afa382
SWD=sha256:fc9f76fa993ad69966ffeb2f65d0318fcae39c6f8e20cf68ef7b3a5cb97769e5
services_root() {
  local d seaweed="$SWD" pgci="$PGIMG" pgpkg="postgresql-18=18.4-1.pgdg120+1" shape=folded drop="" weedfmt=plain a
  for a in "$@"; do case "$a" in seaweed=*) seaweed="${a#*=}" ;; pgci=*) pgci="${a#*=}" ;; pgpkg=*) pgpkg="${a#*=}" ;; shape=*) shape="${a#*=}" ;; drop=*) drop="${a#*=}" ;; weedfmt=*) weedfmt="${a#*=}" ;; esac; done
  d="$(mktemp -d -p "$T")"
  mkdir -p "$d/yggdrasil/niflheim-local" "$d/yggdrasil/helheim-go/templates/api/.github/workflows" "$d/mimir/client-gallery-lite/environment"
  { printf 'services:\n  postgres:\n'
    if [ "$shape" = folded ]; then printf '    image: >-\n      %s\n' "$PGIMG"; else printf '    image: %s\n' "$PGIMG"; fi
    printf '    env:\n      POSTGRES_DB: app\n  s3:\n    image: docker.io/chrislusf/seaweedfs:4.45@%s\n    ports: [8333]\n' "$SWD"
  } > "$d/yggdrasil/niflheim-local/pack.yaml"
  { printf 'jobs:\n  test:\n    services:\n      postgres:\n        image: >-\n          %s\n        env:\n          POSTGRES_DB: app\n' "$pgci"
  } > "$d/yggdrasil/helheim-go/templates/api/.github/workflows/ci.yml"
  local from=FROM as=AS flag=""
  [ "$weedfmt" != lower ] || { from=from; as=as; }
  [ "$weedfmt" != flag ] || flag="--platform=linux/amd64 "
  { printf '%s %sdocker.io/chrislusf/seaweedfs:4.45@%s %s weed\nFROM mcr.microsoft.com/playwright:v1.63.0-noble@sha256:eff1\n' "$from" "$flag" "$seaweed" "$as"
    if [ "$shape" = nopkg ]; then printf 'RUN apt-get install -y postgresql-18\n'; else printf 'RUN apt-get install -y --no-install-recommends \\\n    %s \\\n    git\n' "$pgpkg"; fi
  } > "$d/mimir/client-gallery-lite/environment/Dockerfile"
  case "$drop" in mimir) rm -rf "$d/mimir" ;; helheim-go|niflheim-local) rm -rf "$d/yggdrasil/$drop" ;; esac
  echo "$d"
}
# shellcheck disable=SC2053  # the pattern is meant as a glob
matches() { [[ "$1" == $2 ]]; }   # <text> <glob pattern>
services() { CHECK_REPOS_ROOT="$1" "$HERE/../check-repos.sh" --check services "${@:2}"; }

if shard services; then
r="$(services_root)"
check "services, the copies agree: PASS" [ "$(services "$r" | cut -d' ' -f1 | sort -u)" = PASS ]
check "services, prints both Postgres minors" matches "$(services "$r")" "*18.4*18.4*"
r="$(services_root shape=inline)"
check "services, an inline image line: PASS" [ "$(services "$r" | cut -d' ' -f1 | sort -u)" = PASS ]
r="$(services_root seaweed=sha256:0000)"
out="$(services "$r")"
check "services, another weed digest: FAIL naming the Dockerfile and both digests" matches "$out" "*FAIL*client-gallery-lite/environment/Dockerfile*sha256:0000*$SWD*"
r="$(services_root pgci=docker.io/library/postgres:18.4-bookworm@sha256:0000)"
out="$(services "$r")"
check "services, another CI image: FAIL naming ci.yml and both images" matches "$out" "*FAIL*ci.yml*sha256:0000*$PGIMG*"
r="$(services_root pgpkg=postgresql-17=17.4-1)"
out="$(services "$r")"
check "services, another major: FAIL naming the Dockerfile and both majors" matches "$out" "*FAIL*Dockerfile*17*18*"
r="$(services_root shape=nopkg)"
out="$(services "$r")"
check "services, an unpinned package: FAIL" matches "$out" "*FAIL*Dockerfile*pinned*"
r="$(services_root weedfmt=lower)"
check "services, a lower-case as: PASS" [ "$(services "$r" | cut -d' ' -f1 | sort -u)" = PASS ]
r="$(services_root weedfmt=flag)"
check "services, FROM --platform=... IMAGE AS weed: PASS" [ "$(services "$r" | cut -d' ' -f1 | sort -u)" = PASS ]
r="$(services_root pgpkg="postgresql-18=\${PGV}")"
out="$(services "$r")"
check "services, an ARG-based pin: FAIL, pin the literal version" matches "$out" "*FAIL*Dockerfile*pin the literal version*" 
r="$(services_root pgpkg=postgresql-18=18.5-1.pgdg120+1)"
out="$(services "$r"; echo "exit $?")"
check "services, another minor: PASS with a line that says so" matches "$out" "*minor*18.4*18.5*exit 0" && ! matches "$out" "*FAIL*"
for m in niflheim-local helheim-go mimir; do
  r="$(services_root drop=$m)"
  out="$(services "$r")"
  check "services, no $m clone: FAIL naming the path" matches "$out" "*FAIL*$m*" && ! matches "$out" "*PASS*"
done
r="$(services_root)"
check "services, once per call whatever repos are named" [ "$(services "$r" ouroboric yggdrasil gungnir | grep -c 'services')" = "$(services "$r" | grep -c 'services')" ]
out="$(CHECK_REPOS_ROOT="$r" "$HERE/../check-repos.sh" --check agents gungnir 2>&1)"
check "services, not in the default checks" [ "$(grep -c '^\(FAIL\|PASS\) niflheim-local services' <<<"$out")" = 0 ]
check "services, the check never names the hidden suites" [ -z "$(grep -n 'hidden-suites\|huldra\|credentials\|factory.env' <(sed -n '/^check_services/,/^}/p' "$HERE/../check-repos.sh"))" ]

fi

# operator: no tracked file names the operator who runs the check. The names come from the machine (the
# login and the home folder's name) and from the user accounts in orgs/local/, or from CHECK_REPOS_OPERATOR.
O="$T/oroot"
# clone <repo path under $O> <file> <text>: a git repo with one tracked file
clone() { mkdir -p "$O/$1/$(dirname "$2")"; printf '%s\n' "$3" > "$O/$1/$2"
  git -C "$O/$1" init -q 2>/dev/null; git -C "$O/$1" add -- "$2"; }
operator() { CHECK_REPOS_ROOT="$O" "$HERE/../check-repos.sh" --check operator "$@"; }

if shard operator; then
clone asgard README.md 'cd ~/zed/ouroboric/asgard'
clone yggdrasil/odin main_test.go 'Owner: "ouroboric-dev"'
out="$(CHECK_REPOS_OPERATOR=zed operator asgard odin)"
check "operator, a file that names the operator: FAIL, with the file" grep -qx 'FAIL asgard operator: names the operator in README.md' <<<"$out"
check "operator, a repo that names only the org: PASS" grep -qx 'PASS odin operator' <<<"$out"
check "operator, the output never prints the names" bash -c "! grep -qw zed <<<'$out'"
check "operator, the match ignores case and needs a whole word" bash -c "
  [ \"\$(CHECK_REPOS_OPERATOR=ZED CHECK_REPOS_ROOT='$O' '$HERE/../check-repos.sh' --check operator asgard | cut -d' ' -f1)\" = FAIL ] &&
  [ \"\$(CHECK_REPOS_OPERATOR=ze CHECK_REPOS_ROOT='$O' '$HERE/../check-repos.sh' --check operator asgard | cut -d' ' -f1)\" = PASS ]"
printf 'zed\n' > "$O/asgard/untracked.txt"
check "operator, an untracked file is not checked" [ "$(CHECK_REPOS_OPERATOR=nobody operator asgard)" = 'PASS asgard operator' ]
check "operator, without its clone: FAIL" [ "$(CHECK_REPOS_OPERATOR=zed operator gleipnir | cut -d' ' -f1)" = FAIL ]
check "operator, from the machine: the login" \
  [ "$(env -u CHECK_REPOS_OPERATOR USER=zed HOME="$T/h/someone" REPO_ORGS_DIR="$T/none" CHECK_REPOS_ROOT="$O" "$HERE/../check-repos.sh" --check operator asgard | cut -d' ' -f1)" = FAIL ]
check "operator, from the machine: the home folder's name" \
  [ "$(env -u CHECK_REPOS_OPERATOR USER=someone HOME="$T/h/zed" REPO_ORGS_DIR="$T/none" CHECK_REPOS_ROOT="$O" "$HERE/../check-repos.sh" --check operator asgard | cut -d' ' -f1)" = FAIL ]
mkdir -p "$T/orgs/local"
printf '%s\n' '{"org":"zed","owner":"user","licence":"MIT","copyright":"Z"}' > "$T/orgs/local/zed.json"
check "operator, from the machine: a user account in orgs/local/" \
  [ "$(env -u CHECK_REPOS_OPERATOR USER=someone HOME="$T/h/someone" REPO_ORGS_DIR="$T/orgs" CHECK_REPOS_ROOT="$O" "$HERE/../check-repos.sh" --check operator asgard | cut -d' ' -f1)" = FAIL ]
check "operator, no names at all: FAIL, never a silent pass" \
  [ "$(CHECK_REPOS_OPERATOR=' ' operator odin | cut -d' ' -f1)" = FAIL ]
# The past records keep their paths as written; any other file in the same folders is checked.
clone yggdrasil docs/2-engineering/plans/2026-10-12-yggdrasil-v0/tasks.md 'cd /home/zed/ouroboric'
check "operator, a listed past record: PASS" [ "$(CHECK_REPOS_OPERATOR=zed operator yggdrasil)" = 'PASS yggdrasil operator' ]
clone yggdrasil docs/2-engineering/plans/2026-11-01-next/tasks.md 'cd /home/zed/ouroboric'
check "operator, a new plan beside the records: FAIL" grep -q 'tasks.md' <<<"$(CHECK_REPOS_OPERATOR=zed operator yggdrasil)"
check "operator, in the default checks" grep -q 'operator' <(sed -n 's/.*checks=(\(settings.*\))$/\1/p' "$HERE/../check-repos.sh")

fi

# make (OU-WI-01): a Makefile at the root with the shared targets, and `make` alone runs help. Local clones only.
W="$T/wroot"
# mkrepo <repo> [file text]...: a repo folder with files; text may hold \n and \t
mkrepo() { local r="$1"; shift; mkdir -p "$W/$r"; while [ $# -ge 2 ]; do mkdir -p "$W/$r/$(dirname "$1")"; printf '%b' "$2" > "$W/$r/$1"; shift 2; done; }
wcheck() { local c="$1"; shift; CHECK_REPOS_ROOT="$W" "$HERE/../check-repos.sh" --check "$c" "$@"; }
MK_OK='.PHONY: help check test lint\nhelp:\n\t@echo help\ncheck: lint test\n\t@echo check\ntest:\n\t@echo test\nlint:\n\t@echo lint\n'

if shard make; then
mkrepo mk-ok Makefile "$MK_OK"
mkrepo mk-nolint Makefile '.PHONY: help check test\nhelp:\n\t@echo h\ncheck:\n\t@echo c\ntest:\n\t@echo t\n'
mkrepo mk-goal Makefile 'all: help\nhelp:\n\t@echo h\ncheck:\n\t@echo c\ntest:\n\t@echo t\nlint:\n\t@echo l\n'
mkrepo mk-lower makefile "$MK_OK"
mkrepo mk-gnu GNUmakefile "$MK_OK"
# shellcheck disable=SC2016  # the Makefile text is data: $(shell ...) must not expand
mkrepo mk-hang Makefile 'X := $(shell sleep 30)\n.PHONY: help check test lint\nhelp:\n\t@echo h\ncheck test lint:\n\t@echo x\n'
out="$(wcheck make mk-ok)"
check "make, all four targets and help first: PASS" [ "${out%% *}" = PASS ]
out="$(wcheck make mk-nolint)"
check "make, lint missing: FAIL naming OU-WI-01 and lint" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'OU-WI-01 no target lint' <<<\"\$1\"" _ "$out"
out="$(wcheck make mk-goal)"
check "make, default goal is not help: FAIL naming the default goal" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'default goal' <<<\"\$1\"" _ "$out"
out="$(wcheck make mk-lower)"
check "make, only makefile: FAIL naming Makefile" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'Makefile' <<<\"\$1\"" _ "$out"
out="$(wcheck make mk-gnu)"
check "make, only GNUmakefile: FAIL naming Makefile" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'Makefile' <<<\"\$1\"" _ "$out"
out="$(wcheck make mk-absent)"
check "make, no clone: FAIL, no local clone" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'no local clone' <<<\"\$1\"" _ "$out"
start=$SECONDS
out="$(CHECK_REPOS_MAKE_TIMEOUT=2 wcheck make mk-hang mk-ok)"
check "make, a Makefile that hangs: FAIL did not answer, in under 10 s, and the next repo is checked" \
  bash -c "grep -q '^FAIL mk-hang make: .*did not answer' <<<\"\$1\" && grep -q '^PASS mk-ok make' <<<\"\$1\" && [ \$((\$2)) -lt 10 ]" _ "$out" "$((SECONDS - start))"
check "make, not in the default checks" bash -c "! sed -n 's/.*checks=(\\(settings.*\\))\$/\\1/p' '$HERE/../check-repos.sh' | grep -qw make"

fi

# compose (OU-WI-02): software that runs has compose.yaml at the root and the targets up, down, logs and ps.
MK_RUN="$MK_OK"'.PHONY: up down logs ps\nup:\n\t@echo up\ndown:\n\t@echo down\nlogs:\n\t@echo logs\nps:\n\t@echo ps\n'
MK_NOPS="$MK_OK"'.PHONY: up down logs\nup:\n\t@echo up\ndown:\n\t@echo down\nlogs:\n\t@echo logs\n'

if shard compose; then
mkrepo cp-lib Makefile "$MK_OK"
mkrepo cp-ok Makefile "$MK_RUN" compose.yaml 'services: {}\n'
mkrepo cp-nops Makefile "$MK_NOPS" compose.yaml 'services: {}\n'
mkrepo cp-umb Makefile "$MK_RUN" umbrella.yaml 'runtime: niflheim-local\n'
mkrepo cp-umbnone Makefile "$MK_OK" umbrella.yaml 'name: x\n'
mkrepo cp-runs Makefile "$MK_RUN"
mkrepo cp-yml Makefile "$MK_RUN" compose.yml 'services: {}\n'
mkrepo cp-docker Makefile "$MK_RUN" docker-compose.yml 'services: {}\n'
out="$(wcheck compose cp-lib)"
check "compose, nothing to run: PASS, nothing to run" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q 'nothing to run' <<<\"\$1\"" _ "$out"
out="$(wcheck compose cp-ok)"
check "compose, compose.yaml and the four run targets: PASS" [ "${out%% *}" = PASS ]
out="$(wcheck compose cp-nops)"
check "compose, ps missing: FAIL naming OU-WI-02 and ps" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'OU-WI-02 no target ps' <<<\"\$1\"" _ "$out"
out="$(wcheck compose cp-umb)"
check "compose, umbrella with runtime: and no compose.yaml: FAIL naming compose.yaml" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'compose.yaml' <<<\"\$1\"" _ "$out"
out="$(wcheck compose cp-umbnone)"
check "compose, umbrella without runtime: PASS" [ "${out%% *}" = PASS ]
out="$(CHECK_REPOS_RUNS=' cp-runs ' wcheck compose cp-runs)"
check "compose, a repo in RUNS with no compose.yaml: FAIL" [ "${out%% *}" = FAIL ]
out="$(CHECK_REPOS_RUNS=' cp-yml ' wcheck compose cp-yml)"
check "compose, only compose.yml in a runnable repo: FAIL naming compose.yaml" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'compose.yaml' <<<\"\$1\"" _ "$out"
out="$(CHECK_REPOS_RUNS=' cp-docker ' wcheck compose cp-docker)"
check "compose, only docker-compose.yml in a runnable repo: FAIL naming compose.yaml" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'compose.yaml' <<<\"\$1\"" _ "$out"
out="$(wcheck compose cp-absent)"
check "compose, no clone: FAIL, no local clone" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'no local clone' <<<\"\$1\"" _ "$out"
check "compose, not in the default checks" bash -c "! sed -n 's/.*checks=(\\(settings.*\\))\$/\\1/p' '$HERE/../check-repos.sh' | grep -qw compose"

fi

# ci (OU-WI-03): every run step of a workflow is `make` with targets and nothing else.
WF=.github/workflows
wf() { printf 'name: ci\non: [push]\njobs:\n  build:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v4\n%s' "$1"; }

if shard ci; then
mkrepo ci-ok "$WF/ci.yml" "$(wf '      - run: make lint\n')"
mkrepo ci-two "$WF/ci.yml" "$(wf '      - run: make lint test\n')"
mkrepo ci-pc "$WF/lint.yml" "$(wf '      - run: pre-commit run --all-files\n')"
mkrepo ci-and "$WF/ci.yml" "$(wf '      - run: make lint && npm test\n')"
mkrepo ci-block "$WF/ci.yml" "$(wf '      - run: |\n          make lint\n          npm test\n')"
mkrepo ci-pipe "$WF/ci.yml" "$(wf '      - run: make lint | tee out.txt\n')"
mkrepo ci-yaml "$WF/extra.yaml" "$(wf '      - run: npm test\n')"
mkrepo ci-bad "$WF/broken.yml" 'jobs: [unclosed\n  - : :\n'
mkrepo ci-none Makefile "$MK_OK"
out="$(wcheck ci ci-ok)"
check "ci, uses steps and run: make lint: PASS" [ "${out%% *}" = PASS ]
out="$(wcheck ci ci-two)"
check "ci, run: make lint test: PASS" [ "${out%% *}" = PASS ]
out="$(wcheck ci ci-pc)"
check "ci, pre-commit as a step: FAIL naming OU-WI-03 and the file" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'OU-WI-03' <<<\"\$1\" && grep -q 'lint.yml' <<<\"\$1\"" _ "$out"
out="$(wcheck ci ci-and)"
check "ci, make && npm test: FAIL" [ "${out%% *}" = FAIL ]
out="$(wcheck ci ci-pipe)"
check "ci, make piped: FAIL" [ "${out%% *}" = FAIL ]
out="$(wcheck ci ci-block)"
check "ci, a run block of make then npm test: FAIL" [ "${out%% *}" = FAIL ]
out="$(wcheck ci ci-yaml)"
check "ci, a .yaml workflow with a non-make step: FAIL" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'extra.yaml' <<<\"\$1\"" _ "$out"
out="$(wcheck ci ci-bad)"
check "ci, a file that is not YAML: FAIL naming the file" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'broken.yml' <<<\"\$1\"" _ "$out"
out="$(wcheck ci ci-none)"
check "ci, no .github/workflows: PASS, no CI" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q 'no CI' <<<\"\$1\"" _ "$out"
out="$(wcheck ci ci-absent)"
check "ci, no clone: FAIL, no local clone" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'no local clone' <<<\"\$1\"" _ "$out"
check "ci, the failure names the job and the step" bash -c "grep -q 'job build, step 2' <<<\"\$1\"" _ "$(wcheck ci ci-and)"
check "ci, not in the default checks" bash -c "! sed -n 's/.*checks=(\\(settings.*\\))\$/\\1/p' '$HERE/../check-repos.sh' | grep -qw ci"

fi

if shard reviewfix; then
# Review fixes: the probes read make's database, they never run recipes, and a file named like a target is no target.
mkdir -p "$W/mk-dir/test" "$W/mk-sub/sub" "$W/cp-dir/logs"
mkrepo mk-dir Makefile '.PHONY: help check lint\nhelp:\n\t@echo h\ncheck:\n\t@echo c\nlint:\n\t@echo l\n'
mkrepo mk-any Makefile '.PHONY: help\nhelp:\n\t@echo h\n%: ; @echo $@\n'
# shellcheck disable=SC2016  # Makefile text is data
mkrepo mk-sub Makefile '.DEFAULT_GOAL := all\nall:\n\t$(MAKE) -C sub\nhelp:\n\t@echo h\ncheck test lint:\n\t@echo x\n' sub/Makefile 'help:\n\t@echo sub\n'
mkrepo mk-rec Makefile '.DEFAULT_GOAL = help\n.PHONY: help check test lint\nhelp:\n\t@echo h\ncheck test lint:\n\t@echo x\n'
mkrepo mk-shadow Makefile "$MK_OK" GNUmakefile 'all:\n\t@echo gnu\n'
mkrepo mk-lc Makefile "$MK_OK" makefile 'all:\n\t@echo lc\n'
mkrepo cp-dir Makefile "$MK_OK"'.PHONY: up down ps\nup:\n\t@echo up\ndown:\n\t@echo down\nps:\n\t@echo ps\n' compose.yaml 'services: {}\n'
out="$(wcheck make mk-dir)"
check "make, a test/ folder is not a test target: FAIL no target test" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'no target test' <<<\"\$1\"" _ "$out"
out="$(wcheck make mk-any)"
check "make, a match-anything rule is not the shared targets: FAIL" [ "${out%% *}" = FAIL ]
out="$(wcheck make mk-sub)"
check "make, the default goal is read without running recipes (all, not the sub-make's help): FAIL" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q \"default goal is 'all'\" <<<\"\$1\"" _ "$out"
out="$(wcheck make mk-rec)"
check "make, .DEFAULT_GOAL = help (recursive assignment): PASS" [ "${out%% *}" = PASS ]
out="$(wcheck make mk-shadow)"
check "make, a GNUmakefile beside Makefile shadows it: FAIL naming GNUmakefile" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'GNUmakefile' <<<\"\$1\"" _ "$out"
out="$(wcheck make mk-lc)"
check "make, a makefile beside Makefile shadows it: FAIL naming makefile" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'makefile' <<<\"\$1\"" _ "$out"
out="$(wcheck compose cp-dir)"
check "compose, a logs/ folder is not a logs target: FAIL no target logs" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'no target logs' <<<\"\$1\"" _ "$out"
mkrepo ci-dry Makefile "$MK_OK" "$WF/ci.yml" "$(wf '      - run: make -n lint\n')"
mkrepo ci-flag "$WF/ci.yml" "$(wf '      - run: make -f /dev/null lint\n')"
check "ci, make -n lint (a flag that stops the check running): FAIL" [ "$(wcheck ci ci-dry | cut -d' ' -f1)" = FAIL ]
check "ci, make -f /dev/null lint: FAIL" [ "$(wcheck ci ci-flag | cut -d' ' -f1)" = FAIL ]

fi

if shard blocks; then
# blocks (OU-WI-10): a big shell suite needs a selector, and a documented `go test` needs `-run` documented beside it.
# bigtest <path under $W> <guarded|plain>: a 305-line .test.sh; guarded carries a shard() selector.
bigtest() { mkdir -p "$W/$1/scripts/tests"
  { echo '#!/usr/bin/env bash'
    # shellcheck disable=SC2016  # the generated snippet is data: ${SHARD:-} must not expand here
    [ "$2" = plain ] || printf '%s\n' '# SHARD=<name> runs one section; unset runs all.' 'shard() { [ -z "${SHARD:-}" ]; }'
    i=0; while [ $i -lt 305 ]; do echo "echo case$i"; i=$((i + 1)); done
  } > "$W/$1/scripts/tests/big.test.sh"; }
bigtest blk-shell-bad plain
bigtest blk-shell-ok guarded
mkdir -p "$W/blk-small/scripts/tests" && printf '#!/usr/bin/env bash\necho small\n' > "$W/blk-small/scripts/tests/small.test.sh"
# shellcheck disable=SC2016  # the AGENTS.md text is data: backticks must not expand
mkrepo blk-go-bad AGENTS.md '# Agents\n\n- Build and test: `go test ./...`. Lint: `go vet ./...`.\n' go.mod 'module example.com/x\n\ngo 1.25\n'
# shellcheck disable=SC2016  # the AGENTS.md text is data: backticks must not expand
mkrepo blk-go-ok AGENTS.md '# Agents\n\n- Build and test: `go test ./...`. One test alone: `go test -run '"'"'^TestFoo$'"'"' ./pkg/`.\n' go.mod 'module example.com/x\n\ngo 1.25\n'
# shellcheck disable=SC2016  # the AGENTS.md text is data: backticks must not expand
mkrepo blk-web templates/web/AGENTS.md '# Web\n\nRun `npm test`; one file: `vitest run <file>`, one spec: `playwright test <file> -g <name>`.\n'
mkdir -p "$W/yggdrasil/helheim-go/templates/api" "$W/yggdrasil/midgard-react/templates/web"
# shellcheck disable=SC2016  # the AGENTS.md text is data: backticks must not expand
printf '%s\n' '# API template' '' '- Build, test, lint: `go test -race ./...`, `go vet ./...`.' > "$W/yggdrasil/helheim-go/templates/api/AGENTS.md"
# shellcheck disable=SC2016  # the AGENTS.md text is data: backticks must not expand
printf '%s\n' '# Web template' '' '- Test: `npm test` (Vitest).' > "$W/yggdrasil/midgard-react/templates/web/AGENTS.md"
out="$(wcheck blocks blk-shell-bad)"; rc=$?
check "blocks, a 305-line shell suite with no selector: FAIL naming OU-WI-10 and the file, exit 1" \
  bash -c "[ \"\${1%% *}\" = FAIL ] && [ \$3 = 1 ] && grep -q 'OU-WI-10' <<<\"\$1\" && grep -q 'scripts/tests/big.test.sh' <<<\"\$1\"" _ "$out" x "$rc"
out="$(wcheck blocks blk-shell-ok)"; rc=$?
check "blocks, a 305-line shell suite with a shard() selector: PASS, exit 0" \
  bash -c "[ \"\${1%% *}\" = PASS ] && [ \$3 = 0 ]" _ "$out" x "$rc"
out="$(wcheck blocks blk-small)"
check "blocks, a small shell suite is its own block: PASS" [ "${out%% *}" = PASS ]
out="$(wcheck blocks blk-go-bad)"
check "blocks, AGENTS.md documents go test but never -run: FAIL naming OU-WI-10 and AGENTS.md" \
  bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'OU-WI-10' <<<\"\$1\" && grep -q 'AGENTS.md' <<<\"\$1\" && grep -q -- '-run' <<<\"\$1\"" _ "$out"
out="$(wcheck blocks blk-go-ok)"
check "blocks, AGENTS.md documents go test -run: PASS" [ "${out%% *}" = PASS ]
out="$(wcheck blocks blk-web)"
check "blocks, a Vitest/Playwright doc has native filters: PASS" [ "${out%% *}" = PASS ]
out="$(wcheck blocks helheim-go)"
check "blocks, a realm template documenting go test without -run: FAIL naming the template" \
  bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'templates/api/AGENTS.md' <<<\"\$1\"" _ "$out"
out="$(wcheck blocks midgard-react)"
check "blocks, a realm web template (Vitest): PASS" [ "${out%% *}" = PASS ]
out="$(wcheck blocks blk-absent)"
check "blocks, no clone: FAIL, no local clone" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'no local clone' <<<\"\$1\"" _ "$out"
check "blocks, not in the default checks" bash -c "! sed -n 's/.*checks=(\\(settings.*\\))\$/\\1/p' '$HERE/../check-repos.sh' | grep -qw blocks"

fi

if shard sync; then
# sync (OU-WI-11): an umbrella has `make sync` and the same scripts/sync-submodules.sh as Ouroboric's.
SW="$T/sync-root"; mkdir -p "$SW"
scr() { mkdir -p "$SW/$1/scripts"; cp "$HERE/../sync-submodules.sh" "$SW/$1/scripts/sync-submodules.sh"; }
mks() { mkdir -p "$SW/$1"; printf '%b' "$2" >"$SW/$1/Makefile"; }
scheck() { CHECK_REPOS_ROOT="$SW" "$HERE/../check-repos.sh" --check sync "$@"; }
SYNC_MK='.PHONY: help sync\nhelp:\n\t@echo help\nsync:\n\t@scripts/sync-submodules.sh\n'
mks ouroboric "$SYNC_MK"; scr ouroboric
mks yggdrasil "$SYNC_MK"; scr yggdrasil
mks asgard '.PHONY: help\nhelp:\n\t@echo help\n'; scr asgard
mks plain '.PHONY: help\nhelp:\n\t@echo help\n'
mks gm-nosync '.PHONY: help\nhelp:\n\t@echo help\n'; printf '[submodule "x"]\n\tpath = x\n\turl = u\n' >"$SW/gm-nosync/.gitmodules"
mks yg2 "$SYNC_MK"; mkdir -p "$SW/yg2/scripts"; printf '#!/bin/sh\necho other\n' >"$SW/yg2/scripts/sync-submodules.sh"; printf '[submodule "x"]\n\tpath = x\n\turl = u\n' >"$SW/yg2/.gitmodules"
mks yg3 "$SYNC_MK"; printf '[submodule "x"]\n\tpath = x\n\turl = u\n' >"$SW/yg3/.gitmodules"
out="$(scheck ouroboric)"; rc=$?
check "sync, the umbrella with the target and the script: PASS, exit 0" bash -c '[ "${1%% *}" = PASS ] && [ "$2" -eq 0 ]' _ "$out" "$rc"
out="$(scheck yggdrasil)"
check "sync, yggdrasil with the target and the same script: PASS" [ "${out%% *}" = PASS ]
out="$(scheck asgard)"; rc=$?
check "sync, an umbrella with no sync target: FAIL naming OU-WI-11 and the target, exit 1" bash -c '[ "${1%% *}" = FAIL ] && grep -q "OU-WI-11" <<<"$1" && grep -q "no target sync" <<<"$1" && [ "$2" -eq 1 ]' _ "$out" "$rc"
out="$(scheck gm-nosync)"
check "sync, a repo with a .gitmodules is an umbrella even when not listed: FAIL" bash -c '[ "${1%% *}" = FAIL ] && grep -q "no target sync" <<<"$1"' _ "$out"
out="$(scheck plain)"
check "sync, a repo with no submodules is not an umbrella: PASS" bash -c '[ "${1%% *}" = PASS ] && grep -q "not an umbrella" <<<"$1"' _ "$out"
out="$(scheck yg2)"
check "sync, a script that is not Ouroboric's copy: FAIL naming the script" bash -c '[ "${1%% *}" = FAIL ] && grep -q "differs" <<<"$1" && grep -q "sync-submodules.sh" <<<"$1"' _ "$out"
out="$(scheck yg3)"
check "sync, the target without the script: FAIL naming the script" bash -c '[ "${1%% *}" = FAIL ] && grep -q "no scripts/sync-submodules.sh" <<<"$1"' _ "$out"
out="$(scheck sync-absent)"
check "sync, no clone: FAIL, no local clone" bash -c '[ "${1%% *}" = FAIL ] && grep -q "no local clone" <<<"$1"' _ "$out"
mks nomk-um ''; rm -f "$SW/nomk-um/Makefile"; printf '[submodule "x"]\n\tpath = x\n\turl = u\n' >"$SW/nomk-um/.gitmodules"
out="$(scheck nomk-um)"
check "sync, an umbrella with no Makefile: FAIL" bash -c '[ "${1%% *}" = FAIL ] && grep -q "no Makefile" <<<"$1"' _ "$out"
check "sync, not in the default checks" bash -c "! sed -n 's/.*checks=(\\(settings.*\\))\$/\\1/p' '$HERE/../check-repos.sh' | grep -qw sync"

fi

if shard images; then
# images (OU-WI-05): a workflow's job container image must not come from Docker Hub; a compose.yaml one is a note.
wfc() { printf 'name: ci\non: [push]\njobs:\n  build:\n    runs-on: ubuntu-latest\n%s    steps:\n      - run: make lint\n' "$1"; }
mkrepo img-hub "$WF/ci.yml" "$(wfc '    container:\n      image: docker.io/library/golang:1.26@sha256:aa\n')"
mkrepo img-bare "$WF/ci.yml" "$(wfc '    container:\n      image: golang:1.26\n')"
mkrepo img-lib "$WF/ci.yml" "$(wfc '    container:\n      image: library/golang:1.26\n')"
mkrepo img-str "$WF/ci.yml" "$(wfc '    container: golang:1.26\n')"
mkrepo img-ecr "$WF/ci.yml" "$(wfc '    container:\n      image: public.ecr.aws/docker/library/golang:1.26@sha256:aa\n')"
mkrepo img-ghcr "$WF/ci.yml" "$(wfc '    container:\n      image: ghcr.io/acme/tool:1\n')"
mkrepo img-fold "$WF/ci.yml" "$(wfc '    container:\n      image: >-\n        golang:1.26@sha256:aa\n')"
mkrepo img-fold-ok "$WF/ci.yml" "$(wfc '    container:\n      image: >-\n        public.ecr.aws/docker/library/golang:1.26@sha256:aa\n')"
mkrepo img-svc "$WF/ci.yml" "$(wfc '    services:\n      postgres:\n        image: postgres:18\n')"
mkrepo img-yaml "$WF/extra.yaml" "$(wfc '    container:\n      image: node:22\n')"
mkrepo img-compose compose.yaml 'services:\n  db:\n    image: docker.io/library/postgres:18@sha256:aa\n  s3:\n    image: chrislusf/seaweedfs:4\n  ok:\n    image: public.ecr.aws/docker/library/redis:8\n'
mkrepo img-tpl templates/api/.github/workflows/ci.yml "$(wfc '    container:\n      image: golang:1.26\n')" docs/x.md 'image: golang:1\n' Containerfile 'FROM golang:1.26\n' .devcontainer/devcontainer.json '{"image":"golang:1.26"}\n'
mkrepo img-none Makefile "$MK_OK"
mkrepo img-exc "$WF/ci.yml" "$(wfc '    container:\n      image: golang:1.26\n')"
mkdir -p "$W/ouroboric/standards/urd"
printf -- '- id: EX-T-1\n  rule: OU-WI-05\n  scope: ["img-exc"]\n  expires: 2999-01-01\n- id: EX-T-2\n  rule: OU-WI-05\n  scope: ["img-old"]\n  expires: 2020-01-01\n- id: EX-T-3\n  rule: OU-WI-01\n  scope: ["img-hub"]\n  expires: 2999-01-01\n' > "$W/ouroboric/standards/urd/exceptions.yaml"
mkrepo img-old "$WF/ci.yml" "$(wfc '    container:\n      image: golang:1.26\n')"
# shellcheck disable=SC2329  # run by name through check
isfail() { [ "${1%% *}" = FAIL ]; }
out="$(wcheck images img-hub)"; rc=$?
check "images, job container on docker.io: FAIL naming repo, file and line 7, exit 1" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'img-hub' <<<\"\$1\" && grep -q 'ci.yml:7' <<<\"\$1\" && grep -q 'OU-WI-05' <<<\"\$1\" && [ \"\$2\" = 1 ]" _ "$out" "$rc"
check "images, unqualified golang:1.26: FAIL" isfail "$(wcheck images img-bare)"
check "images, library/golang (no host): FAIL" isfail "$(wcheck images img-lib)"
out="$(wcheck images img-str)"
check "images, container: golang:1.26 as a string: FAIL line 6" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'ci.yml:6' <<<\"\$1\"" _ "$out"
out="$(wcheck images img-ecr)"; rc=$?
check "images, public.ecr.aws: PASS, exit 0" bash -c "[ \"\${1%% *}\" = PASS ] && [ \"\$2\" = 0 ]" _ "$out" "$rc"
check "images, ghcr.io: PASS" bash -c "[ \"\${1%% *}\" = PASS ]" _ "$(wcheck images img-ghcr)"
out="$(wcheck images img-fold)"
check "images, image: >-  with golang on the next line: FAIL naming line 8" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'ci.yml:8' <<<\"\$1\"" _ "$out"
check "images, image: >-  with public.ecr.aws on the next line: PASS" bash -c "[ \"\${1%% *}\" = PASS ]" _ "$(wcheck images img-fold-ok)"
check "images, a service image in a workflow is not a job container: PASS, with a NOTE" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q NOTE <<<\"\$1\"" _ "$(wcheck images img-svc)"
check "images, a .yaml workflow: FAIL naming extra.yaml" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'extra.yaml' <<<\"\$1\"" _ "$(wcheck images img-yaml)"
out="$(wcheck images img-compose)"; rc=$?
check "images, compose.yaml with docker.io and an unqualified image: PASS with NOTE lines 3 and 5, exit 0" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q 'NOTE' <<<\"\$1\" && grep -q 'compose.yaml:3' <<<\"\$1\" && grep -q 'compose.yaml:5' <<<\"\$1\" && ! grep -q 'compose.yaml:7' <<<\"\$1\" && [ \"\$2\" = 0 ]" _ "$out" "$rc"
check "images, templates, docs, Containerfile and devcontainer.json are not scanned: PASS" bash -c "[ \"\${1%% *}\" = PASS ] && ! grep -q NOTE <<<\"\$1\"" _ "$(wcheck images img-tpl)"
check "images, no workflows: PASS" bash -c "[ \"\${1%% *}\" = PASS ]" _ "$(wcheck images img-none)"
out="$(wcheck images img-exc)"; rc=$?
check "images, an unexpired OU-WI-05 exception for the repo: PASS naming EX-T-1, exit 0" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q 'EX-T-1' <<<\"\$1\" && [ \"\$2\" = 0 ]" _ "$out" "$rc"
check "images, an expired exception does not cover: FAIL" isfail "$(wcheck images img-old)"
check "images, an exception for another rule does not cover: FAIL" isfail "$(wcheck images img-hub)"
check "images, no clone: FAIL, no local clone" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'no local clone' <<<\"\$1\"" _ "$(wcheck images img-absent)"
check "images, not in the default checks" bash -c "! sed -n 's/.*checks=(\\(settings.*\\))\$/\\1/p' '$HERE/../check-repos.sh' | grep -qw images"

# fix round 1: only a job's container, Ouroboric's exceptions only, notes for what is not a failure or not readable.
# shellcheck disable=SC2329  # run by name through check
pass_() { [ "${1%% *}" = PASS ]; }
jobs() { printf 'name: ci\non: [push]\njobs:\n  build:\n    runs-on: ubuntu-latest\n%s' "$1"; }
mkrepo img-env "$WF/ci.yml" "$(jobs '    env:\n      container: podman\n    steps:\n      - run: make lint\n')"
mkrepo img-with "$WF/ci.yml" "$(jobs '    steps:\n      - uses: acme/x@v1\n        with:\n          container: golang:1.26\n          image: node:22\n')"
mkrepo img-matrix "$WF/ci.yml" "$(jobs '    strategy:\n      matrix:\n        container: [golang:1.26, node:22]\n    steps:\n      - run: make lint\n')"
mkrepo img-deep "$WF/ci.yml" "$(jobs '    container:\n      env:\n        image: release\n      image: public.ecr.aws/x/y:1\n    steps:\n      - run: make lint\n')"
mkrepo img-then-svc "$WF/ci.yml" "$(jobs '    container:\n      image: public.ecr.aws/x/y:1\n    services:\n      db:\n        image: postgres:18\n')"
# shellcheck disable=SC2016  # YAML text, not shell
mkrepo img-expr "$WF/ci.yml" "$(jobs '    container:\n      image: ${{ matrix.img }}\n')"
mkrepo img-quoted "$WF/ci.yml" "$(jobs '    container:\n      image: \"golang:1.26\"\n')"
mkrepo img-flow "$WF/ci.yml" "$(jobs '    container: { image: golang:1.26 }\n')"
mkrepo img-creds "$WF/ci.yml" "$(jobs '    container:\n      credentials:\n        username: u\n      image: golang:1.26\n')"
mkrepo img-index "$WF/ci.yml" "$(jobs '    container:\n      image: index.docker.io/library/golang:1\n')"
mkrepo img-reg1 "$WF/ci.yml" "$(jobs '    container:\n      image: registry-1.docker.io/library/golang:1\n')"
mkrepo img-upper "$WF/ci.yml" "$(jobs '    container:\n      image: DOCKER.IO/library/golang:1\n')"
mkrepo img-lit "$WF/ci.yml" "$(jobs '    container:\n      image: |\n        golang:1.26\n')"
mkrepo img-comment "$WF/ci.yml" "$(jobs '    # container: golang:1.26\n    steps:\n      - run: make lint\n')"
mkrepo img-crlf "$WF/ci.yml" "$(jobs '    container:\n      image: public.ecr.aws/x/y:1\n' | sed 's/$/\r/')"
mkrepo img-dstep "$WF/ci.yml" "$(jobs '    steps:\n      - uses: docker://docker.io/library/alpine:3\n      - uses: docker://ghcr.io/a/b:1\n')"
mkrepo img-localhost "$WF/ci.yml" "$(jobs '    container:\n      image: localhost:5000/x:1\n')"
# shellcheck disable=SC2016  # YAML text, not shell
mkrepo img-cexpr compose.yaml 'services:\n  a:\n    image: ${REG:-docker.io}/x:1\n'
check "images, env: container: podman under a job is not a container: PASS" pass_ "$(wcheck images img-env)"
check "images, a step with: container/image is not a container: PASS" pass_ "$(wcheck images img-with)"
check "images, matrix: container: is not a container: PASS" pass_ "$(wcheck images img-matrix)"
check "images, image: nested deeper than container's own key is not read: PASS" pass_ "$(wcheck images img-deep)"
out="$(wcheck images img-then-svc)"
check "images, container then services: the service image is a NOTE on line 10, not a FAIL" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q 'NOTE' <<<\"\$1\" && grep -q 'ci.yml:10' <<<\"\$1\" && grep -q 'service image' <<<\"\$1\"" _ "$out"
out="$(wcheck images img-expr)"
check "images, \${{ }} image: PASS with a NOTE that it is not checked" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q 'not checked' <<<\"\$1\"" _ "$out"
out="$(wcheck images img-cexpr)"
check "images, a compose \${VAR} image: PASS with a NOTE that it is not checked" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q 'not checked' <<<\"\$1\"" _ "$out"
check "images, quoted value: FAIL" isfail "$(wcheck images img-quoted)"
check "images, flow form container: { image: ... }: FAIL" isfail "$(wcheck images img-flow)"
check "images, credentials: before image: FAIL" isfail "$(wcheck images img-creds)"
check "images, index.docker.io: FAIL" isfail "$(wcheck images img-index)"
check "images, registry-1.docker.io: FAIL" isfail "$(wcheck images img-reg1)"
check "images, DOCKER.IO in capitals: FAIL" isfail "$(wcheck images img-upper)"
check "images, image: | with the name on the next line: FAIL" isfail "$(wcheck images img-lit)"
check "images, a commented container: line: PASS" pass_ "$(wcheck images img-comment)"
check "images, a CRLF workflow with public.ecr.aws: PASS" pass_ "$(wcheck images img-crlf)"
check "images, localhost:5000/x is a registry host: PASS" pass_ "$(wcheck images img-localhost)"
out="$(wcheck images img-dstep)"
check "images, uses: docker://docker.io/... is a NOTE, ghcr is not: PASS" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q 'NOTE' <<<\"\$1\" && grep -q 'ci.yml:7' <<<\"\$1\" && ! grep -q 'ci.yml:8' <<<\"\$1\"" _ "$out"
# exceptions: Ouroboric's file only; expires is the last day covered; the shape of an exception (OU-UR-01)
exc() { # <id> <scope text> <expires text>
  printf -- '- id: %s\n  rule: OU-WI-05\n  scope: %s\n  expires: %s\n' "$1" "$2" "$3"; }
TODAY="$(date +%F)"; YDAY="$(date -d yesterday +%F)"
hubwf="$(wfc '    container:\n      image: golang:1.26\n')"
for r in exc-star exc-block exc-today exc-yday exc-quoted exc-never exc-cmt exc-own exc-other; do mkrepo "$r" "$WF/ci.yml" "$hubwf"; done
{ exc EX-B $'\n    - exc-block' 2999-01-01; exc EX-C '["exc-today"]' "$TODAY"; exc EX-D '["exc-yday"]' "$YDAY"
  exc EX-E '["exc-quoted"]' '"2999-01-01"'; exc EX-F '["exc-never"]' never; exc EX-G '["zzz"]  # not exc-cmt yet' 2999-01-01
} > "$W/ouroboric/standards/urd/exceptions.yaml"
mkdir -p "$W/exc-own/standards/urd"; exc EX-OWN '["exc-own"]' 2999-01-01 > "$W/exc-own/standards/urd/exceptions.yaml"
check "images, a block-list scope covers: PASS naming EX-B" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q 'EX-B' <<<\"\$1\"" _ "$(wcheck images exc-block)"
check "images, expires today is covered (the last day): PASS" bash -c "[ \"\${1%% *}\" = PASS ]" _ "$(wcheck images exc-today)"
check "images, a quoted date covers: PASS" bash -c "[ \"\${1%% *}\" = PASS ]" _ "$(wcheck images exc-quoted)"
exc EX-A '["*"]' 2999-01-01 > "$W/ouroboric/standards/urd/exceptions.yaml"
check "images, scope * covers every repo: PASS naming the record" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q 'EX-A' <<<\"\$1\"" _ "$(wcheck images exc-other)"
{ exc EX-C '["exc-today"]' "$TODAY"; exc EX-D '["exc-yday"]' "$YDAY"; exc EX-F '["exc-never"]' never; exc EX-G '["zzz"]  # not exc-cmt yet' 2999-01-01
} > "$W/ouroboric/standards/urd/exceptions.yaml"
check "images, expires yesterday does not cover: FAIL" isfail "$(wcheck images exc-yday)"
check "images, expires: never does not cover: FAIL" isfail "$(wcheck images exc-never)"
check "images, a comment on the scope line is not a name: FAIL" isfail "$(wcheck images exc-cmt)"
check "images, the repo's own exceptions file cannot excuse an Ouroboric rule: FAIL" isfail "$(wcheck images exc-own)"
mkrepo img-note-svc "$WF/ci.yml" "$(jobs '    services:\n      db:\n        image: docker.io/library/postgres:18\n')"
check "images, a services: image from docker.io is a NOTE, never a FAIL, exit 0" bash -c "grep -q 'NOTE' <<<\"\$1\" && [ \"\${1%% *}\" = PASS ] && [ \"\$2\" = 0 ]" _ "$(wcheck images img-note-svc)" 0

# images with the mirror list (OU-WI-05, image mirror piece 4): a job container image must be a copy on the
# organisation's mirror, at the digest the list pins. The rule applies only when the list is given.
MIRROR_LIST="$T/ci-images.json"
cp "$HERE/../ci-images.json" "$MIRROR_LIST"
mimg() { CHECK_REPOS_MIRROR_LIST="$MIRROR_LIST" wcheck images "$@"; }
GOD='sha256:3b99e9aac875be108f84977411858dff8155b1ee26f154a4c025139f7b3353ff'
mkrepo img-m-ok "$WF/ci.yml" "$(wfc "    container:\n      image: ghcr.io/ouroboric-dev/mirror/golang:1.26.12-bookworm@$GOD\n")"
mkrepo img-m-ok-nodigest-tag "$WF/ci.yml" "$(wfc "    container:\n      image: ghcr.io/ouroboric-dev/mirror/golang@$GOD\n")"
mkrepo img-m-ecr "$WF/ci.yml" "$(wfc '    container:\n      image: public.ecr.aws/docker/library/golang:1.26@sha256:aa\n')"
mkrepo img-m-digest "$WF/ci.yml" "$(wfc '    container:\n      image: ghcr.io/ouroboric-dev/mirror/golang:1.26.12-bookworm@sha256:0000000000000000000000000000000000000000000000000000000000000000\n')"
mkrepo img-m-nodigest "$WF/ci.yml" "$(wfc '    container:\n      image: ghcr.io/ouroboric-dev/mirror/golang:1.26.12-bookworm\n')"
mkrepo img-m-name "$WF/ci.yml" "$(wfc "    container:\n      image: ghcr.io/ouroboric-dev/mirror/unknown@$GOD\n")"
mkrepo img-m-other "$WF/ci.yml" "$(wfc "    container:\n      image: ghcr.io/acme/tool:1@$GOD\n")"
mkrepo img-m-expr "$WF/ci.yml" "$(wfc '    container:\n      image: ${{ vars.IMG }}\n')"
out="$(mimg img-m-ok)"; rc=$?
check "images+list, a mirror image at the listed digest: PASS, exit 0" bash -c "[ \"\${1%% *}\" = PASS ] && [ \"\$2\" = 0 ]" _ "$out" "$rc"
check "images+list, a mirror image by digest alone: PASS" pass_ "$(mimg img-m-ok-nodigest-tag)"
out="$(mimg img-m-ecr)"; rc=$?
check "images+list, public.ecr.aws: FAIL naming the mirror and ci.yml, exit 1" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'mirror' <<<\"\$1\" && grep -q 'ci.yml:7' <<<\"\$1\" && [ \"\$2\" = 1 ]" _ "$out" "$rc"
out="$(mimg img-m-digest)"
check "images+list, a mirror image at another digest: FAIL naming the digest" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'digest' <<<\"\$1\" && grep -q 'ci.yml:7' <<<\"\$1\"" _ "$out"
check "images+list, a mirror image with no digest: FAIL" isfail "$(mimg img-m-nodigest)"
out="$(mimg img-m-name)"
check "images+list, a mirror name that is not on the list: FAIL naming the list" bash -c "[ \"\${1%% *}\" = FAIL ] && grep -q 'list' <<<\"\$1\"" _ "$out"
check "images+list, another organisation's ghcr.io image: FAIL" isfail "$(mimg img-m-other)"
check "images+list, an image given as an expression is a NOTE, not a FAIL" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q 'not checked' <<<\"\$1\"" _ "$(mimg img-m-expr)"
mkrepo img-m-exc "$WF/ci.yml" "$(wfc '    container:\n      image: public.ecr.aws/docker/library/golang:1.26@sha256:aa\n')"
printf -- '- id: EX-M-1\n  rule: OU-WI-05\n  scope: ["img-m-exc"]\n  expires: 2999-01-01\n' > "$W/ouroboric/standards/urd/exceptions.yaml"
out="$(mimg img-m-exc)"
check "images+list, an OU-WI-05 exception for the repo still covers: PASS naming EX-M-1" bash -c "[ \"\${1%% *}\" = PASS ] && grep -q 'EX-M-1' <<<\"\$1\"" _ "$out"
check "images+list, a job image on Docker Hub: FAIL" isfail "$(mimg img-hub)"
check "images+list, a missing list file: the rule is off, public.ecr.aws: PASS" pass_ "$(CHECK_REPOS_MIRROR_LIST="$T/none.json" wcheck images img-m-ecr)"
check "images+list, an unreadable list: FAIL, never PASS" isfail "$(printf 'not json' >"$T/bad.json"; CHECK_REPOS_MIRROR_LIST="$T/bad.json" wcheck images img-m-ok)"

fi

if [ -n "${SHARD:-}" ] && [ "$SHARD_MATCHED" -eq 0 ]; then echo "FAIL SHARD=$SHARD matches no section of this test"; fail=1; fi
exit $fail
