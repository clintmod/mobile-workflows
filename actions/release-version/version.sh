#!/usr/bin/env bash
# Checks that this commit may be released, then writes its version and build number as outputs.
set -euo pipefail

fail() { echo "::error::$1"; exit 1; }

# A tag can point at any commit, so check that this one was merged.
git merge-base --is-ancestor "$GITHUB_SHA" "origin/$MAIN" ||
  fail "$GITHUB_REF_NAME isn't on $MAIN. Merge it first, then release."

# The tag is the version. Flutter also keeps one in pubspec.yaml, so the two have to match.
if [ "$GITHUB_REF_TYPE" = tag ]; then
  [[ $GITHUB_REF_NAME =~ ^v([0-9]+\.[0-9]+\.[0-9]+)$ ]] || fail "$GITHUB_REF_NAME isn't a version, like v1.0.2."
  version=${BASH_REMATCH[1]}
fi
if [ -f pubspec.yaml ]; then
  pubspec=$(sed -nE 's/^version: *([0-9]+\.[0-9]+\.[0-9]+).*/\1/p' pubspec.yaml)
  [ "${version:=$pubspec}" = "$pubspec" ] || fail "The tag is $GITHUB_REF_NAME, but pubspec.yaml says $pubspec."
fi
# A native app keeps no version, and a test has no tag. This one is never higher than a real one.
if [ "$TEST_RELEASE" = true ]; then version=${version:-0.0.1}; fi
[ -n "${version:-}" ] || fail "Run this on a version tag. Only a Flutter app has its version in a file."

# Seconds since 1970: always goes up, and fits both stores.
number=${BUILD_NUMBER:-$(date -u +%s)}
[[ $number =~ ^[0-9]+$ ]] || fail "The build number has to be a whole number, not $number."

# Building a version again would make a second build of it, which nobody has tested. The same
# number is fine: that's the other platform's half of this release.
if [ "$GITHUB_REF_TYPE" = tag ] && gh release view "$GITHUB_REF_NAME" >/dev/null 2>&1; then
  shipped=$(gh release download "$GITHUB_REF_NAME" --pattern build-number.txt --output - 2>/dev/null) || shipped=unknown
  [ "$shipped" = "$number" ] ||
    fail "$GITHUB_REF_NAME is already in beta, as build $shipped. Raise the version to release again."
fi

echo "version=$version" >>"$GITHUB_OUTPUT"
echo "build-number=$number" >>"$GITHUB_OUTPUT"
echo "Version **$version**, build **$number**" >>"$GITHUB_STEP_SUMMARY"
