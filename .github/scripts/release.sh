#!/usr/bin/env bash
set -euo pipefail

name="$(sed -n 's/^name:[[:space:]]*\([^[:space:]]*\).*/\1/p' pubspec.yaml | head -n 1)"

for tag in "$@"; do
  version="${tag##*-v}"
  if ! curl -fsS "https://pub.dev/api/packages/$name" > /dev/null 2>&1; then
    echo "::warning::$name is not on pub.dev yet. Publish $version by hand with 'flutter pub publish', then push the tag $tag by hand."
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
