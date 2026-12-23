#!/usr/bin/env bash
# Publishes a version of the templates. It always tags the tip of main on GitHub, whatever is
# checked out here, and only if the checks passed on that commit. If it stops halfway, run it again.
#
#   scripts/release.sh v1.2.3 notes.md
set -euo pipefail

fail() { echo "$1" >&2; exit 1; }

version=${1:-} notes=${2:-}
[[ $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Usage: mise run release v1.2.3 notes.md"
[ -s "$notes" ] || fail "Write the release notes in a file first"

repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
git fetch --quiet --tags --force origin main
commit=$(git rev-parse origin/main)
major=${version%%.*}

result=$(gh api "repos/$repo/commits/$commit/check-runs?check_name=lint" --jq '.check_runs[0].conclusion')
[ "$result" = success ] || fail "The lint check on main hasn't passed (${result:-not run})"

if [ "$(git rev-parse --quiet --verify "$version^{commit}")" = "$commit" ] &&
  ! gh release view "$version" --repo "$repo" >/dev/null 2>&1; then
  echo "Finishing $version, which has a tag but no release"
else
  # Newer than every version, not only this major: the tip of main is never code for an older one.
  latest=$(git tag --list 'v*.*.*' | sort -V | tail -1)
  [ "$latest" != "$version" ] && [ "$(printf '%s\n' "$latest" "$version" | sort -V | tail -1)" = "$version" ] ||
    fail "$version isn't newer than $latest"
  git tag --annotate "$version" "$commit" --message "$version"
fi

git push --quiet origin "refs/tags/$version" || {
  git tag --delete "$version" >/dev/null # or the next try would think it's published
  fail "Couldn't push $version. Nothing was published"
}
gh release create "$version" --repo "$repo" --verify-tag --title "$version" --notes-file "$notes" --latest

# Last, so apps on it never see a half-made release
git tag --annotate --force "$major" "$commit" --message "Latest $major release ($version)" >/dev/null
git push --quiet --force origin "refs/tags/$major"
echo "$version and $major are at $(git log -1 --format='%h %s' "$commit")"
