#!/usr/bin/env bash

# Simulate and apply Stow links without reading local .stowrc settings.
# Args: $1 — Stow directory; $2... — groups (defaults to all).
stow_configs() (
  set -euo pipefail
  local dir=$1 target=$HOME scratch group
  shift

  # Discover available groups when none were explicitly selected.
  local -a groups=("$@")
  if (( $# == 0 )); then
    for group in "$dir"/*/; do
      [[ -d $group ]] || continue
      group=${group%/}
      group=${group##*/}
      # Leave state in the retired GnuPG group untouched.
      [[ $group == gnupg ]] && continue
      groups+=("$group")
    done
  fi

  # Check the selection and tool before setting up the isolated environment.
  if [[ -z ${groups[0]:-} ]]; then
    printf 'No Stow groups in %s\n' "$dir" >&2
    return 1
  fi
  for group in "${groups[@]}"; do
    if [[ $group == -* ]]; then
      printf 'Invalid Stow group: %s\n' "$group" >&2
      return 1
    fi
  done
  command -v stow >/dev/null || {
    printf 'GNU Stow is required\n' >&2
    return 1
  }

  # Isolate Stow's working directory and home from .stowrc.
  scratch=$(mktemp -d)
  # mktemp can return a relative path when TMPDIR is relative.
  [[ $scratch == /* ]] || scratch=$PWD/$scratch
  # Emulators such as Rosetta can populate the temporary HOME with caches.
  trap 'rm -rf -- "${scratch:?}"' EXIT
  cd -- "$scratch"
  export HOME=$scratch

  # Keep directories in the real home unfurled and skip local state.
  local -a args=(--dir "$dir" --target "$target" --no-folding
    --ignore='^\.pi/agent/(auth\.json|sessions)(/.*)?$'
    --ignore='^\.ssh/(?!config\z)(?s:.+)')

  # Detect conflicts before changing any links.
  if ! stow --simulate "${args[@]}" --stow "${groups[@]}"; then
    printf 'Stow preflight failed. Move or back up the affected paths before retrying.\n' >&2
    return 1
  fi

  # Apply exactly the selection that passed preflight.
  if ! stow "${args[@]}" --stow "${groups[@]}"; then
    printf 'Stow failed. Review the error; move or back up any conflicting paths before retrying.\n' >&2
    return 1
  fi
)
