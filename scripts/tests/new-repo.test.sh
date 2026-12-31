#!/usr/bin/env bash
# Tests for new-repo.sh against a fake GitHub API, local bare repos and a setup stub.   scripts/tests/new-repo.test.sh
# shellcheck disable=SC2329  # the case functions are called by check
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NEW="$HERE/../new-repo.sh"
T="$(mktemp -d)"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf -- "$T"' EXIT
fail=0
check() { local d="$1"; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; fail=1; fi; }
posts() { grep -c '"method": "POST"' "$T/log"; }
TOKEN=ghp_FAKE_new_repo_token
B="$T/git/ouroboric-dev"

mkdir -p "$B"
: > "$T/log"
FAKE_GIT_ROOT="$T/git" FAKE_USER=someone python3 -I "$HERE/fake-github.py" "$T/log" "$T/port" &
for _ in $(seq 50); do [ -s "$T/port" ] && break; sleep 0.1; done
CREATE_REPO_API="http://127.0.0.1:$(cat "$T/port")"
CREATE_REPO_GIT="file://$T/git"
export CREATE_REPO_API CREATE_REPO_GIT
export GIT_AUTHOR_NAME=Founder GIT_AUTHOR_EMAIL=founder@example.invalid GIT_COMMITTER_NAME=Founder GIT_COMMITTER_EMAIL=founder@example.invalid

# The setup stub logs "<repo> <commits on main> <bytes read from stdin>".
cat > "$T/setup" <<EOF
#!/usr/bin/env bash
repo="\${!#}"
echo "\$repo \$(git -C "$B/\$repo.git" rev-list --count main) \$(cat | wc -c)" >> "$T/setup.log"
EOF
chmod +x "$T/setup"
export NEW_REPO_SETUP="$T/setup"
: > "$T/setup.log"

FILES='.github/workflows/lint.yml
.github/workflows/task.yml
.markdownlint.yaml
.pre-commit-config.yaml
.ygg/guardrails/hierarchy.yaml
LICENSE
LICENSES/AGPL-3.0-only.txt
LICENSES/CC-BY-4.0.txt
README.md
REUSE.toml'
PRBOT='https://github.com/organizations/ouroboric-dev/settings/installations, ouroboric-pr-bot, Configure, Repository access.'

