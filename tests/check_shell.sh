#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
while IFS= read -r -d '' file; do
  "$BASH" -n "$file"
  shellcheck --shell=bash --severity=warning --external-sources "$file"
done < <(git ls-files -z -- '*.sh' dotfiles)
