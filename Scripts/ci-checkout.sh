#!/usr/bin/env bash
# The repository uses SHA-256 object IDs, which actions/checkout@v4 cannot fetch.
# This does a shallow checkout of the commit being built with plain git.
set -euo pipefail
cd "${GITHUB_WORKSPACE:?}"
git config --global --add safe.directory "$GITHUB_WORKSPACE"
git init -q --object-format=sha256 .
git remote add origin "https://github.com/${GITHUB_REPOSITORY:?}.git" 2>/dev/null || true
if [ -n "${GH_TOKEN:-}" ]; then
  git config http.https://github.com/.extraheader "AUTHORIZATION: basic $(printf 'x-access-token:%s' "$GH_TOKEN" | base64 | tr -d '\n')"
fi
git fetch -q --depth 1 origin "${GITHUB_SHA:?}"
git checkout -q --force FETCH_HEAD
git config --unset-all http.https://github.com/.extraheader || true
git log -1 --oneline
