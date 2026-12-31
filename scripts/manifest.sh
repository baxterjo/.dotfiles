#!/usr/bin/env bash
# Load an inventory as data. Indexed arrays keep this usable with macOS Bash 3.2.

# Report a validation error at its source location and return failure.
# Args: $1 — path; $2 — one-based line number; $3 — message.
manifest_error() {
  printf '%s:%s: %s\n' "$1" "$2" "$3" >&2
  return 1
}

# Does selector $1 include target (or narrower selector) $2?
manifest_matches() {
  [[ $1 == all || $1 == "$2" ||
     ( $1 == linux && ( $2 == deb-linux || $2 == arch-linux ) ) ]]
}

# Validate inventory rows and store them in parallel manifest arrays.
# Args: $1 — path to the package manifest.
manifest_load() {
  local file=$1 line='' number=0 i
  local phase platform profile key provider package option
  local LC_ALL=C IFS=$' \t' glob_disabled
  local token='^[a-zA-Z0-9][a-zA-Z0-9_.+@-]*$'
  local features='^--features=[a-zA-Z0-9_][a-zA-Z0-9_+-]*(,[a-zA-Z0-9_][a-zA-Z0-9_+-]*)*$'
  local -a fields

  # Reset all output arrays before reading the manifest.
  manifest_phase=() manifest_platform=() manifest_profile=() manifest_key=()
  manifest_provider=() manifest_package=() manifest_option=() manifest_line=()
  if [[ ! -f $file || ! -r $file ]]; then
    manifest_error "$file" 1 'cannot read manifest'
    return 1
  fi

  while IFS= read -r line || [[ -n $line ]]; do
    number=$((number + 1))
    line=${line%$'\r'} # Accept CRLF input without changing token values.

    # Split fields on whitespace without expanding any globs.
    glob_disabled=$- # Remember whether the caller disabled globbing.
    set -f
    # shellcheck disable=SC2206
    fields=(${line%%#*}) # Strip the comment before word splitting.
    if [[ $glob_disabled != *f* ]]; then
      set +f # Restore the caller's glob setting.
    fi

    # Bash 3.2 with nounset treats empty arrays as unset.
    [[ -n ${fields[0]:-} ]] || continue
    if [[ ${#fields[@]} -lt 5 || ${#fields[@]} -gt 7 ]]; then
      manifest_error "$file" "$number" 'expected five fields, an optional package, and at most one Cargo option'
      return 1
    fi

    # Default omitted package names to the inventory key.
    phase=${fields[0]} platform=${fields[1]} profile=${fields[2]} key=${fields[3]}
    provider=${fields[4]} package=${fields[5]:-$key} option=${fields[6]:-}
    # A features token can follow an omitted package name.
    if [[ ${#fields[@]} -eq 6 && $package == --features=* ]]; then
      option=$package package=$key
    fi

    # Validate each selector before checking how they combine.
    case $platform in
      macos|linux|deb-linux|arch-linux|all) ;;
      *)
        manifest_error "$file" "$number" 'unknown platform'
        return 1
        ;;
    esac
    case $profile in
      full|remote|both) ;;
      *)
        manifest_error "$file" "$number" 'unknown profile'
        return 1
        ;;
    esac
    case $provider in
      native|brew-formula|brew-cask|cargo|npm|rustup-component|custom) ;;
      *)
        manifest_error "$file" "$number" 'unknown provider'
        return 1
        ;;
    esac

    # Limit each phase to the providers that the runner handles there.
    case $phase in
      bootstrap)
        case $provider in
          native|custom|brew-formula) ;;
          *)
            manifest_error "$file" "$number" 'bootstrap requires native, custom, or brew-formula'
            return 1
            ;;
        esac
        ;;
      packages)
        case $provider in
          rustup-component|custom)
            manifest_error "$file" "$number" 'packages does not allow rustup-component or custom'
            return 1
            ;;
        esac
        ;;
      toolchain)
        if [[ $provider != rustup-component ]]; then
          manifest_error "$file" "$number" 'toolchain requires rustup-component'
          return 1
        fi
        ;;
      *)
        manifest_error "$file" "$number" 'unknown phase'
        return 1
        ;;
    esac

    # Enforce profile and platform boundaries before accepting package names.
    if [[ $profile != full && $provider != native ]]; then
      manifest_error "$file" "$number" 'remote requires Linux native packages'
      return 1
    fi
    if [[ ( $provider == native && ( $platform == macos || $platform == all ) ) || ( $provider == brew-cask && $platform != macos ) ]]; then
      manifest_error "$file" "$number" 'provider does not support this platform selector'
      return 1
    fi

    # Only accept plain package tokens and the supported Cargo option.
    if [[ ! $key =~ $token || ! $package =~ $token ]]; then
      manifest_error "$file" "$number" 'unsafe key or package token'
      return 1
    fi
    if [[ -n $option && ( $provider != cargo || ! $option =~ $features ) ]]; then
      manifest_error "$file" "$number" 'only Cargo --features=name[,name...] is allowed'
      return 1
    fi

    # A package key must select exactly one row per phase on a target.
    for i in "${!manifest_line[@]}"; do
      if [[ $phase == "${manifest_phase[i]}" && $key == "${manifest_key[i]}" &&
            ( $profile == "${manifest_profile[i]}" || $profile == both || ${manifest_profile[i]} == both ) ]] &&
         { manifest_matches "$platform" "${manifest_platform[i]}" || manifest_matches "${manifest_platform[i]}" "$platform"; }; then
        manifest_error "$file" "$number" "multiple rows for $phase/$key (overlaps line ${manifest_line[i]})"
        return 1
      fi
    done

    # Store normalized values and their original line number.
    manifest_phase+=("$phase") manifest_platform+=("$platform") manifest_profile+=("$profile")
    manifest_key+=("$key") manifest_provider+=("$provider") manifest_package+=("$package")
    manifest_option+=("$option") manifest_line+=("$number")
  done < "$file"
}
