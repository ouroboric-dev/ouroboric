#!/usr/bin/env bash
# Tests for mirror-bump.py.   scripts/tests/mirror-bump.test.sh
# Each repo is a throwaway git repo with a local bare `origin`, and `pr-open.sh` is a stub that logs its arguments, so
# no network and no credentials are used.
# shellcheck disable=SC2329  # the case functions are called by check
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S="$HERE/../mirror-bump.py"
T="$(mktemp -d)"
trap 'rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }

OLD=sha256:1111111111111111111111111111111111111111111111111111111111111111
NEW=sha256:2222222222222222222222222222222222222222222222222222222222222222
NODEOLD=sha256:3333333333333333333333333333333333333333333333333333333333333333
NODENEW=sha256:4444444444444444444444444444444444444444444444444444444444444444
M=ghcr.io/ouroboric-dev/mirror

cat >"$T/list.json" <<EOF
[
  {"name":"golang","source":"public.ecr.aws/docker/library/golang","tag":"1.27.1-bookworm","digest":"$NEW","mirror":"$M/golang"},
  {"name":"node","source":"public.ecr.aws/docker/library/node","digest":"$NODENEW","mirror":"$M/node"}
]
EOF

export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
git_() { git "$@"; }
# mkrepo NAME FILE TEXT: a clone whose main holds FILE, pushed to a bare origin
mkrepo() {
  local n="$1" f="$2" text="$3"
  git init -q --bare "$T/origin-$n.git"
  git init -q -b main "$T/$n"
  mkdir -p "$T/$n/$(dirname "$f")"
  printf '%b' "$text" >"$T/$n/$f"
  git_ -C "$T/$n" add "$f"
  git_ -C "$T/$n" commit -q -m init
  git -C "$T/$n" remote add origin "$T/origin-$n.git"
  git -C "$T/$n" push -q origin main 2>/dev/null
  git -C "$T/$n" fetch -q origin
}
job() { printf 'jobs:\n  test:\n    container:\n      image: >-\n        %s\n' "$1"; }
WF=.github/workflows/ci.yml

mkrepo go-old "$WF" "$(job "$M/golang:1.26.12-bookworm@$OLD")"
mkrepo go-new "$WF" "$(job "$M/golang:1.27.1-bookworm@$NEW")"
mkrepo node-old "$WF" "$(job "$M/node@$NODEOLD")"
mkrepo two "$WF" "jobs:\n  a:\n    container:\n      image: $M/golang:1.26.12-bookworm@$OLD\n  b:\n    container:\n      image: $M/golang:1.26.12-bookworm@$OLD\n"
mkrepo ecr "$WF" "$(job "public.ecr.aws/docker/library/golang:1.26.12-bookworm@$OLD")"
mkrepo unknown "$WF" "$(job "$M/unknown@$OLD")"
mkrepo taken "$WF" "$(job "$M/golang:1.26.12-bookworm@$OLD")"
git -C "$T/taken" branch b2
mkrepo second "$WF" "$(job "$M/golang:1.26.12-bookworm@$OLD")"

run() { python3 -I "$S" --list "$T/list.json" "$@"; }
branch_of() { git -C "$T/$1" branch --list 'ci-mirror-bump*' | tr -d ' *'; }
text_of() { cat "$T/$1/$WF"; }

# --- dry run: reports, changes nothing
out="$(run --dry-run "$T/go-old" 2>&1)"; rc=$?
check "dry run: exit 0" [ "$rc" = 0 ]
check "dry run: names the repo, file, line, old and new" bash -c "grep -q 'go-old' <<<\"\$1\" && grep -q '$WF:5' <<<\"\$1\" && grep -q '1.26.12-bookworm@$OLD' <<<\"\$1\" && grep -q '1.27.1-bookworm@$NEW' <<<\"\$1\"" _ "$out"
check "dry run: the file is unchanged" bash -c "grep -q '$OLD' '$T/go-old/$WF'"
check "dry run: no branch is made" [ -z "$(branch_of go-old)" ]

# --- prepare: a branch with one commit from origin/main
out="$(run --branch ci-mirror-bump-test "$T/go-old" 2>&1)"; rc=$?
check "prepare: exit 0" [ "$rc" = 0 ]
check "prepare: prints the push command for the branch" bash -c "grep -q 'git -C .*go-old push -u origin ci-mirror-bump-test' <<<\"\$1\"" _ "$out"
check "prepare: the branch has the new tag and digest" bash -c "git -C '$T/go-old' show ci-mirror-bump-test:$WF | grep -q '$M/golang:1.27.1-bookworm@$NEW'"
check "prepare: the old digest is gone from the branch" bash -c "! git -C '$T/go-old' show ci-mirror-bump-test:$WF | grep -q '$OLD'"
check "prepare: one commit on origin/main, touching only the workflow" bash -c "[ \"\$(git -C '$T/go-old' rev-list --count origin/main..ci-mirror-bump-test)\" = 1 ] && [ \"\$(git -C '$T/go-old' diff --name-only origin/main ci-mirror-bump-test)\" = '$WF' ]"
check "prepare: the checked-out branch is not switched" bash -c "[ \"\$(git -C '$T/go-old' branch --show-current)\" = main ]"
check "prepare: the working tree on main is untouched" bash -c "grep -q '$OLD' '$T/go-old/$WF'"

