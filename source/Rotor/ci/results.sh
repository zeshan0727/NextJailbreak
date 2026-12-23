#!/usr/bin/env bash
# Puts the DEB, checks and test pictures on the results branch, so everything has a direct link.
set -euo pipefail
FROM="$1"; STATUS="$2"; T="$(mktemp -d)"; cp -R "$FROM/." "$T/"; echo "$STATUS sha=$GITHUB_SHA" > "$T/STATUS.txt"; cd "$T"
git init -q; git config user.name 'github-actions[bot]'; git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
git add -A -f; git commit -qm "Rotor results for ${GITHUB_SHA::8}"; git push -q -f "https://x-access-token:$GH_TOKEN@github.com/$GITHUB_REPOSITORY" "HEAD:refs/heads/${RESULTS:-build/rotor-results}"