# in_layer GIT_DIR [PARENT]: the first commit names PARENT in the hierarchy file and in the hook; without PARENT, it has neither.
in_layer() {
  local config
  config="$(git -C "$1" show main:.pre-commit-config.yaml)" || return 1
  if [ $# = 1 ]; then
    [ -z "$(git -C "$1" ls-tree -r --name-only main .ygg)" ] && ! grep -q -e check-layers -e PARENT <<<"$config"
  else
    [ "$(git -C "$1" show main:.ygg/guardrails/hierarchy.yaml | grep -v '^#')" = "$(printf 'version: 1\nparent: https://github.com/%s.git' "$2")" ] &&
      [ "$(grep -A 1 -x '      - id: check-layers' <<<"$config" | tail -n 1)" = "        args: [--parent, $2]" ] && ! grep -q PARENT <<<"$config"
  fi
}
under() { # OWNER/REPO PARENT: what the script says about the layer above
  printf 'new-repo: %s is under %s, and its lint fails until %s lists it. Add this line under children: in .ygg/guardrails/hierarchy.yaml there (a submodule serves too):\n  - https://github.com/%s.git\n' \
    "${1#*/}" "$2" "$2" "$1"
}
WARNS='is private, and that line makes its name public'
NONE='is under no layer: no rule from above binds it, and no layer checks it'

GH_TOKEN=$TOKEN "$NEW" --org ouroboric-dev alpha "The alpha repo." beta "The beta repo." \
  <<<"typed input" > "$T/out" 2> "$T/err"; rc=$?
check "two new repos: exit 0" [ "$rc" = 0 ]
for r in alpha beta; do
  check "$r: main holds one commit" [ "$(git -C "$B/$r.git" rev-list --count main 2>/dev/null)" = 1 ]
  check "$r: the commit holds exactly the licences, the base CI, the hierarchy file and the README" \
    [ "$(git -C "$B/$r.git" ls-tree -r --name-only main 2>/dev/null)" = "$FILES" ]
  check "$r: the commit message is 'Licences and base CI'" \
    [ "$(git -C "$B/$r.git" log -1 --format=%s main 2>/dev/null)" = "Licences and base CI" ]
done
check "the README holds the repo's name and description" \
  [ "$(git -C "$B/alpha.git" show main:README.md 2>/dev/null)" = "$(printf '# alpha\n\nThe alpha repo.')" ]
check "setup runs once per repo, after its commit, with an empty stdin" \
  [ "$(cat "$T/setup.log")" = "$(printf 'alpha 1 0\nbeta 1 0')" ]
check "a new repo names its layer" in_layer "$B/alpha.git" ouroboric-dev/ouroboric
check "it prints the progress lines, the line for the layer above and the pr-bot message for each public repo" \
  [ "$(cat "$T/out")" = "$(for r in alpha beta; do
    printf 'new-repo: %s: created\nnew-repo: %s: first commit pushed\n' "$r" "$r"
    under "ouroboric-dev/$r" ouroboric-dev/ouroboric
    printf 'new-repo: %s: protected\nAdd %s to the pr-bot: %s\n' "$r" "$r" "$PRBOT"
  done)" ]
check "the token is never printed" bash -c "! grep -q '$TOKEN' '$T/out' '$T/err'"

GH_TOKEN=$TOKEN "$NEW" --org ouroboric-dev --private gamma "The gamma repo." </dev/null > "$T/out" 2> "$T/err"; rc=$?
check "--private: exit 0" [ "$rc" = 0 ]
check "--private creates a private repo" \
  [ "$(grep '"method": "POST"' "$T/log" | tail -1 | jq -r '.body|fromjson|.visibility')" = private ]
check "--private: the 'Never add' message" grep -qx 'Never add gamma to the pr-bot: agents must not see this repo.' "$T/out"
check "--private: setup runs after the commit" grep -qx 'gamma 1 0' "$T/setup.log"
check "a private repo gets no parent from the config" in_layer "$B/gamma.git"
check "and the script says that it is under no layer, with no warning" \
  bash -c "grep -qx 'new-repo: gamma $NONE' '$T/out' && ! grep -q '$WARNS' '$T/out'"
GH_TOKEN=$TOKEN "$NEW" --org ouroboric-dev --private --parent org/top theta "The theta repo." </dev/null > "$T/out" 2> "$T/err"; rc=$?
check "--private --parent: exit 0, and the repo is under a layer" bash -c "[ $rc = 0 ] && ! grep -q 'under no layer' '$T/out'"
check "the parent of the command line is in the hierarchy file and in the hook" in_layer "$B/theta.git" org/top
check "and the line for that layer is printed, with a warning that it may make the private name public" [ "$(sed -n 3,5p "$T/out")" = \
  "$(under ouroboric-dev/theta org/top; echo 'new-repo: warning: theta is private, and that line makes its name public if org/top is public. A check of org/top with --children fails until its git can read theta')" ]
GH_TOKEN=$TOKEN "$NEW" --org ouroboric-dev --ci reuse --parent org/top iota "The iota repo." </dev/null > "$T/out" 2> "$T/err"
check "--parent comes before the config's parent, and --ci does not drop the hook" in_layer "$B/iota.git" org/top
check "a public repo with a parent: no warning" bash -c "grep -q 'iota is under org/top' '$T/out' && ! grep -q '$WARNS' '$T/out'"

printf '{"org":"ouroboric-dev"}\n' > "$T/bad.json"
before="$(posts)"
GH_TOKEN=$TOKEN "$NEW" --org ouroboric-dev delta "D." taken "Exists already." > "$T/out" 2> "$T/err"; rc=$?
check "an existing repo: exit non-zero, nothing is created" bash -c "[ $rc != 0 ] && [ '$before' = $(posts) ]"
GH_TOKEN=$TOKEN "$NEW" --org ouroboric-dev --ci reuse,nope delta "D." >> "$T/out" 2>> "$T/err"; rc=$?
check "an unknown --ci piece: exit non-zero, nothing is created" bash -c "[ $rc != 0 ] && [ '$before' = $(posts) ]"
GH_TOKEN=$TOKEN "$NEW" --config "$T/bad.json" delta "D." >> "$T/out" 2>> "$T/err"; rc=$?
check "a bad config: exit non-zero, nothing is created" bash -c "[ $rc != 0 ] && [ '$before' = $(posts) ]"
env -u GH_TOKEN "$NEW" --org ouroboric-dev delta "D." >> "$T/out" 2>> "$T/err"; rc=$?
check "no GH_TOKEN: exit 2, nothing is created" bash -c "[ $rc = 2 ] && [ '$before' = $(posts) ]"
GH_TOKEN=$TOKEN "$NEW" --org ouroboric-dev --cl reuse widget "A widget." >> "$T/out" 2> "$T/err1"; rc=$?
check "an unknown option: exit 2, nothing is created" bash -c "[ $rc = 2 ] && [ '$before' = $(posts) ]"
check "an unknown option is named" grep -q 'unknown option: --cl' "$T/err1"
no_layer() { # ARGS...: a run that is refused with exit 2 before a repo is made, with a word about the parent
  GH_TOKEN=$TOKEN "$NEW" --org ouroboric-dev "$@" >> "$T/out" 2> "$T/err2" </dev/null
  [ $? = 2 ] && [ "$before" = "$(posts)" ] && grep -q parent "$T/err2" && ! grep -q 'unknown option' "$T/err2"
}
check "a parent of another form: exit 2, nothing is created" no_layer --parent org delta "D."
check "an empty parent: exit 2, nothing is created" no_layer --parent "" delta "D."
check "a repo that would be its own parent: exit 2, nothing is created" no_layer --parent Ouroboric-dev/Delta epsilon "E." delta "D."
check "--ci layers for a repo with no parent: exit 2, nothing is created" no_layer --private --ci layers delta "D."
check "a refused run prints no progress" [ ! -s "$T/out" ]
check "a refused run never prints the token" bash -c "! grep -q '$TOKEN' '$T/out' '$T/err'"

GH_TOKEN=$TOKEN CREATE_REPO_GIT="file://$T/nowhere" "$NEW" --org ouroboric-dev epsilon "The epsilon repo." \
  </dev/null > "$T/out" 2> "$T/err"; rc=$?
check "a failed push: exit non-zero" [ "$rc" != 0 ]
check "a failed push: setup never runs" bash -c "! grep -q epsilon '$T/setup.log'"
check "a failed push: stderr names the repo and says it is not protected" grep -qx \
  'new-repo: epsilon was created, but the push failed. It is not protected and agents must not get it yet. Delete it, or push a first commit and run setup-repo.sh.' "$T/err"
check "a failed push: stderr says that a first commit made by hand needs the layer too" grep -qxF \
  'new-repo: a first commit made by hand needs the layer above too: .ygg/guardrails/hierarchy.yaml with the parent ouroboric-dev/ouroboric, and add-ci.sh --parent ouroboric-dev/ouroboric' "$T/err"
check "a failed push: only the create is reported" [ "$(cat "$T/out")" = 'new-repo: epsilon: created' ]
check "a failed push never prints the token" bash -c "! grep -q '$TOKEN' '$T/out' '$T/err'"

printf '{"org":"ouroboric-dev","licence":"Apache-2.0","copyright":"Acme"}\n' > "$T/nolic.json"
printf '#!/bin/sh\nexit 1\n' > "$T/reuse-fails"
chmod +x "$T/reuse-fails"
before="$(posts)"
GH_TOKEN=$TOKEN ADD_LICENCES_REUSE="$T/reuse-fails" "$NEW" --config "$T/nolic.json" eta "The eta repo." \
  </dev/null > "$T/out" 2> "$T/err"; rc=$?
check "a failed licence download: exit non-zero" [ "$rc" != 0 ]
check "a failed licence download: nothing is created" [ "$before" = "$(posts)" ]
check "a failed licence download: stderr names the repo and the step" grep -q 'new-repo: eta: add-licences.sh failed' "$T/err"
check "a failed licence download: it never says was created" bash -c "! grep -q 'was created' '$T/err'"
check "a failed licence download: no progress" [ ! -s "$T/out" ]

printf '#!/bin/sh\nexit 7\n' > "$T/setup-fails"
chmod +x "$T/setup-fails"
GH_TOKEN=$TOKEN NEW_REPO_SETUP="$T/setup-fails" "$NEW" --org ouroboric-dev zeta "The zeta repo." \
  </dev/null > "$T/out" 2> "$T/err"; rc=$?
check "a failed setup: exit with its code" [ "$rc" = 7 ]
check "a failed setup: stderr says zeta is not protected" grep -qx \
  'new-repo: zeta was created, but setup-repo.sh failed. It is not protected and agents must not get it yet. Delete it, or push a first commit and run setup-repo.sh.' "$T/err"
check "a failed setup: it never says protected" bash -c "! grep -q protected '$T/out'"
check "a failed setup: the line for the layer above is printed" [ "$(tail -n 2 "$T/out")" = "$(under ouroboric-dev/zeta ouroboric-dev/ouroboric)" ]

# An operator's user config, end to end: the example, copied into local/ as an operator would.
O="$T/orgs"; mkdir -p "$O/local/someone"
cp "$HERE/../orgs/examples/LicenseRef-Proprietary.txt" "$O/local/someone/"
jq '.org = "someone" | .copyright = "Someone" | .licence_dir = "someone"' "$HERE/../orgs/examples/user.json" > "$O/local/someone.json"
printf '#!/bin/sh\necho "$@" >> "%s/user-setup.log"\n' "$T" > "$T/user-setup"
chmod +x "$T/user-setup"
GH_TOKEN=$TOKEN REPO_ORGS_DIR="$O" NEW_REPO_SETUP="$T/user-setup" "$NEW" --org someone --private mu "The mu repo." \
  </dev/null > "$T/out" 2> "$T/err"; rc=$?
U="$T/git/someone/mu.git"
check "a user config: exit 0" [ "$rc" = 0 ]
check "a user config: the repo is made on the user's account, private" \
  [ "$(grep '"method": "POST"' "$T/log" | tail -1 | jq -r '.path + " " + (.body|fromjson|.visibility)')" = '/user/repos private' ]
check "a user config: the commit holds the proprietary licence, the base CI and the README" \
  [ "$(git -C "$U" ls-tree -r --name-only main 2>/dev/null)" = "$(printf '%s\n' .github/workflows/lint.yml .github/workflows/task.yml .markdownlint.yaml \
    .pre-commit-config.yaml LICENSE LICENSES/LicenseRef-Proprietary.txt README.md REUSE.toml)" ]
check "a user config: REUSE.toml names the proprietary licence and the operator" \
  bash -c "git -C '$U' show main:REUSE.toml | grep -qx 'SPDX-License-Identifier = \"LicenseRef-Proprietary\"' &&
    git -C '$U' show main:REUSE.toml | grep -q 'SPDX-FileCopyrightText = \"[0-9]* Someone\"'"
check "a user config: setup runs on the user's repo" grep -qx -- "--config $O/local/someone.json mu" "$T/user-setup.log"
check "a user config: the message says agents can't reach it" grep -q "agents can't reach it" "$T/out"
GH_TOKEN=$TOKEN REPO_ORGS_DIR="$O" NEW_REPO_SETUP="$T/user-setup" "$NEW" --org someone nu "The nu repo." </dev/null > "$T/out" 2> "$T/err"
check "a config with no parent: a public repo has no layer" in_layer "$T/git/someone/nu.git"
check "and the script says so" grep -qx "new-repo: nu $NONE" "$T/out"

exit $fail
