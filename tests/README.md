# Installer tests

This guide explains how to run the installer checks and fixtures locally and in CI, and how to run real-install smoke tests in disposable environments.

## CI

Bash syntax, ShellCheck, and the Debian, Arch Linux, and macOS installer fixtures run automatically
when a PR is opened, updated, or reopened.
Linux installer tests use Debian 13 and Arch Linux containers.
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

Each **Installer E2E** workflow runs one case on branch pushes to this repository.
Runs on `main` start automatically. Other branches wait for environment approval
in GitHub Actions before any install steps run. This also applies to manual runs.
The workflows use `deployment: false`, so approval does not create a deployment record.
The `installer-branch-approval` environment must have a required reviewer;
`installer-main` should have no approval requirement.

To rerun on demand, choose the case in GitHub Actions and select **Run workflow**.
Each workflow must be on the default branch before it can be dispatched.
The badges in the root README show runs on `main`.
To dispatch all five cases on `main` with the GitHub CLI:

```sh
for smoke_case in debian-full debian-remote arch-full arch-remote macos-full; do
  gh workflow run "installer-e2e-$smoke_case.yml" --ref main
done
```

### Debian 13 and Arch Linux (Docker)

From the repo root, with Docker and network access:

```sh
./tests/smoke_linux.sh debian-full
./tests/smoke_linux.sh debian-remote
./tests/smoke_linux.sh arch-full
./tests/smoke_linux.sh arch-remote
```

`just smoke-linux <case>` runs the same checks. Arch uses `archlinux:base` for
`linux/amd64` (requires emulation on ARM). On ARM Docker hosts, the disposable
container disables pacman's x86 syscall filter because emulation cannot load it.
Only container setup updates Arch before recording the baseline, not the installer.

Run from a Git checkout. The container mounts a read-only snapshot of tracked
installer files, including local edits but excluding untracked state.
Each case installs twice from a checkout and checks packages, Stow links, and an unrelated home file.
Full also checks Rust in a fresh Zsh; remote checks the apt or pacman package set and that Brew and language toolchains stay absent.

### macOS (hosted CI or local Tart VM)

Both environments run `tests/smoke_macos_runner.sh`: bootstrap from a local clone
source, rerun the installer from the resulting checkout, and check Homebrew and
Rust packages, Stow links, preferences, and file preservation after each run.
Neither mode needs GitHub access for the clone.

Hosted CI runs the suite in a temporary home on `macos-15`, reusing the runner's
installed Homebrew and Command Line Tools. Locally, Tart boots a clean guest so
the same suite also exercises the tools dialog and Homebrew installation.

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
launcher prompts. The guest clones a snapshot of tracked working-tree files
without access to your host home or Git history. If you just added a file, use
`git add -N -- <path>` to include it in the snapshot.

The Tart launcher deletes the VM and retains logs under
`~/Library/Caches/dotfiles-macos-smoke/`; use Ctrl-C in the host terminal to cancel.
Downloaded OCI layers stay cached for reuse.

#### Optional manual checks

In a clean VM, test the README command against GitHub, an extracted archive,
Rust tools in a fresh interactive Zsh, or a Mac architecture not covered by the
runners. For optional SSH enrollment, use a disposable keychain and confirm the
key is registered and preserved on rerun.
