# Installer tests

This guide explains how to run the installer checks and fixtures locally and in CI, and how to run real-install smoke tests in disposable environments.

## CI

Bash syntax, ShellCheck, and the Debian and macOS installer fixtures run automatically
when a PR is opened, updated, or reopened.
Linux installer tests use Debian 13 containers.
Maintainers can also run the fixtures from **Actions → Installer fixture tests → Run workflow**.

## Local checks

From the repo root:

```sh
bash tests/check_shell.sh
bash tests/test_manifest.sh
bash tests/test_bootstrap.sh
bash tests/test_install.sh
```

## Smoke tests

Real installs are opt-in. Use disposable environments, not your working account.

Each **Installer E2E** workflow runs one case on demand.
In GitHub Actions, choose the case and select **Run workflow**.
Each workflow must be on the default branch before it can be dispatched.
The badges in the root README show runs on `main`.
To dispatch all three cases on `main` with the GitHub CLI:

```sh
for smoke_case in debian-full debian-remote macos-full; do
  gh workflow run "installer-e2e-$smoke_case.yml" --ref main
done
```

CI tests installation from a checkout, not standalone bootstrap.

### Debian 13 (Docker)

From the repo root, with Docker and network access:

```sh
./tests/smoke_linux.sh debian-full
./tests/smoke_linux.sh debian-remote
```

Run from a Git checkout. The container mounts a read-only snapshot of tracked
installer files, including local edits but excluding untracked state.
Each case installs twice and checks packages, Stow links, and an unrelated home file.
Full also checks Rust in a fresh Zsh; remote checks the apt package set and that Brew and language toolchains stay absent.

### macOS (hosted CI, full only)

The `macos-15` runner reuses installed Homebrew and Command Line Tools.
`tests/smoke_macos_hosted.sh` runs the real installer twice with a temporary home
and verifies Homebrew and Rust packages, Stow links, preferences, and file preservation.

### macOS (local Tart VM)

Use an Apple Silicon Mac running macOS 13 or later with Tart, Git, and at least
100 GiB free. From the repo root:

```sh
./tests/smoke_macos.sh                             # default Tahoe vanilla image
./tests/smoke_macos.sh --ipsw /path/to/restore.ipsw  # Apple restore image
```

`just smoke-macos` is an optional shortcut. Use `--image` to select a trusted
Tart OCI image with a local admin account, auto-login, and no Command Line Tools
or Homebrew. If you use an IPSW, create a local admin in Setup Assistant.

Open Terminal in the guest and run the command printed by the host. Complete
Apple's Command Line Tools dialog, press Enter, and choose `2` (HTTPS) when the
launcher prompts. The guest clones a snapshot of tracked working-tree files;
it does not contact GitHub or receive your host home or Git history.

This test checks that fresh bootstrap completes. It does not verify reruns or
package receipts. The runner deletes the VM and retains logs under
`~/Library/Caches/dotfiles-macos-smoke/`; use Ctrl-C in the host terminal to cancel.
Downloaded OCI layers stay cached for reuse.

### macOS (clean VM, manual)

Use a clean VM with GUI, network, and admin access. Record the OS version, architecture, and any failures or skipped checks.

1. Run the README launcher without Command Line Tools or Brew. Verify the tools prompt, clone (HTTPS fallback if needed), and Brew install. Test a fresh archive install separately.
2. Verify manifest packages, Rust tools in a fresh Zsh, Stow links, and an intact `~/.pi/agent`. Spot-check Finder and Dock defaults and the restart reminder.
3. Rerun with Brew off `PATH`, then on `PATH`. Verify packages are reused and links and unrelated files are preserved. Test both Mac architectures if available.
4. If testing optional SSH, use a disposable keychain. Verify registration and that a rerun preserves the key.
