#!/usr/bin/env bash

# Create directory boundaries without ever following a symlink below HOME.
stow_keep_real() {
  local path=$1 component
  shift
  for component in "$@"; do
    path+=/$component
    if [[ -L $path || ( -e $path && ! -d $path ) ]]; then
      printf 'Expected a real directory at %s. Move or back up the affected path before retrying.\n' "$path" >&2
      return 1
    fi
    [[ -d $path ]] || mkdir -m 700 -- "$path" || return 1
  done
}

# Simulate and apply Stow links without reading local .stowrc settings.
# Args: $1 — Stow directory; $2 — full (default) or remote profile.
stow_configs() (
  set -euo pipefail
  local dir=$1 profile=${2:-full} target=$HOME scratch group scope folding paths extra path mode action
  local seen=' ' line=0 segment='\.?[a-zA-Z0-9_-][a-zA-Z0-9._-]*'
  local relative="($segment)(/($segment))*"
  local -a folded=() unfurled=() keep_real=() components
  [[ $profile == full || $profile == remote ]] || {
    printf 'Invalid Stow profile: %s\n' "$profile" >&2
    return 1
  }

  while read -r group scope folding paths extra || [[ -n $group ]]; do
    line=$((line + 1))
    [[ -z $group || $group == \#* ]] && continue
    if [[ ! $group =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ || ! -d $dir/$group || $seen == *" $group "* ||
          ( $scope != full && $scope != both ) || ( $folding != fold && $folding != no-fold ) || -n $extra ]]; then
      printf 'Invalid Stow manifest row: %s/packages.list:%s\n' "$dir" "$line" >&2
      return 1
    fi
    seen+="$group "
    if [[ -n $paths && ! $paths =~ ^$relative(,$relative)*$ ]]; then
      printf 'Invalid keep-real paths: %s/packages.list:%s\n' "$dir" "$line" >&2
      return 1
    fi
    [[ $profile == full || $scope == both ]] || continue
    if [[ $folding == fold ]]; then
      folded+=("$group")
    else
      unfurled+=("$group")
    fi
    if [[ -n $paths ]]; then
      IFS=, read -ra components <<< "$paths"
      keep_real+=("${components[@]}")
    fi
  done < "$dir/packages.list"

  if [[ -z ${folded[0]:-}${unfurled[0]:-} ]]; then
    printf 'No Stow packages selected in %s/packages.list\n' "$dir" >&2
    return 1
  fi
  command -v stow >/dev/null || {
    printf 'GNU Stow is required\n' >&2
    return 1
  }

  # Stow folds only where a directory doesn't already exist.
  for path in ${keep_real[@]+"${keep_real[@]}"}; do
    IFS=/ read -ra components <<< "$path"
    stow_keep_real "$target" "${components[@]}" || return 1
  done

  # Isolate Stow's working directory and home from .stowrc.
  scratch=$(mktemp -d)
  # mktemp can return a relative path when TMPDIR is relative.
  [[ $scratch == /* ]] || scratch=$PWD/$scratch
  # Emulators such as Rosetta can populate the temporary HOME with caches.
  trap 'rm -rf -- "${scratch:?}"' EXIT
  cd -- "$scratch"
  export HOME=$scratch

  # Preflight both folding modes before applying either.
  local -a args
  for action in simulate apply; do
    for mode in fold no-fold; do
      args=(--dir "$dir" --target "$target")
      [[ $action != simulate ]] || args=(--simulate "${args[@]}")
      if [[ $mode == fold ]]; then
        [[ -n ${folded[0]:-} ]] || continue
        args+=(--stow "${folded[@]}")
      else
        [[ -n ${unfurled[0]:-} ]] || continue
        args+=(--no-folding --stow "${unfurled[@]}")
      fi
      if ! stow "${args[@]}"; then
        printf 'Stow %s failed. Move or back up the affected paths before retrying.\n' "$action" >&2
        return 1
      fi
    done
  done
)
