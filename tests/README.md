# Installer tests

## Local checks

From the repo root, run `just test` (or `just`) for all local checks.
Run `just --list` to see individual recipes, or invoke the scripts in `tests/` directly without Just.

```sh
just check-shell
just test-manifest
just test-bootstrap
just test-install
```

## Smoke tests

Real installs are opt-in. Use disposable environments, not your working account.

### Linux (Docker)

From the repo root, with Docker and network access:

```sh
just smoke-linux ubuntu-full
just smoke-linux ubuntu-remote
just smoke-linux debian-remote
```

Use a checkout or archive without secrets: the container can read the mount.
Each case installs twice and checks packages, Stow links, and an unrelated home file.
Full also checks Rust in a fresh Zsh; remote checks the apt package set and that Brew and language toolchains stay absent.

### macOS (local, full only)

Use an Apple Silicon Mac with macOS 13 or later, working Git, current [Tart](https://tart.run/quick-start/) (`brew install tart`), network access, and at least 100 GiB free.
From the repo root, run:

```sh
just smoke-macos  # Tart's Tahoe vanilla image
just smoke-macos --image ghcr.io/cirruslabs/macos-sequoia-vanilla:latest
just smoke-macos --ipsw /path/to/restore.ipsw
```

The command boots one disposable VM and opens its GUI.
Account for any other macOS guests on the machine under the applicable Apple license; the script only manages its own VM.

1. The default image logs in as `admin` automatically. With `--image`, use a trusted OCI image with a local admin and auto-login configured. With `--ipsw`, create a local admin in Setup Assistant without signing into an Apple Account or installing developer tools.
2. Open guest Terminal and paste the command printed by the host.
3. Finish the Command Line Tools dialog, press Enter in guest Terminal, choose `2` (HTTPS), and enter the guest password if sudo prompts.

The default image, `ghcr.io/cirruslabs/macos-tahoe-vanilla:latest`, skips Setup Assistant but not the installer prompts.
The guest must not already have Command Line Tools or Homebrew.
Tart's vanilla image has known `admin` / `admin` credentials and passwordless sudo; keep it disposable and use the Apple restore path to test stock macOS defaults.
The clone keeps the image's guest disk size; choose a larger OCI image or use `--ipsw` if the guest runs out of space.
The clone is deleted after the run, but downloaded image layers remain in `~/Library/Caches/dotfiles-macos-smoke/image-tart/cache` for reuse.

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
