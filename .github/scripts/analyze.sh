#!/usr/bin/env bash
set -euo pipefail

# One dart analyze per folder and per nested package: a run over several roots can drop the
# diagnostics of the analyzer plugins and still pass, see d-fiber/fiber_lint#94.

contains_package() {
  git ls-files -- "$1" | grep -E '(^|/)pubspec\.yaml$' | grep -qv "^$1/pubspec\.yaml$"
}

visit() {
  local path="${1#./}"
  local prefix="$path/"
  [[ "$path" == "." ]] && prefix=""
  if [[ -d "$path" ]] && { contains_package "$path" || [[ -f "${prefix}pubspec.yaml" ]]; }; then
    local child
    for child in $(git ls-files -- "$path" | grep '\.dart$' | sed "s#^$prefix##" | cut -d/ -f1 | sort -u); do
      visit "$prefix$child"
    done
  else
    echo "dart analyze --fatal-infos $path"
    dart analyze --fatal-infos "$path"
  fi
}

visit "$1"
