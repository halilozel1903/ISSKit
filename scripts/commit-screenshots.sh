#!/usr/bin/env bash
# Commits docs/screenshots as the author of the commit that CI is running on.
set -euo pipefail
git config user.name "$(git log -1 --format=%an)"
git config user.email "$(git log -1 --format=%ae)"
git add docs/screenshots
if git diff --cached --quiet; then
  echo "Screenshots unchanged"
else
  git commit -m "Update README screenshots [skip ci]"
  git push
fi
