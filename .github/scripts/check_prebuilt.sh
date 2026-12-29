#!/usr/bin/env bash
set -euo pipefail

prebuilt="$1/native/prebuilt"
failed=0

for manifest in "$prebuilt"/*/manifest.json; do
  target="$(dirname "$manifest")"
  file="$target/$(jq -r .file "$manifest")"
  if [[ ! -f "$file" ]]; then
    echo "$manifest names $file, which is missing." >&2
    failed=1
    continue
  fi
  bytes="$(wc -c < "$file" | tr -d ' ')"
  sha="$(shasum -a 256 "$file" | cut -d' ' -f1)"
  if [[ "$bytes" != "$(jq -r .bytes "$manifest")" || "$sha" != "$(jq -r .sha256 "$manifest")" ]]; then
    echo "$file does not match $manifest: $bytes bytes, sha256 $sha." >&2
    failed=1
    continue
  fi
  echo "$file matches its manifest."
done

exit "$failed"
