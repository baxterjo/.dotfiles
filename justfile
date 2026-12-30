set positional-arguments

# Run all local checks without a real install.
test: check-shell test-manifest test-bootstrap test-install

# Check shell syntax and lint tracked scripts.
check-shell:
    bash tests/check_shell.sh

# Validate the package manifest and inventory.
test-manifest:
    bash tests/test_manifest.sh

# Test the standalone launcher with fixtures.
test-bootstrap:
    bash tests/test_bootstrap.sh

# Test installer behavior and Stow integration.
test-install:
    bash tests/test_install.sh

# Run a Docker smoke test: debian-full, debian-remote, arch-full, or arch-remote.
smoke-linux case:
    ./tests/smoke_linux.sh "$1"

# Run the macOS smoke test in Tart (optional: --image <OCI image> or --ipsw <path>).
smoke-macos *args:
    ./tests/smoke_macos.sh "$@"
