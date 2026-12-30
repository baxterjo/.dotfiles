#!/usr/bin/env bash
# Boot a disposable Tart VM with a snapshot of the checkout for a fresh macOS install.
# Wait for the guest result, then delete the VM and retain its logs.
set -euo pipefail
umask 077

# Print a smoke-test diagnostic and exit unsuccessfully.
# Args: $* — diagnostic message.
fail() {
  printf 'macOS smoke: %s\n' "$*" >&2
  exit 1
}

# Check host requirements and select the VM source.
# Args: $@ — optional --image <OCI image> or --ipsw <local restore image>.
preflight() {
  local usage="Usage: $0 [--image OCI-IMAGE | --ipsw /path/to/restore.ipsw]"
  image=ghcr.io/cirruslabs/macos-tahoe-vanilla:latest
  ipsw=''

  # Pick a base image before checking whether this host can run it.
  case ${1-} in
    '') (( $# == 0 )) || fail "$usage" ;;
    --help)
      [[ $# == 1 ]] || fail "$usage"
      printf '%s\nDefault: %s (auto-login)\n' "$usage" "$image"
      exit 0
      ;;
    --image)
      [[ $# == 2 ]] || fail "$usage"
      [[ $2 == [[:alnum:]]*/* && $2 != *[[:space:]]* ]] || fail 'expected a remote Tart OCI image'
      image=$2
      ;;
    --ipsw)
      [[ $# == 2 && -f $2 && -r $2 ]] || fail "$usage"
      ipsw=$(CDPATH='' cd -- "$(dirname -- "$2")" && printf '%s/%s\n' "$PWD" "${2##*/}")
      image=''
      ;;
    *) fail "$usage" ;;
  esac

  # Tart directory sharing requires a supported Apple Silicon host.
  [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || fail 'requires an Apple Silicon Mac'
  (( EUID != 0 )) || fail 'run as your normal macOS user, not root'
  local version major
  version=$(sw_vers -productVersion)
  major=${version%%.*}
  [[ $major =~ ^[0-9]+$ ]] && (( major >= 13 )) || fail 'Tart directory sharing requires macOS 13 or later'
  command -v tart >/dev/null || fail 'Tart is required (brew install tart)'
  git --version >/dev/null || fail 'working Git is required on the host'
}

# Reserve a private workspace and permit only one run.
reserve_workspace() {
  root=$HOME/Library/Caches/dotfiles-macos-smoke
  mkdir -p -- "$root"
  root=$(CDPATH='' cd -- "$root" && pwd -P)
  [[ $root != *:* ]] || fail 'workspace path cannot contain a colon (Tart share syntax)'

  # Reserve enough disk space before downloading or creating the guest.
  local free_kib
  free_kib=$(df -kP "$root" | awk 'NR == 2 { print $4 }')
  [[ $free_kib =~ ^[0-9]+$ ]] && (( free_kib >= 100 * 1024 * 1024 )) ||
    fail 'at least 100 GiB of free disk space is required for the image and VM'

  # Lock the workspace and register cleanup before creating run-specific files.
  lock=$root/active
  mkdir -- "$lock" 2>/dev/null || fail "another run is active or left a lock at $lock"
  trap cleanup EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  work=$(mktemp -d "$root/run.XXXXXXXX")
  vm=dotfiles-smoke-${work##*.}

  # Retain downloaded OCI layers in a dedicated cache.
  TART_HOME=$work/tart
  if [[ -n $image ]]; then
    TART_HOME=$root/image-tart
  fi
  export TART_HOME

  # Keep host logs outside the guest's writable mount.
  logs=$(mktemp -d "$root/logs.XXXXXXXX")
  host_log=$logs/host.log
  results=$logs/guest
  mkdir -- "$results"
  chmod 1777 "$results"
  printf 'Logs: %s\n' "$logs"
}

# Create one clean guest in isolated Tart storage.
create_vm() {
  local existing
  existing=$(tart list --source local --quiet)
  [[ -z $existing ]] || fail "isolated Tart storage at $TART_HOME still has a VM: $existing"
  owns_storage=yes

  # Clone an OCI image or install from an Apple restore image.
  if [[ -n $image ]]; then
    printf 'Cloning %s from %s\n' "$vm" "$image"
    run_tart clone "$image" "$vm"
  else
    printf 'Creating %s from %s\n' "$vm" "$ipsw"
    run_tart create --from-ipsw "$ipsw" --disk-size 100 "$vm"
  fi
  run_tart set --cpu 4 --memory 6144 "$vm"
}

# Run fixture Git without host config, hooks, or credentials.
# Args: $@ — Git subcommand and arguments.
fixture_git() {
  env -i \
    PATH="$PATH" \
    HOME="$work/git-home" \
    GIT_CONFIG_NOSYSTEM=1 \
    git -C "$payload/repo.git" \
      -c user.name='Dotfiles Smoke' \
      -c user.email=smoke@example.invalid \
      "$@"
}

# Build a history-free fixture from indexed working-tree paths.
stage_checkout() {
  local entries=$work/index-entries index=$work/fixture-index
  local entry path mode object parent tree commit

  # Use the index to select paths, not as the source of file contents.
  payload=$work/payload
  mkdir -p -- "$payload/repo.git" "$work/git-home"
  fixture_git init --bare --template= --initial-branch=main -q
  git -C "$repo" ls-files --stage -z >"$entries"

  # Read working files directly without applying Git filters.
  while IFS= read -r -d '' entry; do
    path=${entry#*$'\t'}
    mode=${entry%% *}

    # Reject ambiguous entries and paths that could escape the checkout.
    [[ ${entry%%$'\t'*} == *' 0' ]] || fail "unmerged index entry: $path"
    [[ $mode == 100644 || $mode == 100755 ]] || fail "unsupported index entry: $path"
    [[ ! -L $repo/$path ]] || fail "refusing symlink: $path"
    [[ -e $repo/$path ]] || continue
    [[ -f $repo/$path ]] || fail "not a regular file: $path"
    parent=$(dirname -- "$repo/$path")
    [[ $(CDPATH='' cd -- "$parent" && pwd -P) == "$parent" ]] ||
      fail "refusing path through a symlink: $path"

    # Preserve the working file's executable bit in the guest snapshot.
    mode=100644
    if [[ -x $repo/$path ]]; then
      mode=100755
    fi
    object=$(fixture_git hash-object -w --no-filters -- "$repo/$path")
    printf '%s %s\t%s\0' "$mode" "$object" "$path"
  done <"$entries" >"$index"

  # Publish only the snapshot and the guest entrypoints.
  fixture_git update-index -z --index-info <"$index"
  tree=$(fixture_git write-tree)
  commit=$(fixture_git commit-tree "$tree" -m 'Dotfiles smoke snapshot')
  fixture_git update-ref refs/heads/main "$commit"
  fixture_git show HEAD:install.sh >"$payload/install.sh"
  fixture_git show HEAD:tests/smoke_macos_runner.sh >"$payload/smoke_macos_runner.sh"
  chmod -R a+rX "$payload"
}

# Run a Tart setup command with interruptible waiting.
# Args: $@ — Tart subcommand and arguments.
run_tart() {
  tart "$@" >>"$host_log" 2>&1 &
  tart_pid=$!
  local status=0
  wait "$tart_pid" || status=$?
  tart_pid=''
  (( status == 0 )) || fail "tart $1 failed (exit $status); see $host_log"
}

# Boot the guest and await its atomic status file.
boot_vm() {
  if [[ -n $image ]]; then
    printf '\nWait for the image to log in to its local admin account.\n'
  else
    printf '\nCreate a local admin in Setup Assistant (no Apple Account or developer tools).\n'
  fi
  printf '%s\n  %s\n\n' 'Then open guest Terminal and run:' \
    '/bin/bash "/Volumes/My Shared Files/payload/smoke_macos_runner.sh" --guest'

  # Share inputs read-only and give the guest a separate result directory.
  booting=yes
  tart run \
    --dir="payload:$payload:ro" \
    --dir="results:$results" \
    "$vm" >>"$host_log" 2>&1 &
  tart_pid=$!

  # Check again after exit in case publication coincides.
  while [[ ! -f $results/exit-status ]]; do
    if ! kill -0 "$tart_pid" 2>/dev/null; then
      wait "$tart_pid" || :
      tart_pid=''
      [[ -f $results/exit-status ]] || fail "VM exited without a guest result; see $logs"
      break
    fi
    sleep 1
  done

  # Accept only a regular result with a numeric shell exit status.
  local status
  [[ ! -L $results/exit-status ]] &&
    IFS= read -r status <"$results/exit-status" &&
    [[ $status =~ ^(0|[1-9][0-9]{0,2})$ ]] &&
    (( status <= 255 )) || fail 'invalid guest status'
  if (( status != 0 )); then
    printf 'macOS smoke: guest failed (exit %s); see %s\n' "$status" "$logs" >&2
    return "$status"
  fi
}

# Stop the owned VM process and reap it.
stop_child() {
  [[ -n ${tart_pid:-} ]] || return 0
  if [[ ${booting:-} == yes ]] && kill -0 "$tart_pid" 2>/dev/null; then
    tart stop --timeout 15 "$vm" >>"$host_log" 2>&1 || :
  fi

  # Give Tart time to exit before forcing it to stop.
  local tick
  kill -TERM "$tart_pid" 2>/dev/null || :
  for ((tick=0; tick<5; tick++)); do
    kill -0 "$tart_pid" 2>/dev/null || break
    sleep 1
  done
  kill -KILL "$tart_pid" 2>/dev/null || :
  wait "$tart_pid" 2>/dev/null || :
}

# Delete the run's VM and retain diagnostics.
cleanup() {
  local status=$? cleanup_failed=no existing
  trap - EXIT
  trap '' HUP INT TERM
  stop_child

  # Delete only the VM this run owns; refuse to touch unexpected guests.
  if [[ ${owns_storage:-} == yes ]]; then
    if ! existing=$(tart list --source local --quiet 2>>"$host_log"); then
      cleanup_failed=yes
    elif [[ $existing == "$vm" ]]; then
      tart delete "$vm" >>"$host_log" 2>&1 || cleanup_failed=yes
    elif [[ -n $existing ]]; then
      cleanup_failed=yes
    fi
  fi

  # Keep the workspace when cleanup fails so the operator can recover it.
  if [[ $cleanup_failed == no && -n ${work:-} ]]; then
    rm -rf -- "$work" || cleanup_failed=yes
  fi
  if [[ $cleanup_failed == yes ]]; then
    printf 'VM cleanup incomplete. If it still exists, run:\n  TART_HOME=%q tart stop %q\n  TART_HOME=%q tart delete %q\n' \
      "$TART_HOME" "$vm" "$TART_HOME" "$vm" >&2
    printf 'Then remove the private workspace: rm -rf -- %q\n' "$work" >&2
    status=1
  fi

  if ! rmdir -- "$lock"; then
    status=1
  fi
  if (( status == 0 )); then
    printf 'macOS smoke passed. Logs: %s\n' "$logs"
  fi
  exit "$status"
}

# Prepare inputs before starting the VM; cleanup runs on exit.
preflight "$@"
repo=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
reserve_workspace
stage_checkout
create_vm
boot_vm
