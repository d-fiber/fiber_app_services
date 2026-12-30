#!/usr/bin/env bash
set -euo pipefail

# Usage: check_score.sh <pana JSON report> <maximum missing points> <event name>
#
# On a pull request, pana checks the repository URL against the pubspec of
# main. A pull request that renames the package can't pass that check before
# it's merged, so the 10 points of "Provide a valid `pubspec.yaml`" are
# allowed to be missing on a pull request, and only when the repository check
# is the one issue of that subsection and names this package. On a push to
# main the full threshold applies.

report="$1"
maximum="$2"
event="$3"

name="$(sed -n 's/^name:[[:space:]]*\([^[:space:]]*\).*/\1/p' pubspec.yaml | head -n 1)"
granted="$(jq '[.report.sections[].grantedPoints] | add' "$report")"
total="$(jq '[.report.sections[].maxPoints] | add' "$report")"
missing=$((total - granted))
echo "pana: $granted of $total points, $missing missing."
jq -r '.report.sections[] | select(.grantedPoints < .maxPoints) | .summary' "$report"

pubspec="$(jq -r '.report.sections[] | select(.id == "convention") | .summary' "$report" \
  | awk '/^### / { inside = ($0 == "### [x] 0/10 points: Provide a valid `pubspec.yaml`") } inside')"
issues="$(grep -c '^<summary>$' <<< "$pubspec" || true)"
reason="$(grep -A1 '^<summary>$' <<< "$pubspec" | sed -n 2p || true)"
renamed=false
if [[ "$issues" -eq 1 && "$reason" == "Failed to verify repository URL." ]] \
  && grep -qxF "*Repository has no matching \`pubspec.yaml\` with \`name: $name\`.*" <<< "$pubspec"; then
  renamed=true
fi

allowed="$maximum"
if [[ "$event" == "pull_request" && "$renamed" == true ]]; then
  allowed=$((maximum + 10))
  echo "The repository on main has no pubspec named $name yet: its 10 points may be missing on this pull request."
fi

if [[ "$missing" -gt "$allowed" ]]; then
  echo "$missing points are missing, more than the $allowed allowed." >&2
  exit 1
fi
echo "$missing points are missing, within the $allowed allowed."
