# Installer tests

## CI

ShellCheck runs automatically when a PR is opened, updated, or reopened.
The Ubuntu and macOS installer fixtures run only when a maintainer selects
**Actions → Installer checks → Run workflow** and chooses the branch to test.
GitHub enables manual dispatch once the workflow is on the default branch.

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

### Linux (Docker)

From the repo root, with Docker and network access:

```sh
./tests/smoke_linux.sh ubuntu-full
./tests/smoke_linux.sh ubuntu-remote
./tests/smoke_linux.sh debian-remote
```

Use a checkout or archive without secrets: the container can read the mount.
Each case installs twice and checks packages, Stow links, and an unrelated home file.
Full also checks Rust in a fresh Zsh; remote checks the apt package set and that Brew and language toolchains stay absent.

### macOS (manual, full only)

Use a clean VM with GUI, network, and admin access. Record the OS version, architecture, and any failures or skipped checks.

1. Run the README launcher without Command Line Tools or Brew. Verify the tools prompt, clone (HTTPS fallback if needed), and Brew install. Test a fresh archive install separately.
2. Verify manifest packages, Rust tools in a fresh Zsh, Stow links, and an intact `~/.pi/agent`. Spot-check Finder and Dock defaults and the restart reminder.
3. Rerun with Brew off `PATH`, then on `PATH`. Verify packages are reused and links and unrelated files are preserved. Test both Mac architectures if available.
4. If testing optional SSH, use a disposable keychain. Verify registration and that a rerun preserves the key.