# --- up to date, a tag-less node entry, two lines in one file, other lines left alone
out="$(run "$T/go-new" 2>&1)"; rc=$?
check "up to date: exit 0, says so, makes no branch" bash -c "[ \"\$2\" = 0 ] && grep -q 'up to date' <<<\"\$1\" && [ -z \"\$(git -C '$T/go-new' branch --list 'ci-mirror-bump*')\" ]" _ "$out" "$rc"
run --branch b "$T/node-old" >/dev/null 2>&1
check "node, no tag in the list: the line is the name at the digest" bash -c "git -C '$T/node-old' show b:$WF | grep -qx '        $M/node@$NODENEW'"
run --branch b "$T/two" >/dev/null 2>&1
check "two job images in a file: both change" bash -c "[ \"\$(git -C '$T/two' show b:$WF | grep -c '@$NEW')\" = 2 ]"
out="$(run --branch b "$T/ecr" 2>&1)"
check "an ECR job image is not touched: up to date, no branch" bash -c "grep -q 'up to date' <<<\"\$1\" && [ -z \"\$(git -C '$T/ecr' branch --list b)\" ]" _ "$out"

# --- refusals change nothing, in any repo
out="$(run --branch b2 "$T/second" "$T/taken" 2>&1)"; rc=$?
check "a branch that exists in one repo: exit 2 naming the repo" bash -c "[ \"\$2\" = 2 ] && grep -q 'taken' <<<\"\$1\" && grep -q 'exists' <<<\"\$1\"" _ "$out" "$rc"
check "a refusal makes no branch in the other repo either" bash -c "[ -z \"\$(git -C '$T/second' branch --list b2)\" ]"
printf '\n# edit\n' >>"$T/second/$WF"
out="$(run --branch b4 "$T/second" 2>&1)"; rc=$?
check "an edited working tree is no obstacle and stays as it is: exit 0, the edit is kept" bash -c "[ \"\$2\" = 0 ] && tail -1 '$T/second/$WF' | grep -qx '# edit' && git -C '$T/second' show b4:$WF | grep -q '$NEW'" _ "$out" "$rc"
out="$(run --branch ci-mirror-bump-test "$T/go-old" 2>&1)"; rc=$?
check "a branch that already exists: exit 2" bash -c "[ \"\$2\" = 2 ] && grep -q 'exists' <<<\"\$1\"" _ "$out" "$rc"
out="$(run --branch b3 "$T/unknown" 2>&1)"; rc=$?
check "a mirror name that is not on the list: exit 2 naming it" bash -c "[ \"\$2\" = 2 ] && grep -q 'unknown' <<<\"\$1\"" _ "$out" "$rc"
printf '[{"name":"golang","source":"x","tag":"1","digest":"sha256:abc","mirror":"%s/golang"}]' "$M" >"$T/bad.json"
out="$(python3 -I "$S" --list "$T/bad.json" "$T/second" 2>&1)"; rc=$?
check "a list entry with a short digest: exit 2" [ "$rc" = 2 ]
printf '[{"name":"golang","source":"x","tag":"1","digest":"%s","mirror":"ghcr.io/other/golang"}]' "$NEW" >"$T/bad2.json"
out="$(python3 -I "$S" --list "$T/bad2.json" "$T/second" 2>&1)"; rc=$?
check "a list entry whose mirror is not the organisation's: exit 2" [ "$rc" = 2 ]
mkdir "$T/nogit"; out="$(run "$T/nogit" 2>&1)"; rc=$?
check "a folder that is not a git clone: exit 2" [ "$rc" = 2 ]
git init -q -b main "$T/noorigin"; git_ -C "$T/noorigin" commit -q --allow-empty -m x
out="$(run "$T/noorigin" 2>&1)"; rc=$?
check "a clone with no origin/main: exit 2" [ "$rc" = 2 ]
out="$(python3 -I "$S" --list "$T/list.json" 2>&1)"; rc=$?
check "no repo given: exit 2 with usage" bash -c "[ \"\$2\" = 2 ] && grep -qi 'usage' <<<\"\$1\"" _ "$out" "$rc"

# --- --open: the branch must be pushed; then pr-open.sh is called for the repo
cat >"$T/pr-open-stub" <<'STUB'
#!/usr/bin/env bash
echo "pr-open $*" >>"$FAKE_LOG"
echo "https://github.com/ouroboric-dev/$1/pull/1"
STUB
chmod +x "$T/pr-open-stub"
export FAKE_LOG="$T/log"; : >"$FAKE_LOG"
out="$(MIRROR_BUMP_PR_OPEN="$T/pr-open-stub" run --open --branch ci-mirror-bump-test "$T/go-old" 2>&1)"; rc=$?
check "open, branch not pushed: exit 2 saying to push it, no PR" bash -c "[ \"\$2\" = 2 ] && grep -qi 'push' <<<\"\$1\" && [ ! -s '$FAKE_LOG' ]" _ "$out" "$rc"
git -C "$T/go-old" push -q origin ci-mirror-bump-test 2>/dev/null
out="$(MIRROR_BUMP_PR_OPEN="$T/pr-open-stub" run --open --branch ci-mirror-bump-test "$T/go-old" 2>&1)"; rc=$?
check "open, branch pushed: exit 0 and prints the PR's URL" bash -c "[ \"\$2\" = 0 ] && grep -q 'github.com/ouroboric-dev/go-old/pull/1' <<<\"\$1\"" _ "$out" "$rc"
check "open: pr-open.sh gets the repo, base main, the head and a body file" bash -c "grep -q 'pr-open go-old .*--base main' '$FAKE_LOG' && grep -q -- '--head ci-mirror-bump-test' '$FAKE_LOG' && grep -q -- '--body-file' '$FAKE_LOG'"
check "open: the title names OU-WI-05 and the mirror" bash -c "grep -q 'OU-WI-05' '$FAKE_LOG' && grep -q 'mirror' '$FAKE_LOG'"

exit $fail
