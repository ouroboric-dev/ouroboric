#!/usr/bin/env bash
# shellcheck source-path=SCRIPTDIR
# Write the base CI into a folder: .pre-commit-config.yaml (the pieces, in order), .github/workflows/lint.yml
# and .github/workflows/task.yml, and the files that some pieces ship (such as .markdownlint.yaml). The pieces come from --ci, or else from the
# org config's "ci" list; gitleaks is always first. templates/ci/README.md has the piece format.
# If any target exists, a folder it goes in is not a folder, or any piece breaks the format, it exits 2
# and writes nothing. A piece without a final newline gets one.
# Run by new-repo.sh; the founder can also run it on any existing folder.
#   add-ci.sh (--org <name>|--config <path>) [--ci <piece>,...] [--parent <owner>/<repo>] [--upgrade] (--check | <dir>)
# --upgrade lets an existing .pre-commit-config.yaml be replaced, but only if it is byte for byte the old
# gitleaks-only scaffold (templates/ci/upgrade/gitleaks-only.yaml); any other target must still not exist.
# --add <piece>[,<piece>] appends the named pieces to the folder's existing .pre-commit-config.yaml and copies
# their files; it writes nothing else, and gitleaks is not added. It exits 2 and writes nothing when the config is
# missing, when a piece's repo URL is already in it, or when a piece file would overwrite a file. It does not
# combine with --upgrade or --ci.
# --parent <owner>/<repo> adds the piece layers, with --add too: the hook check-layers, with that name in place of the
# piece's one mark @PARENT@. It names the layer above the repo, which is always on github.com. The piece without
# --parent is refused, and so is a mark in another piece. The org config's "parent" is for new-repo.sh alone. The hook
# passes only in a repo whose .ygg/guardrails/hierarchy.yaml names the same parent: this script does not write that file.
# --check validates the pieces and writes nothing. ADD_CI_PIECES replaces the pieces folder.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
die() { echo "add-ci: $*" >&2; exit 2; }
# shellcheck source=repo-config.sh
. "$HERE/repo-config.sh"

usage='usage: add-ci.sh (--org <name>|--config <path>) [--ci <piece>,...] [--parent <owner>/<repo>] [--upgrade] (--check | <dir>)
       add-ci.sh (--org <name>|--config <path>) --add <piece>[,<piece>] [--parent <owner>/<repo>] (--check | <dir>)'
repo_config_args "$@"
repo_config_load
ci='' have_ci='' check='' upgrade='' add='' dir='' parent=''
set -- "${RC_REST[@]}"
while [ $# -gt 0 ]; do
  case "$1" in
    --ci) [ $# -ge 2 ] && [ -n "$2" ] || die "--ci needs a value"; ci="$2"; have_ci=1; shift ;;
    --add) [ $# -ge 2 ] && [ -n "$2" ] || die "--add needs a value"; ci="$2"; add=1; shift ;;
    --parent)
      repo_is_parent "${2:-}" || die "--parent needs OWNER/NAME of a repo on github.com, not '${2:-}'"
      parent="$2"; shift ;;
    --check) check=1 ;;
    --upgrade) upgrade=1 ;;
    -*) die "$usage" ;;
    *) [ -z "$dir" ] || die "$usage"; dir="$1" ;;
  esac
  shift
done
[ -z "$add" ] || [ -z "$upgrade$have_ci" ] || die "--add does not combine with --upgrade or --ci"
if [ -n "$check" ]; then
  [ -z "$dir" ] || die "$usage"
else
  [ -n "$dir" ] || die "$usage"
  [ -d "$dir" ] || die "$dir: no such folder"
fi
[ -n "$have_ci" ] || [ -n "$add" ] || ci="$RC_CI"
[ -z "$parent" ] || ci="${ci:+$ci,}layers"
pieces_dir="${ADD_CI_PIECES:-$HERE/templates/ci/pieces}"

# The list: gitleaks first, then --ci in order, each name once. An empty item is an error.
names=(gitleaks)
[ -z "$add" ] || names=()
if [ -n "$ci" ]; then
  # A trailing comma would vanish in read -a, so add a sentinel.
  IFS=, read -r -a items <<< "$ci,x"
  unset 'items[${#items[@]}-1]'
  for item in "${items[@]}"; do
    [ -n "$item" ] || die "--ci has an empty item: $ci"
    [[ "$item" =~ ^[a-z0-9-]+$ ]] || die "$item: a piece name is lower-case letters, digits and hyphens"
    dup=''
    for n in "${names[@]+"${names[@]}"}"; do [ "$n" != "$item" ] || dup=1; done
    [ -n "$dup" ] || names+=("$item")
  done
fi

