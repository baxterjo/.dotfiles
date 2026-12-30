#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

# Resolve the checkout and load the installer helpers.
repo=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
# shellcheck source=scripts/manifest.sh
. "$repo/scripts/manifest.sh"
# shellcheck source=scripts/stow.sh
. "$repo/scripts/stow.sh"

# Diagnostics shared by all package providers.

fail() {
  printf 'dotfiles: %s\n' "$*" >&2
  exit 1
}

# Print the failing command with shell quoting and exit.
# Args: $1 — operation context; $2... — command and arguments.
command_failed() {
  local context=$1
  shift

  {
    printf 'dotfiles: %s: command failed:' "$context"
    printf ' %q' "$@"
    printf '\n'
  } >&2
  exit 1
}

# Run a command or exit with its operation context.
# Args: $1 — operation context; $2... — command and arguments.
run() {
  local context=$1
  shift
  "$@" || command_failed "$context" "$@"
}

# Format a manifest row as a package diagnostic label.
# Args: $1 — manifest row index.
row_context() {
  printf '%s [%s/%s]' "${manifest_key[$1]}" "${manifest_provider[$1]}" "${manifest_package[$1]}"
}

# Manifest selection and inventory listing.

# Test whether a row applies to the current platform and profile.
# Args: $1 — manifest row index.
matches() {
  local i=$1
  [[ ( ${manifest_platform[i]} == all || ${manifest_platform[i]} == "$platform" ) &&
     ( ${manifest_profile[i]} == both || ${manifest_profile[i]} == "$profile" ) ]]
}

# Detect the host platform and reject unsupported profile combinations.
check_platform() {
  local kernel tool
  kernel=$(uname -s) || command_failed platform uname -s
  case $kernel in
    Darwin)
      platform=macos
      [[ $profile == full ]] || fail 'remote requires apt Linux; use full setup on macOS'
      ;;
    Linux)
      platform=linux
      for tool in apt-get apt-cache dpkg-query; do
        command -v "$tool" >/dev/null || fail "Linux setup requires apt ($tool not found)"
      done
      ;;
    *) fail "unsupported platform: $kernel" ;;
  esac
}

# Print matching inventory rows without running any package managers.
list_rows() {
  local i
  printf 'Profile: %s (%s)\n' "$profile" "$platform"
  printf 'PHASE PLATFORM PROFILE KEY PROVIDER PACKAGE [ARGS]\n'

  for i in "${!manifest_line[@]}"; do
    matches "$i" || continue
    printf '%s %s %s %s %s %s%s\n' "${manifest_phase[i]}" "${manifest_platform[i]}" \
      "${manifest_profile[i]}" "${manifest_key[i]}" "${manifest_provider[i]}" "${manifest_package[i]}" \
      "${manifest_option[i]:+ ${manifest_option[i]}}"
  done
}

# APT: resolve candidates and install required sets.

# Track whether apt indexes were refreshed during installation.
apt_updated=false

# Run apt directly as root or through sudo otherwise.
# Args: $1 — operation context; $2... — apt-get arguments.
apt_run() {
  local context=$1
  shift

  if (( EUID == 0 )); then
    run "$context" apt-get "$@"
  else
    run "$context" sudo apt-get "$@"
  fi
}

# Refresh apt indexes once, treating any repository error as fatal.
# Args: $1 — operation context.
apt_update() {
  if ! $apt_updated; then
    apt_run "$1" -o APT::Update::Error-Mode=any update
    apt_updated=true
  fi
}

# Check whether an exact package is installed or held.
# Args: $1 — package name; $2 — operation context.
apt_installed() {
  local package=$1 context=$2 status rc
  if status=$(dpkg-query -W -f='${Status}\n' "$package" 2>&1); then
    [[ $status == 'install ok installed' || $status == 'hold ok installed' ]]
  else
    rc=$?
    # dpkg-query uses 1 for no matching record, 2 for fatal errors.
    if [[ $rc != 1 ]]; then
      printf '%s\n' "$status" >&2
      command_failed "$context" dpkg-query -W -f='${Status}\n' "$package"
    fi
    return 1
  fi
}

