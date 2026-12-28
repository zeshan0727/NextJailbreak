#!/usr/bin/env bash
# Puts a folder on its own branch, so every file has a direct link.
set -euo pipefail
FROM="$1"; BRANCH="$2"; T="$(mktemp -d)"; cp -R "$FROM/." "$T/"; cd "$T"
git init -q; git config user.name 'github-actions[bot]'; git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
git add -A -f; git commit -qm "Next Settings results for ${GITHUB_SHA::8}"
git push -q -f "https://x-access-token:$GH_TOKEN@github.com/$GITHUB_REPOSITORY" "HEAD:refs/heads/$BRANCH"
