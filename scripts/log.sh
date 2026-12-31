#!/usr/bin/env bash
# Shared installer logging. Use stderr so command output (e.g. --list) stays clean.
# Args: $1 — debug, info, success, warn, or error; $2... — message.
log() {
  local label color
  case $1 in
    debug)
      [[ ${DOTFILES_DEBUG:-} == 1 ]] || return 0
      label=DEBUG color=90
      ;;
    info) label=INFO color=36 ;;
    success) label=SUCCESS color=32 ;;
    warn) label=WARN color=33 ;;
    error) label=ERROR color=31 ;;
    *) printf 'dotfiles: unknown log level: %s\n' "$1" >&2; return 2 ;;
  esac
  shift

  if [[ -t 2 && ${TERM:-dumb} != dumb && -z ${NO_COLOR:-} ]]; then
    printf 'dotfiles [\033[%sm%s\033[0m] %s\n' "$color" "$label" "$*" >&2
  else
    printf 'dotfiles [%s] %s\n' "$label" "$*" >&2
  fi
}