# Test whether apt lists an installable candidate for a package.
# Args: $1 — package name; $2 — operation context.
apt_candidate() {
  local package=$1 context=$2 policy candidate
  local pattern=$'\n[ \t]+Candidate: ([^ \t\n]+)'
  apt_update "$context"
  policy=$(apt-cache policy "$package") || command_failed "$context" apt-cache policy "$package"
  [[ -n $policy ]] || return 1
  if [[ $policy =~ $pattern ]]; then
    candidate=${BASH_REMATCH[1]}
    [[ $candidate != '(none)' ]]
  else
    fail "$context: unrecognized output from apt-cache policy $package"
  fi
}

# Verify all required apt candidates before installing them together.
# Args: $@ — applicable apt row indexes.
install_apt_rows() {
  local i package context
  # Collect packages that are not already installed.
  local -a missing=()
  for i in "$@"; do
    package=${manifest_package[i]}
    context=$(row_context "$i")
    if ! apt_installed "$package" "$context"; then
      missing+=("$i")
    fi
  done

  # Resolve every missing package before changing the system.
  local -a packages=() contexts=()
  for i in ${missing[@]+"${missing[@]}"}; do
    package=${manifest_package[i]}
    context=$(row_context "$i")
    apt_candidate "$package" "$context" || fail "$context: no apt candidate in configured repositories"
    packages+=("$package")
    contexts+=("$context")
  done

  # Install the whole set only after every candidate has been checked.
  if [[ -n ${packages[0]:-} ]]; then
    apt_run "${contexts[*]}" install -y --no-install-recommends "${packages[@]}"
  fi
}

# Run a trusted repo-local step in this shell so it can update PATH.
# Args: $1 — absolute script path.
run_custom() {
  # shellcheck source=/dev/null
  . "$1" "$platform"
}

# Run bootstrap for either profile. Remote package rows are also mandatory apt
# installs, so keep them in the same batch when no custom step separates them.
setup_packages() {
  local phase i script
  local -a phases=(bootstrap) steps=() apt_rows=()
  if [[ $profile == remote ]]; then
    phases+=(packages)
  fi
  for phase in "${phases[@]}"; do
    for i in "${!manifest_line[@]}"; do
      matches "$i" && [[ ${manifest_phase[i]} == "$phase" ]] || continue
      if [[ ${manifest_provider[i]} == custom ]]; then
        script=$repo/scripts/${manifest_package[i]}.sh
        [[ -f $script && -r $script ]] || fail "$(row_context "$i"): cannot read $script"
      fi
      steps+=("$i")
    done
  done

  for i in ${steps[@]+"${steps[@]}"}; do
    if [[ ${manifest_provider[i]} == apt ]]; then
      apt_rows+=("$i")
    else
      install_apt_rows ${apt_rows[@]+"${apt_rows[@]}"}
      apt_rows=()
      run_custom "$repo/scripts/${manifest_package[i]}.sh"
    fi
  done
  install_apt_rows ${apt_rows[@]+"${apt_rows[@]}"}
}

# Install the declared Homebrew package unless it is already installed.
# Args: $1 — provider token; $2 — package name; $3 — operation context.
install_brew() {
  local provider=$1 package=$2 context=$3 kind installed
  command -v brew >/dev/null || fail "$context: brew not found; enable the Homebrew bootstrap step or put brew on PATH"
  case $provider in
    brew-formula) kind=formula ;;
    brew-cask) kind=cask ;;
  esac

  installed=$(brew list "--$kind" -1) || command_failed "$context" brew list "--$kind" -1
  if [[ $'\n'$installed$'\n' == *$'\n'"$package"$'\n'* ]]; then
    return 0
  fi

  # Approve Homebrew's install plan without bypassing macOS or sudo prompts.
  HOMEBREW_NO_ASK=1 run "$context" brew install "--$kind" "$package"
}

