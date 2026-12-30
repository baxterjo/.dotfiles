#!/usr/bin/env bash
# Exercise the standalone and piped bootstrap launcher without contacting GitHub.
# Mock Git and Apple's Command Line Tools to check clone choices, prompts, and profile forwarding.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

# Copy the launcher outside a checkout for bootstrap tests.
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/standalone" "$tmp/elsewhere"
cp install.sh "$tmp/standalone/"
export MOCK_LAUNCHER=$tmp/standalone/install.sh MOCK_LOG=$tmp/log
export MOCK_OS=Linux MOCK_CLT=installed

# Report a simulated platform independently of the host.
cat >"$tmp/bin/uname" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$MOCK_OS"
MOCK

# Simulate Apple's installer completing after the first poll.
cat >"$tmp/bin/xcode-select" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
case $1 in
  -p)
    if [[ $MOCK_CLT == installed || -f $HOME/clt-ready ]]; then
      exit 0
    fi

    # Report completion on a later poll, after installation was requested.
    if [[ $MOCK_CLT == fresh && -f $HOME/clt-polled ]]; then
      touch "$HOME/clt-ready"
      printf 'clt:ready\n' >>"$MOCK_LOG"
      exit 0
    fi
    if [[ -f $HOME/clt-requested ]]; then
      touch "$HOME/clt-polled"
    fi
    exit 1
    ;;
  --install)
    printf 'clt:install\n' >>"$MOCK_LOG"
    touch "$HOME/clt-requested"
    ;;
  *) exit 9 ;;
esac
MOCK

# Simulate clones and refuse Git until tools are ready.
cat >"$tmp/bin/git" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[[ $# == 4 && $1 == clone && $2 == -- && $4 == "$HOME/.dotfiles" ]]
if [[ $MOCK_OS == Darwin ]]; then
  [[ $MOCK_CLT == installed || -f $HOME/clt-ready ]]
fi
case $3 in
  git@github.com:baxterjo/.dotfiles.git)
    printf 'ssh\n' >>"$MOCK_LOG"
    case $MOCK_SSH in
      fail) exit 1 ;;
      retry) [[ $(grep -c '^ssh$' "$MOCK_LOG") == 2 ]] || exit 1 ;;
    esac
    ;;
  https://github.com/baxterjo/.dotfiles.git)
    printf 'https\n' >>"$MOCK_LOG"
    [[ ${GIT_TERMINAL_PROMPT:-} == 0 && ${MOCK_HTTPS:-ok} == ok ]] || exit 1
    ;;
  *) exit 9 ;;
esac

# Create just enough of a checkout to record the selected profile.
mkdir -p "$4/scripts"
printf '%s\n' 'printf "runner:%s\n" "$1" >>"$MOCK_LOG"' >"$4/scripts/install.sh"
MOCK

# Serve the copied launcher without contacting the network.
cat >"$tmp/bin/curl" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[[ $* == '-fsSL https://raw.githubusercontent.com/baxterjo/.dotfiles/main/install.sh' ]]
printf 'curl\n' >>"$MOCK_LOG"
cat "$MOCK_LAUNCHER"
MOCK
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH" MOCK_SSH=ok

# Print a failure with the captured output and call log.
# Args: $@ — diagnostic words.
fail() {
  printf '%s\n' "$*" >&2
  tail -n 30 "$tmp/output" "$MOCK_LOG" >&2
  exit 1
}

# Give a test case a fresh home and call log.
# Args: $1 — case name used to label the home directory.
setup_home() {
  export HOME="$tmp/$1 home"
  mkdir -p "$HOME"
  : >"$MOCK_LOG"
}

# Run a launcher outside any checkout and capture its output.
# Args: $@ — Bash script path and launcher arguments.
invoke() {
  (
    cd "$tmp/elsewhere"
    bash "$@"
  ) >"$tmp/output" 2>&1
}

# Require that the call log matches the expected sequence.
# Args: $@ — expected log entries in order.
expect_calls() {
  printf '%s\n' "$@" | diff -u - "$MOCK_LOG" || fail 'unexpected calls'
}

