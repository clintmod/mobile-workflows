#!/usr/bin/env bash
# Creates the GitHub Release for this tag, with the build number in it. In one step, so it works
# with immutable releases, where nobody can change the number later.
set -euo pipefail

if recorded=$(gh release download "$GITHUB_REF_NAME" --pattern build-number.txt --output - 2>/dev/null); then
  [ "$recorded" = "$BUILD_NUMBER" ] && exit 0 # the other platform got here first
  echo "::error::$GITHUB_REF_NAME already shipped build $recorded, not $BUILD_NUMBER."
  exit 1
fi

echo "$BUILD_NUMBER" >build-number.txt
gh release create "$GITHUB_REF_NAME" build-number.txt --verify-tag --prerelease \
  --title "$GITHUB_REF_NAME" --generate-notes --notes "Build $BUILD_NUMBER"
