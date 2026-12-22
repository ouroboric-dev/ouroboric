#!/usr/bin/env bash
# Sourced: where the operator's settings live, and the work folder. Nothing is guessed: a work folder that no flag, no
# variable and no config.yaml names is a stop that says what to do (`ygg init`).
#   . "$(dirname "$0")/lib/ygg-home.sh"
#   ygg_home            prints $YGG_HOME, else $HOME/.ygg: the folder of config.yaml, models.yaml, factory.env, ...
#   ouroboric_home      prints $OUROBORIC_HOME, else $HOME/.ouroboric: the PR bot's key (pr-bot/)
#   ygg_folder [FLAG]   prints the work folder: FLAG when it is not empty, else $YGG_FOLDER, else `folder:` of
#                       $(ygg_home)/config.yaml
# Each returns 2 and says why on standard error when it cannot answer (callers: `dir="$(ygg_folder "$flag")" || exit 2`):
# a home that is set and not an absolute path (no fallback to $HOME: a folder named wrongly is not replaced by another),
# a work folder that is not an absolute path (a ~ is not expanded), or no work folder at all. The XDG variables are not read.

_ygg_home_of() { # VAR NAME: $VAR when set, else $HOME/NAME; absolute or an error
  local v="${!1:-}"
  if [ -n "$v" ]; then
    case "$v" in /*) printf '%s\n' "$v"; return 0 ;; esac
    echo "ygg: $1 is '$v', which is not an absolute path; set it to an absolute folder, or unset it to use ~/$2" >&2
    return 2
  fi
  case "${HOME:-}" in
    /*) printf '%s\n' "$HOME/$2" ;;
    *) echo "ygg: \$HOME is not an absolute path, so there is no ~/$2; set $1 to an absolute folder" >&2; return 2 ;;
  esac
}
ygg_home() { _ygg_home_of YGG_HOME .ygg; }
ouroboric_home() { _ygg_home_of OUROBORIC_HOME .ouroboric; }

# _ygg_yaml_folder FILE: the value of the top-level key `folder:` of a flat YAML file, unquoted (a quoted value may
# hold ` #` and `: `; an unquoted one ends at ` #`). Prints nothing when there is none.
_ygg_yaml_folder() {
  local line v
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      folder:*)
        v="${line#folder:}"
        v="${v#"${v%%[![:space:]]*}"}"
        case "$v" in
          \'*) v="${v#\'}"; v="$(printf '%s' "$v" | sed -e "s/''/\x01/g" -e "s/'.*//" -e "s/\x01/'/g")" ;;
          \"*) v="${v#\"}"; v="$(printf '%s' "$v" | sed -e 's/\\\\/\x01/g' -e 's/\\"/\x02/g' -e 's/".*//' -e 's/\x02/"/g' -e 's/\x01/\\/g')" ;;
          *) v="${v%% #*}"; v="${v%"${v##*[![:space:]]}"}" ;;
        esac
        printf '%s\n' "$v"
        return 0 ;;
    esac
  done <"$1"
}

ygg_folder() {
  local f="${1:-}" src="--folder" h cfg
  if [ -z "$f" ] && [ -n "${YGG_FOLDER:-}" ]; then f="$YGG_FOLDER" src="YGG_FOLDER"; fi
  if [ -z "$f" ]; then
    h="$(ygg_home)" || return 2
    cfg="$h/config.yaml"
    if [ -f "$cfg" ]; then f="$(_ygg_yaml_folder "$cfg")" src="folder: of $cfg"; fi
  fi
  if [ -z "$f" ]; then
    echo "ygg: no work folder is set. Run \`ygg init\` to choose one, or pass --folder DIR, or set YGG_FOLDER." >&2
    return 2
  fi
  case "$f" in
    /*) printf '%s\n' "$f" ;;
    *) echo "ygg: the work folder '$f' ($src) is not an absolute path (a ~ is not expanded)" >&2; return 2 ;;
  esac
}