# Refuse an unrelated sibling runner and bootstrap from the clone.
setup_home full
mkdir "$tmp/standalone/scripts"
printf '%s\n' 'printf "unexpected sibling runner\n" >>"$MOCK_LOG"' >"$tmp/standalone/scripts/install.sh"
if invoke "$MOCK_LAUNCHER" </dev/null; then fail 'accepted sibling runner without a checkout'; fi
[[ ! -s $MOCK_LOG ]] || fail 'ran the sibling script'
invoke "$MOCK_LAUNCHER" --bootstrap </dev/null || fail 'SSH bootstrap failed'
expect_calls ssh runner:full

# Check that the documented pipe forwards the remote flag.
setup_home piped_remote
if ! (
  cd "$tmp/elsewhere"
  curl -fsSL https://raw.githubusercontent.com/baxterjo/.dotfiles/main/install.sh |
    bash -s -- --bootstrap --remote
) >"$tmp/output" 2>&1; then
  fail 'piped remote bootstrap failed'
fi
expect_calls curl ssh runner:remote

# Verify explicit HTTPS consent and the SSH retry path.
setup_home remote_https
export MOCK_SSH=fail
invoke "$MOCK_LAUNCHER" --bootstrap --remote <<<2 || fail 'remote HTTPS fallback failed'
expect_calls ssh https runner:remote

setup_home retry
export MOCK_SSH=retry
invoke "$MOCK_LAUNCHER" --bootstrap --remote <<<'1
' || fail 'SSH retry failed'
expect_calls ssh ssh runner:remote

# Stop bootstrap when consent or a successful clone is missing.
setup_home no_choice
export MOCK_SSH=fail
if invoke "$MOCK_LAUNCHER" --bootstrap </dev/null; then fail 'installed without consent'; fi
expect_calls ssh

setup_home canceled
if invoke "$MOCK_LAUNCHER" --bootstrap <<<q; then fail 'installed after cancellation'; fi
expect_calls ssh

setup_home failed_https
export MOCK_HTTPS=fail
if invoke "$MOCK_LAUNCHER" --bootstrap <<<2; then fail 'installed after failed clone'; fi
unset MOCK_HTTPS
expect_calls ssh https

# Reject existing destinations and listing without a checkout.
setup_home existing
mkdir -p "$HOME/.dotfiles"
if invoke "$MOCK_LAUNCHER" --bootstrap </dev/null; then fail 'installed over existing destination'; fi
[[ ! -s $MOCK_LOG ]] || fail 'tried cloning over an existing destination'

setup_home list
if invoke "$MOCK_LAUNCHER" --list </dev/null; then
  fail 'listed without a checkout'
fi
if invoke "$MOCK_LAUNCHER" --remote --list </dev/null; then
  fail 'listed remote profile without a checkout'
fi
if invoke "$MOCK_LAUNCHER" --bootstrap --list </dev/null; then
  fail 'accepted --list with --bootstrap'
fi
[[ ! -s $MOCK_LOG ]] || fail 'standalone listing used the network'

# Require Command Line Tools before cloning on macOS.
export MOCK_OS=Darwin MOCK_CLT=fresh MOCK_SSH=fail
setup_home mac_fresh
invoke "$MOCK_LAUNCHER" --bootstrap <<<'
2' || fail 'fresh macOS bootstrap failed'
expect_calls clt:install clt:ready ssh https runner:full

setup_home mac_remote
if invoke "$MOCK_LAUNCHER" --bootstrap --remote </dev/null; then fail 'allowed remote on macOS'; fi
[[ ! -s $MOCK_LOG ]] || fail 'remote macOS bootstrap modified the host'

setup_home mac_canceled
MOCK_CLT=stalled invoke "$MOCK_LAUNCHER" --bootstrap <<<q && fail 'installed after canceling Command Line Tools'
expect_calls clt:install

setup_home mac_ready
MOCK_CLT=installed MOCK_SSH=ok invoke "$MOCK_LAUNCHER" --bootstrap </dev/null || fail 'macOS bootstrap with Git already installed failed'
expect_calls ssh runner:full

printf 'Bootstrap fixtures passed\n'
