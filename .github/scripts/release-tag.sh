#!/usr/bin/env bash
# Tags and releases the version in Cargo.toml at the exact commit the release workflow
# checked and published to crates.io. Never moves or overwrites an existing release tag.
set -euo pipefail

: "${RELEASE_SHA:?set RELEASE_SHA to the checked commit}"
if [[ "$(git rev-parse HEAD)" != "$RELEASE_SHA" ]]; then
  echo "Checkout does not match RELEASE_SHA" >&2
  exit 1
fi
VERSION=$(python3 .github/scripts/version.py current)
TAG="v$VERSION"

git fetch origin --tags
TAG_SHA=
if git show-ref --verify --quiet "refs/tags/$TAG"; then
  TAG_SHA=$(git rev-parse "$TAG^{commit}")
fi

# A failed API request must not pass for a missing release. Listing every page also finds
# drafts. The release exists when a push with the same version released first.
RELEASES=$(gh api --paginate 'repos/{owner}/{repo}/releases?per_page=100')
if jq -es --arg tag "$TAG" 'any(.[][]; .tag_name == $tag)' <<<"$RELEASES" >/dev/null; then
  if [[ -z "$TAG_SHA" ]]; then
    echo "Release $TAG exists without its tag; refusing to recreate it" >&2
    exit 1
  fi
  echo "Release $TAG already exists; nothing to do."
  exit 0
fi
# A run whose tag push succeeded can be rerun to finish the release.
if [[ -n "$TAG_SHA" && "$TAG_SHA" != "$RELEASE_SHA" ]]; then
  echo "Missing release for $TAG: rerun the release at $TAG_SHA, not $RELEASE_SHA" >&2
  exit 1
fi

PREV_TAG=$(git describe --tags --match 'v[0-9]*' --abbrev=0 "$RELEASE_SHA^" 2>/dev/null || true)
RANGE="$RELEASE_SHA"
if [[ -n "$PREV_TAG" ]]; then RANGE="$PREV_TAG..$RELEASE_SHA"; fi
NOTES_FILE=$(mktemp)
trap 'rm -f "$NOTES_FILE"' EXIT
{
  printf 'Commits since %s:\n\n' "${PREV_TAG:-the start}"
  git log --reverse --format='- %s (%h)' "$RANGE" --
} >"$NOTES_FILE"

if [[ -z "$TAG_SHA" ]]; then
  git config user.name "github-actions[bot]"
  git config user.email "github-actions[bot]@users.noreply.github.com"
  git tag -a "$TAG" "$RELEASE_SHA" -m "gjallar $TAG"
  git push origin "refs/tags/$TAG"
fi
gh release create "$TAG" --verify-tag --title "gjallar $TAG" --notes-file "$NOTES_FILE"
echo "Released $TAG"
