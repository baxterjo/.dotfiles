# Installer tests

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

### macOS (local, full only)

Use an Apple Silicon Mac with macOS 13 or later, working Git, current [Tart](https://tart.run/quick-start/) (`brew install tart`), network access, and at least 100 GiB free.
From the repo root, run:

```sh
./tests/smoke_macos.sh
# Or use a compatible local macOS restore image:
./tests/smoke_macos.sh --ipsw /path/to/restore.ipsw
```

The command creates one fresh VM from an Apple restore image and opens its GUI.
Account for any other macOS guests on the machine under the applicable Apple license; the script only manages its own VM.

1. In Setup Assistant, create a local admin without signing into an Apple Account or installing developer tools.
2. Open guest Terminal and paste the command printed by the host.
3. Finish the Command Line Tools dialog, press Enter in guest Terminal, choose `2` (HTTPS), and enter the guest password if sudo prompts.

The guest clones a snapshot of your working tree, not GitHub `main`.
It includes working copies of tracked files, including edits and deletions; use `git add -N -- <path>` to include a new file.
Untracked files, Git history, and your host home are not shared. Do not put secrets in tracked files.
The launcher uses its real clone flow, but the clone URLs are redirected locally; GitHub connectivity is not tested.

The smoke test passes if the full installer exits zero and the VM is deleted.
It does not rerun the installer or check packages, preferences, or optional SSH enrollment afterward.
Use Ctrl-C in the **host** terminal to cancel and clean up.
The host prints the log directory under `~/Library/Caches/dotfiles-macos-smoke/`; see `host.log` and `guest/guest.log`.
If cleanup fails, follow the exact recovery commands printed by the host.
After an uncatchable interruption, check the previous run's VM is stopped and deleted before removing the stale `active` lock in that cache directory.
