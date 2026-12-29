#!/usr/bin/env bash
set -euo pipefail

folder_of() {
  local pubspec
  for pubspec in */pubspec.yaml; do
    if [[ "$(sed -n 's/^name:[[:space:]]*\([^[:space:]]*\).*/\1/p' "$pubspec" | head -n 1)" == "$1" ]]; then
      echo "${pubspec%/pubspec.yaml}"
      return
    fi
  done
  echo "No package is named $1." >&2
  exit 1
}

for tag in "$@"; do
  name="${tag%-v*}"
  version="${tag##*-v}"
  folder="$(folder_of "$name")"
  if grep -q '^publish_to:[[:space:]]*none' "$folder/pubspec.yaml"; then
    echo "$name is not published on pub.dev: its tag is pushed by hand."
    continue
  fi
  if curl -fsS "https://pub.dev/api/packages/$name/versions/$version" > /dev/null 2>&1; then
    echo "$name $version is already on pub.dev."
    continue
  fi

  git tag "$tag"
  git push origin "$tag"
  gh workflow run publish.yml --ref "$tag"

  run=""
  for _ in $(seq 1 30); do
    run="$(gh run list --workflow publish.yml --branch "$tag" --limit 1 --json databaseId --jq '.[0].databaseId // empty')"
    [[ -n "$run" ]] && break
    sleep 10
  done
  if [[ -z "$run" ]]; then
    echo "The publication of $tag did not start." >&2
    exit 1
  fi
  gh run watch "$run" --exit-status
done
