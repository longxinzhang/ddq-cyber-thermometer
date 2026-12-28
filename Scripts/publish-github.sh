#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO_NAME="${GITHUB_REPO_NAME:-ddq-cyber-thermometer}"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$ROOT_DIR/Info.plist")"
TAG="v$VERSION"
TITLE="DDQ's Cyber Thermometer $TAG"
DMG="$ROOT_DIR/dist/DDQs-Cyber-Thermometer-$VERSION.dmg"
DMG_SHA="$DMG.sha256"
ZIP="$ROOT_DIR/dist/DDQs-Cyber-Thermometer-$VERSION.app.zip"
ZIP_SHA="$ZIP.sha256"

cd "$ROOT_DIR"

if ! gh auth status >/dev/null 2>&1; then
  echo "GitHub CLI is not logged in. Run: gh auth login" >&2
  exit 1
fi

if gh release view "$TAG" >/dev/null 2>&1; then
  echo "$TAG is already published. Bump CFBundleShortVersionString before releasing." >&2
  exit 1
fi
if ! grep -Fqx "# $TITLE" RELEASE_NOTES.md; then
  echo "Update RELEASE_NOTES.md for $TAG before releasing." >&2
  exit 1
fi

"$ROOT_DIR/Scripts/package-dmg.sh" >/dev/null
(
  cd "$ROOT_DIR/dist"
  shasum -a 256 -c "$DMG_SHA" "$ZIP_SHA"
)

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git init
  git branch -M main
fi

git add .
if ! git diff --cached --quiet; then
  git commit -m "Prepare $TAG release"
fi

if git show-ref --verify --quiet "refs/tags/$TAG"; then
  if [ "$(git rev-list -1 "refs/tags/$TAG")" != "$(git rev-parse HEAD)" ]; then
    echo "Refusing to move existing tag $TAG." >&2
    exit 1
  fi
else
  git tag "$TAG"
fi

BRANCH="$(git branch --show-current)"
if [ -z "$BRANCH" ]; then
  BRANCH="main"
  git checkout -B "$BRANCH"
fi

if ! git remote get-url origin >/dev/null 2>&1; then
  if gh repo view "$REPO_NAME" >/dev/null 2>&1; then
    REMOTE_URL="$(gh repo view "$REPO_NAME" --json sshUrl -q .sshUrl)"
    git remote add origin "$REMOTE_URL"
  else
    gh repo create "$REPO_NAME" --public --source "$ROOT_DIR" --remote origin --push
  fi
fi

git push --atomic -u origin "$BRANCH" "refs/tags/$TAG"

gh release create "$TAG" "$DMG" "$DMG_SHA" "$ZIP" "$ZIP_SHA" \
  --verify-tag --latest --title "$TITLE" --notes-file RELEASE_NOTES.md

REPO_FULL="$(gh repo view --json nameWithOwner -q .nameWithOwner)"
PAGES_PAYLOAD="$(mktemp)"
printf '{"source":{"branch":"%s","path":"/docs"}}' "$BRANCH" > "$PAGES_PAYLOAD"
gh api --method POST "repos/$REPO_FULL/pages" --input "$PAGES_PAYLOAD" >/dev/null 2>&1 \
  || gh api --method PATCH "repos/$REPO_FULL/pages" --input "$PAGES_PAYLOAD" >/dev/null 2>&1 \
  || true
rm -f "$PAGES_PAYLOAD"

echo "Repository: https://github.com/$REPO_FULL"
echo "Release: https://github.com/$REPO_FULL/releases/tag/$TAG"
echo "Pages: https://$(echo "$REPO_FULL" | cut -d/ -f1).github.io/$(echo "$REPO_FULL" | cut -d/ -f2)/"
