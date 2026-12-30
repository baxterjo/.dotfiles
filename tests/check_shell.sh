#!/usr/bin/env bash
# Check Bash syntax and run ShellCheck on tracked shell scripts present in the checkout.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

while IFS= read -r -d '' file; do
  # Skip paths deleted in the working tree but still in the index.
  if [[ ! -e $file && ! -L $file ]]; then
    continue
  fi

  "$BASH" -n "$file"
  shellcheck --shell=bash --severity=warning --external-sources "$file"
done < <(git ls-files -z -- '*.sh')
