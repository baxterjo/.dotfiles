#!/usr/bin/env bash

# Isolate Stow from .stowrc settings (notably --adopt and --override). Both
# invocations use the same explicit target and complete set of packages.
stow_configs() (
  set -euo pipefail
  local dir=$1 target=$HOME scratch group
  shift
  local -a groups=("$@")
  if (( $# == 0 )); then
    for group in "$dir"/*/; do
      [[ -d $group ]] || continue
      group=${group%/}
      groups+=("${group##*/}")
    done
  fi
  if [[ -z ${groups[0]:-} ]]; then printf 'No Stow groups in %s\n' "$dir" >&2; return 1; fi
  for group in "${groups[@]}"; do
    if [[ $group == -* ]]; then printf 'Invalid Stow group: %s\n' "$group" >&2; return 1; fi
  done
  command -v stow >/dev/null || { printf 'GNU Stow is required\n' >&2; return 1; }
  scratch=$(mktemp -d)
  trap 'rmdir -- "$scratch"' EXIT
  cd -- "$scratch"
  export HOME=$scratch
  local -a args=(--dir "$dir" --target "$target" --no-folding
    --ignore='^\.pi/agent/(auth\.json|sessions)(/.*)?$')
  if ! stow --simulate "${args[@]}" --stow "${groups[@]}"; then
    printf 'Stow preflight failed. Move or back up the affected paths before retrying.\n' >&2
    return 1
  fi
  if ! stow "${args[@]}" --stow "${groups[@]}"; then
    printf 'Stow failed. Review the error; move or back up any conflicting paths before retrying.\n' >&2
    return 1
  fi
)
