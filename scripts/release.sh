#!/usr/bin/env bash
# Publishes a version of the templates. It always tags the tip of main on GitHub, whatever is
# checked out here, and only if the checks passed on that commit.
#
#   scripts/release.sh v1.4.0 notes.md
set -euo pipefail

fail() { echo "$1" >&2; exit 1; }

version=${1:-} notes=${2:-}
[[ $version =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Usage: mise run release v1.4.0 notes.md"
[ -s "$notes" ] || fail "Write the release notes in a file first"

repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
git fetch --quiet --tags --force origin main
commit=$(git rev-parse origin/main)
major=${version%%.*}

latest=$(git tag --list "$major.*.*" | sort -V | tail -1)
[ "$(printf '%s\n' "$latest" "$version" | sort -V | tail -1)" = "$version" ] && [ "$latest" != "$version" ] ||
  fail "$version isn't newer than $latest"

result=$(gh api "repos/$repo/commits/$commit/check-runs?check_name=lint" --jq '.check_runs[0].conclusion')
[ "$result" = success ] || fail "The lint check on main hasn't passed (${result:-not run})"

git tag --annotate "$version" "$commit" --message "$version"
git tag --annotate --force "$major" "$commit" --message "Latest $major release ($version)"
git push --quiet origin "$version"
gh release create "$version" --repo "$repo" --verify-tag --title "$version" --notes-file "$notes" --latest
git push --quiet --force origin "refs/tags/$major" # last, so apps on it never see a half-made release
echo "$version and $major are at $(git log -1 --format='%h %s' "$commit")"