# Prepare stable Rust without changing the user's default toolchain.
# Args: $1 — operation context.
setup_rust() {
  local context=$1 prefix rustc

  # Locate Rustup in user, system, or Homebrew paths.
  if [[ -d $HOME/.cargo/bin ]]; then
    export PATH="$HOME/.cargo/bin:$PATH"
  fi
  if ! command -v rustup >/dev/null && ! command -v rustup-init >/dev/null; then
    # Modern Brew rustup is keg-only; older releases may expose rustup-init.
    prefix=$(brew --prefix rustup) || command_failed "$context" brew --prefix rustup
    export PATH="$prefix/bin:$PATH"
  fi

  # Initialize older Rustup installations without modifying shell profiles.
  if ! command -v rustup >/dev/null && command -v rustup-init >/dev/null; then
    run "$context" rustup-init -y --no-modify-path --default-toolchain none
    export PATH="$HOME/.cargo/bin:$PATH"
  fi
  command -v rustup >/dev/null || fail "$context: rustup not found"
  if ! rustup run stable rustc --version >/dev/null 2>&1; then
    run "$context" rustup toolchain install stable --profile minimal --no-self-update
  fi

  # Brew's keg-only rustup may not provide the rustc/rustdoc proxies Cargo
  # expects on PATH. Use the selected toolchain's binaries, not system Rust.
  rustc=$(rustup which --toolchain stable rustc) || command_failed "$context" rustup which --toolchain stable rustc
  stable_bin=${rustc%/*}
}

# Install full-profile packages from their declared providers, deferring language tools.
full_packages() {
  local i context stable_bin
  local -a deferred=()

  for i in "${!manifest_line[@]}"; do
    matches "$i" && [[ ${manifest_phase[i]} == packages ]] || continue
    case ${manifest_provider[i]} in
      brew-*) install_brew "${manifest_provider[i]}" "${manifest_package[i]}" "$(row_context "$i")" ;;
      apt) install_apt_rows "$i" ;;
      cargo|npm) deferred+=("$i") ;;
    esac
  done

  # Queue Rustup components after the deferred language packages.
  for i in "${!manifest_line[@]}"; do
    matches "$i" && [[ ${manifest_phase[i]} == toolchain ]] || continue
    deferred+=("$i")
  done

  # Prepare stable Rust only if deferred work needs it.
  for i in ${deferred[@]+"${deferred[@]}"}; do
    case ${manifest_provider[i]} in
      cargo|rustup-component)
        setup_rust "$(row_context "$i")"
        break
        ;;
    esac
  done

  # Run deferred installers with their selected toolchain and options.
  for i in ${deferred[@]+"${deferred[@]}"}; do
    context=$(row_context "$i")
    case ${manifest_provider[i]} in
      cargo)
        local -a args=("${manifest_package[i]}")
        if [[ -n ${manifest_option[i]} ]]; then
          args+=("${manifest_option[i]}")
        fi
        PATH="$stable_bin:$PATH" run "$context" rustup run stable cargo install "${args[@]}"
        ;;
      npm)
        command -v npm >/dev/null || fail "$context: npm not found; declare its runtime in packages"
        run "$context" npm install --global "${manifest_package[i]}"
        ;;
      rustup-component) run "$context" rustup component add --toolchain stable "${manifest_package[i]}" ;;
    esac
  done
}

# Validate the inventory, then list or install the selected profile.
# Args: $1 — full or remote profile; $2 — optional --list flag.
main() {
  profile=$1
  shift
  case $profile in
    full|remote) ;;
    *) fail 'expected full or remote profile' ;;
  esac
  if (( $# > 1 )) || [[ $# == 1 && $1 != --list ]]; then
    fail 'usage: installer [--list]'
  fi

  # Validate the inventory even when only listing candidates.
  check_platform
  manifest_load "$repo/packages.list"
  if (( $# == 1 )); then
    list_rows
    return
  fi

  # Install and link only what the profile selects.
  setup_packages
  if [[ $profile == remote ]]; then
    stow_configs "$repo/stow" tmux nvim
  else
    full_packages
    stow_configs "$repo/stow"

    # Apply preferences only after packages and links are in place.
    if [[ $platform == macos ]]; then
      # shellcheck source=scripts/osx.sh
      . "$repo/scripts/osx.sh"
      setup_osx
      printf 'macOS defaults applied; restart when convenient.\n'
      setup_github_ssh
    fi
  fi
}

main "$@"
