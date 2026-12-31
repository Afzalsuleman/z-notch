#!/usr/bin/env bash
# Makes the public version of the last commit on the local branch "public", on top of what is on GitHub: the same files, with
# GitHub's private address instead of the author's own. Assets stays exactly as it is on GitHub. Nothing is sent: scripts/publish.sh <github login> <github id> ["message"]
set -euo pipefail
cd "$(dirname "$0")/.."
login=${1:?github login}; id=${2:?github id}; message=${3:-$(git log -1 --format=%B)}
git fetch -q origin
export GIT_INDEX_FILE; GIT_INDEX_FILE="$(mktemp -d)/index"
git read-tree HEAD; git rm -r -q --cached --ignore-unmatch Assets
if git rev-parse -q --verify origin/main:Assets >/dev/null; then git read-tree --prefix=Assets/ origin/main:Assets; fi
tree=$(git write-tree)
export GIT_AUTHOR_NAME=$login GIT_COMMITTER_NAME=$login GIT_AUTHOR_EMAIL="$id+$login@users.noreply.github.com" GIT_COMMITTER_EMAIL="$id+$login@users.noreply.github.com"
parent=$(git rev-parse --verify origin/main)
commit=$(printf '%s\n' "$message" | git commit-tree "$tree" -p "$parent"); git update-ref refs/heads/public "$commit"
if git diff --name-only --diff-filter=d origin/main public | grep -E '^Assets/|\.(jpg|jpeg|png|mp4|mov|mp3|m4a|wav)$'; then echo "New media in the public branch, do not push."; exit 1; fi
echo "public is now $(git rev-parse --short public), $(git ls-tree -r --name-only public | wc -l | tr -d ' ') files"
