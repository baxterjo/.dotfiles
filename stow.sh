#!/usr/bin/env bash
set -euo pipefail
# Link local configs without running any package installers.
repo=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=scripts/stow.sh
. "$repo/scripts/stow.sh"
stow_configs "$repo/stow"
