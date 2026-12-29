#!/usr/bin/env bash
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$ROOT"

package="$1"
header=.github/header.txt
lines=$(wc -l < "$header" | tr -d ' ')
missing=0

while IFS= read -r file; do
  if ! head -n "$lines" "$file" | cmp -s - "$header"; then
    echo "missing or altered license header: $file" >&2
    missing=1
  fi
done < <(git ls-files "$package/*.dart" "$package/*.rs")

if [ "$missing" -eq 0 ]; then
  echo "every Dart and Rust file of $package carries the license header"
fi
exit "$missing"
