# Handoff: implement the dotfiles installation revamp

Implement the approved plan in `plans/installation-revamp.md` in the dotfiles repository (`baxterjo/.dotfiles`). Read it and `AGENTS.md` first, then inspect the existing installers, Stow scripts, package inventories, tests, and CI. The plan is the source of truth; use your judgment on implementation details and carry the work through code, tests, and docs.

Follow the plan’s three-commit sequence:

1. **Inventory and validation.** Add `packages.list`, the Bash 3.2-compatible parser, and inventory/validation tests in CI. Migrate the existing inventory into the manifest without switching the live installers yet.
2. **Installer cutover.** Route `install.sh`, `install-remote.sh`, and the `dotfiles` launcher through the shared runner, including a side-effect-free `--list`. Preserve full setup’s declared Brew → apt → language-provider precedence and distinguish catalog misses from errors. Keep remote strictly apt-only: preflight candidates for all missing packages before installing any, and stow only tmux and Neovim. Share the Stow preflight with `stow.sh`. Add mocked end-to-end coverage, update the README, and replace the Kali test entry point with the opt-in Ubuntu smoke harness.
3. **Verification and maintenance.** Extend smoke coverage to Ubuntu 24.04 and Debian 13 remote installs, verify reruns, run mocked tests on Linux and macOS in CI, and document the macOS smoke checklist and manifest maintenance. Verify Brew names and Linux eligibility against the live catalog where possible; fix mappings in the manifest rather than hiding exceptions in the runner.

Keep each commit independently green with `bash -n`, ShellCheck, and the tests available at that point. Run real installer smoke tests only in disposable environments, not on the working host. If a target is unavailable, finish the harness and document exactly what wasn’t verified. Preserve unrelated work, including untracked files; stage only implementation files. Never add secrets or machine-specific settings to this public repo.

When done, report the commits, test results, smoke OS/architecture and outcomes, and any remaining verification gaps.
