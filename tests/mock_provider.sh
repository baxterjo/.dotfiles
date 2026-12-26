#!/bin/bash
set -euo pipefail

# Identify which tool invoked the shared mock driver.
name=${0##*/}
if [[ $name == sudo && $1 != -v ]]; then exec "$@"; fi
# Log calls while preserving fixture-specific executable path prefixes.
path=${0#"$MOCK_ROOT"/}
if [[ $path == bin/* ]]; then path=$name; fi
{ printf '%s' "$path"; printf '|%s' "$@"; printf '\n'; } >> "$MOCK_LOG"
# Dispatch canned responses and simulate requested command failures.
case $name in
  uname) printf '%s\n' "$MOCK_OS" ;;
  sudo) [[ ${MOCK_SUDO_FAIL:-} != 1 ]] || exit 2 ;;
  apt-get)
    if [[ ${*: -1} == update && ${MOCK_APT_UPDATE_FAIL:-} == 1 ]]; then exit 2; fi
    if [[ $1 == install && ${MOCK_APT_INSTALL_FAIL:-} == 1 ]]; then exit 2; fi ;;
  dpkg-query)
    [[ ${MOCK_DPKG_FAIL:-} != 1 ]] || exit 2
    if [[ ${MOCK_APT_INSTALLED:-} == all || ${MOCK_APT_INSTALLED:-} == "${*: -1}" ]]; then
      printf 'install ok installed\n'
    else
      exit 1
    fi ;;
  apt-cache)
    [[ ${MOCK_APT_POLICY_FAIL:-} != "$2" ]] || exit 2
    if [[ ${MOCK_APT_MISS:-} == "$2" ]]; then
      printf '%s:\n  Installed: (none)\n  Candidate: (none)\n' "$2"
    else
      printf '%s:\n  Installed: (none)\n  Candidate: 1.2\n' "$2"
    fi ;;
  brew)
    case $1 in
      --version) printf 'Homebrew mock\n' ;;
      shellenv) printf 'export PATH=%q:$PATH\n' "${0%/*}" ;;
      list) printf '%s\n' "${MOCK_BREW_INSTALLED:-editor-brewish}" ;;
      formulae)
        [[ ${MOCK_CATALOG_FAIL:-} != 1 ]] || exit 2
        printf 'fallback-brewish\nnative-brew\n'
        if [[ $MOCK_OS == Darwin ]]; then printf 'fallback-brew\n'; fi
        if [[ ${MOCK_FORMULA_MISS:-} != editor-brew ]]; then printf 'editor-brew\n'; fi ;;
      casks) printf 'window-app\n' ;;
      install) [[ ${MOCK_BREW_FAIL:-} != "$3" ]] || exit 2 ;;
      *) exit 3 ;;
    esac ;;
  curl)
    # Return an installer that creates only a Brew shim.
    printf 'mkdir -p %q; ln -s %q %q\n' "$MOCK_ROOT/$MOCK_BOOTSTRAP_PREFIX/bin" \
      "$MOCK_ROOT/driver" "$MOCK_ROOT/$MOCK_BOOTSTRAP_PREFIX/bin/brew" ;;
  rustup-init)
    mkdir -p "$HOME/.cargo/bin"
    ln -s "$MOCK_ROOT/driver" "$HOME/.cargo/bin/rustup" ;;
  rustup)
    case $1 in
      which) printf '%s/stable/bin/rustc\n' "$MOCK_ROOT" ;;
      run)
        if [[ $3 == rustc && ${MOCK_STABLE_MISSING:-} == 1 ]]; then exit 2; fi
        if [[ $3 == cargo && $PATH != "$MOCK_ROOT/stable/bin:"* ]]; then exit 2; fi ;;
    esac ;;
  stow) [[ ${MOCK_STOW_FAIL:-} != 1 ]] || exit 2 ;;
  npm|defaults|nvram|ssh-keygen|ssh-add) ;;
  *) exit 3 ;;
esac