# Check each piece against the format.
rev_re='^v?[0-9]+(\.[0-9]+)+([.-][0-9A-Za-z]+)*$'
for n in "${names[@]}"; do
  f="$pieces_dir/$n.yaml"
  [ -f "$f" ] || die "$n: no such piece ($f)"
  [ "$(grep -c '^  - repo: https://' "$f")" = 1 ] || die "$n: it needs exactly one line starting '  - repo: https://'"
  [ "$(grep -c '^    rev: ' "$f")" = 1 ] || die "$n: it needs exactly one line starting '    rev: '"
  rev="$(grep '^    rev: ' "$f")"; rev="${rev#    rev: }"
  [[ "$rev" =~ $rev_re ]] || die "$n: rev must be a release tag such as v1.2.3, not '$rev'"
  grep -q '^    hooks:' "$f" || die "$n: it needs a line starting '    hooks:'"
  ! grep -q $'\t' "$f" || die "$n: it must not contain tabs"
  marks="$(grep -oF '@PARENT@' "$f" | grep -c . || true)"
  if [ "$n" = layers ]; then
    [ "$marks" = 1 ] || die "$n: it needs the mark @PARENT@ exactly once"
    [ -n "$parent" ] || die "$n: it needs --parent OWNER/NAME, the layer above the repo"
  else
    [ "$marks" = 0 ] || die "$n: only the piece layers may hold the mark @PARENT@"
  fi
done

# write NAME: the piece's lines, with the parent in place of its mark. A piece's last line may lack its newline; add one,
# so the next piece starts on its own line.
write() {
  {
    cat -- "$pieces_dir/$1.yaml"
    [ -z "$(tail -c 1 -- "$pieces_dir/$1.yaml")" ] || echo
  } | sed "s|@PARENT@|$parent|"
}

# The files that pieces ship; two pieces must not ship the same path.
extra=() src=()
for n in "${names[@]}"; do
  [ -d "$pieces_dir/$n.files" ] || continue
  while IFS= read -r -d '' p; do
    rel="${p#"$pieces_dir/$n.files/"}"
    for e in "${extra[@]+"${extra[@]}"}"; do [ "$e" != "$rel" ] || die "$n: the file $rel is also shipped by another piece"; done
    extra+=("$rel") src+=("$p")
  done < <(find "$pieces_dir/$n.files" -type f -print0 | LC_ALL=C sort -z)
done
lint="$HERE/templates/ci/lint.yml"
[ -f "$lint" ] || die "$lint: no such template"
task="$HERE/templates/ci/task.yml"
[ -f "$task" ] || die "$task: no such template"
[ -z "$check" ] || exit 0

if [ -n "$add" ]; then
  cfg="$dir/.pre-commit-config.yaml"
  [ -f "$cfg" ] && [ ! -L "$cfg" ] || die "$cfg: no such file; nothing was written"
  for n in "${names[@]}"; do
    url="$(grep '^  - repo: https://' "$pieces_dir/$n.yaml")"
    ! grep -qxF -- "$url" "$cfg" || die "$n: ${url#  - repo: } is already in $cfg; nothing was written"
  done
  for f in "${extra[@]+"${extra[@]}"}"; do
    [ ! -e "$dir/$f" ] && [ ! -L "$dir/$f" ] || die "$dir/$f exists; nothing was written"
    p="$(dirname "$f")"
    while [ "$p" != . ]; do
      [ -d "$dir/$p" ] || { [ ! -e "$dir/$p" ] && [ ! -L "$dir/$p" ]; } || die "$dir/$p is not a folder; nothing was written"
      p="$(dirname "$p")"
    done
  done
  # The config may lack its final newline; add one, so the first piece starts on its own line.
  nl=''
  [ -z "$(tail -c 1 -- "$cfg")" ] || nl=1
  {
    [ -z "$nl" ] || echo
    for n in "${names[@]}"; do write "$n"; done
  } >> "$cfg"
  for i in "${!extra[@]}"; do
    mkdir -p "$(dirname "$dir/${extra[$i]}")"
    cp -- "${src[$i]}" "$dir/${extra[$i]}"
  done
  exit 0
fi

# Check every target, and every folder it goes in, before writing any.
targets=(.pre-commit-config.yaml .github/workflows/lint.yml .github/workflows/task.yml "${extra[@]+"${extra[@]}"}")
known="$HERE/templates/ci/upgrade/gitleaks-only.yaml"
for f in "${targets[@]}"; do
  if [ -n "$upgrade" ] && [ "$f" = .pre-commit-config.yaml ] && [ -f "$dir/$f" ] && [ ! -L "$dir/$f" ]; then
    cmp -s -- "$known" "$dir/$f" || die "$dir/$f is not the known gitleaks-only file; nothing was written"
    continue
  fi
  [ ! -e "$dir/$f" ] && [ ! -L "$dir/$f" ] || die "$dir/$f exists; nothing was written"
  p="$(dirname "$f")"
  while [ "$p" != . ]; do
    [ -d "$dir/$p" ] || { [ ! -e "$dir/$p" ] && [ ! -L "$dir/$p" ]; } || die "$dir/$p is not a folder; nothing was written"
    p="$(dirname "$p")"
  done
done

{
  echo "repos:"
  for n in "${names[@]}"; do write "$n"; done
} > "$dir/.pre-commit-config.yaml"
mkdir -p "$dir/.github/workflows"
cp -- "$lint" "$dir/.github/workflows/lint.yml"
cp -- "$task" "$dir/.github/workflows/task.yml"
for i in "${!extra[@]}"; do
  mkdir -p "$(dirname "$dir/${extra[$i]}")"
  cp -- "${src[$i]}" "$dir/${extra[$i]}"
done
