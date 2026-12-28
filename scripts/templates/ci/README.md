# The base CI

`add-ci.sh` writes the base CI into a repo: `.pre-commit-config.yaml`, `.github/workflows/lint.yml` (the
required check `lint`) and the files that some pieces ship. The config is built from pieces, one per tool.
Every hook revision is pinned to a release tag.

## The pieces

| Piece | Hook | Ships |
| --- | --- | --- |
| `gitleaks` | gitleaks, plus `gitleaks-history` (manual stage, the whole history) | |
| `reuse` | reuse-tool, `reuse lint` | |
| `markdown` | markdownlint-cli2. The config bends four rules: MD025 lets front matter `title:` and an H1 coexist; MD010 ignores code blocks, because gofmt requires tabs and the plan tools copy plan code verbatim; MD033 allows `<picture>`, `<source>` and `<img>`, because the docs standard prescribes `<picture>` for themed images and the org profile opens with `<img>`; MD041 is off, because journal entries, PR templates, Claude skill files and the org profile banner open without an H1 on purpose, and the docs standard's front matter rule already checks every other doc's title | `.markdownlint.yaml` |
| `shell` | shellcheck-py. The config sets `external-sources=true`, because the hook passes no `-x`: without it, SC1091 fires on every sourced file that isn't among the hook's inputs, even with `source-path` directives. It makes shellcheck follow and check sourced files, which is stricter | `.shellcheckrc` |
| `actions` | actionlint | |
| `yaml` | yamllint | `.yamllint.yaml` |
| `standards` | `check-standards` from ouroboric at `v0.1.0`, with `--root ouroboric-dev/ouroboric`: checks the repo against the standards of its chain (it fetches the public repos of the tree from GitHub) | |
| `layers` | `check-layers` from gungnir, with `--parent` and the layer above the repo ([below](#the-layer-above)) | |

`gitleaks` is always first, even when nobody lists it.

`standards` runs on every `pre-commit run` and fetches the tree, so it takes 10 to 20 seconds and exits 2
offline. For a quick or offline local run, skip it: `SKIP=check-standards pre-commit run ...`.

`standards` is not in the org config's default list until `new-repo.sh` scaffolds an `AGENTS.md` with its
`## Standards` chain (backlog B-402). Until then, add it to a repo with `add-ci.sh --add standards`.

## The layer above

A repo can stand under another one, its parent, whose rules bind it. Two files say so, and the hook `check-layers` holds
them together: `.ygg/guardrails/hierarchy.yaml` names the parent, and the hook's `args` name it too, so that a change to
one of them alone fails.

- `new-repo.sh` writes both for a repo with a parent: that of `--parent <owner>/<repo>`, else the `parent` of the org
  config. Then it prints the line that the parent's own `hierarchy.yaml` must hold under `children:`. The new repo's
  `lint` fails until that line is there.
- The config's `parent` is the company. For a repo that stands under another layer, name that layer, such as
  `--parent ouroboric-dev/yggdrasil` for a part of the factory.
- With no parent it writes neither, and says that the repo is under no layer: no rule from above binds it.
- A private repo does not take the config's `parent`, because the parent would have to list it, and that list may be
  public. Give `--parent` when the name may stand there; the script then warns.
- `add-ci.sh --parent <owner>/<repo>` adds the piece `layers` and puts the name in it, with `--add` too. It does not
  write `hierarchy.yaml`: in an existing repo, write that file as well.

`check-layers` fetches the layers above, so it needs the network. For an offline run, skip it:
`SKIP=check-layers pre-commit run ...`.

## Choosing pieces

The org config's `ci` list names the pieces. `--ci <piece>,...` replaces that list for one run. A repeated
name is kept once, in first-seen order. An empty item (`reuse,,markdown`) or an unknown piece exits 2 and
writes nothing.

## The piece format

A piece is one file in `pieces/`. `add-ci.sh` enforces these rules and names the piece and the rule that fails:

- The file is `<name>.yaml`, and the name matches `^[a-z0-9-]+$`.
- It has exactly one line matching `^  - repo: https://`.
- It has exactly one line matching `^    rev:` followed by one space, whose value matches
  `^v?[0-9]+(\.[0-9]+)+([.-][0-9A-Za-z]+)*$` (a release tag, never a branch).
- It has a line matching `^    hooks:`.
- It has no tabs.
- Only the piece `layers` holds the mark `@PARENT@`, and exactly once. `add-ci.sh` puts the value of `--parent` there, and
  refuses the piece without it.

Each line is indented as it will be under `repos:`, because `add-ci.sh` appends the files in order.

A piece may have a `<name>.files/` folder. Its files are copied into the repo at the same relative paths.
Two pieces must not ship the same path.

`add-ci.sh --add <piece>[,<piece>] <dir>` adds pieces to a repo that already has a `.pre-commit-config.yaml`. It
appends the pieces and copies their files, and touches nothing else. It exits 2 and writes nothing when the
config is missing, when a piece's repo is already in it, or when a piece file would overwrite a file. It does
not combine with `--upgrade` or `--ci`.

Realms will ship their own pieces in this format later (the repo-bootstrap proposal, future work item 3).

## Existing repos

`add-ci.sh --upgrade` also works on a repo whose `.pre-commit-config.yaml` is the old gitleaks-only scaffold
(`upgrade/gitleaks-only.yaml`). It replaces that file, and adds `lint.yml` and the piece files. If the config
differs by even one byte, it exits 2 and writes nothing; every other target must still not exist.

The rollout to an existing repo, one `base-ci` branch per repo:

1. An agent clones the repo fresh into `rollout/<repo>`, beside the `ouroboric` checkout, and cuts `base-ci`
   from `origin/main`. It runs `add-ci.sh --upgrade`, then fixes what the hooks flag, formatting only, until
   both `pre-commit run --all-files` and `pre-commit run --hook-stage manual gitleaks-history --all-files` (the
   whole history) pass. `md-same-text.sh origin/main HEAD` proves each Markdown fix keeps the text, the code
   blocks and the links, and turns no rule off with a `markdownlint-disable` comment.
2. The founder runs `GH_TOKEN=... rollout-ci.sh --org <org> push <repo>...`. It pushes `base-ci`, because the
   pr-bot can't push `.github/workflows/`, and opens the PR as the pr-bot, or prints the one already open. It
   records each push in the clone's `refs/rollout-ci/base-ci`. After a rebase, the same command updates the
   branch, with `--force-with-lease` on that record. If `base-ci` moved on GitHub since the last push (a
   person's commit, a review suggestion, "Update branch"), push refuses that repo and prints both SHAs. The
   agent folds the move into the local branch and acknowledges it with
   `git update-ref refs/rollout-ci/base-ci <GitHub's SHA>`; then the founder runs push again. Once `main` holds
   `lint.yml`, push leaves the repo alone and says to run protect.
3. After the merge, the founder runs `rollout-ci.sh --org <org> protect <repo>...`. It runs `setup-repo.sh`, so
   `lint` becomes required, only on a repo whose `main` holds `lint.yml`, and names the others.

A repo that needs an exclusion keeps it in its own file, never in the shared copies, with a comment that gives
the reason. Only files that aren't docs or config people read are excluded, such as test inputs read by code,
or the pieces, which are fragments rather than YAML documents. Nothing is excluded from gitleaks or reuse.

- markdownlint: `.markdownlint-cli2.yaml` holding only `ignores:`. The rules still come from
  `.markdownlint.yaml`.
- yamllint: `.yamllint`, holding `extends: .yamllint.yaml` and `ignore:`. yamllint reads it before
  `.yamllint.yaml`.

`scripts/tests/lint-config.test.sh` proves that both keep the shared rules.

## Bumping a pin

Change the `rev` in a reviewed pull request. The release must be at least two weeks old. For `lint.yml`, the
action SHAs and `pre-commit==...` follow the same rule. Run `bash scripts/tests/add-ci.test.sh` before the
pull request, because it runs every hook for real.

An org whose Actions policy allows only listed actions (ouroboric-dev's does) must list all three of `lint.yml`'s
actions, `actions/checkout`, `actions/setup-python` and `actions/cache`, at the exact SHAs it pins. Otherwise `lint`
ends in `startup_failure` and never runs. So a bump of any action SHA also updates the org's allowlist. A
user's repo holds its own allowlist: run `setup-repo.sh` on each of them after the bump.
