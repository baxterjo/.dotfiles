#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

# Check Bash syntax and lint each tracked shell script.
while IFS= read -r -d '' file; do
  # Skip paths deleted in the working tree but still in the index.
  if [[ ! -e $file && ! -L $file ]]; then
    continue
  fi

  "$BASH" -n "$file"
  shellcheck --shell=bash --severity=warning --external-sources "$file"
done < <(git ls-files -z -- '*.sh')
