#!/usr/bin/env bash
# Ships the demo apps to beta with a pull request's version of the pipelines, before it merges.
# The pull request can't merge until this passes. Nobody approves the uploads, so read the change
# first: running this gives it the keys that sign and upload the demo apps.
#
#   scripts/test-release.sh 31
#
# GitHub doesn't allow a variable in `uses:`, so the apps' test-pipelines.yml calls a branch with a
# fixed name, "candidate". This moves that branch to the pull request, then starts each app.
set -euo pipefail

apps=(mobile-demo-ios mobile-demo-android mobile-demo-flutter mobile-demo-react-native mobile-demo-kotlin-multiplatform)

fail() { echo "$1" >&2; exit 1; }

pr=${1:-}
[[ $pr =~ ^[0-9]+$ ]] || fail "Usage: mise run test-release 31"

repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
owner=${repo%%/*}
read -r commit state fork < <(gh pr view "$pr" --json headRefOid,state,isCrossRepository \
  --jq '"\(.headRefOid) \(.state) \(.isCrossRepository)"')
[ "$state" = OPEN ] || fail "Pull request $pr isn't open"
[ "$fork" = false ] || fail "Pull request $pr comes from a fork, so it can't have the keys. Copy it to a branch here first"

# Writes the result on the commit. Protect main asks for it.
report() {
  gh api --method POST "repos/$repo/statuses/$commit" -f context=release-test -f state="$1" -f description="$2" >/dev/null
  echo "$2"
}

# Prints the result once a run is over. A failed request is only tried again.
result_of() {
  local app=$1 run=$2 result=""
  until [ -n "$result" ]; do
    sleep 20
    result=$(gh run view "$run" --repo "$owner/$app" --json conclusion --jq .conclusion) || result=""
  done
  echo "$result"
}

files=$(gh pr diff "$pr" --name-only)
if ! grep -qE '^(\.github/workflows|actions|fastlane)/' <<<"$files"; then
  report success "Nothing here changes a release"
  exit
fi

# Signing prints the name on the certificate, and the demo apps' logs are public.
for app in "${apps[@]}"; do
  secrets=$(gh secret list --repo "$owner/$app" --env pipeline-test --json name --jq '.[].name')
  [ -n "$secrets" ] || fail "$app has no keys in its pipeline-test environment"
  if grep -qx MATCH_PASSWORD <<<"$secrets" && ! grep -qx HIDE_FROM_LOGS <<<"$secrets"; then
    fail "$app would print the name on the certificate. Add HIDE_FROM_LOGS to its pipeline-test environment"
  fi
done

report pending "Shipping the demo apps to beta"
branch="repos/$repo/git/refs"
gh api --method PATCH "$branch/heads/candidate" -f sha="$commit" -F force=true >/dev/null 2>&1 ||
  gh api --method POST "$branch" -f ref=refs/heads/candidate -f sha="$commit" >/dev/null

runs=()
for app in "${apps[@]}"; do
  url=$(gh workflow run test-pipelines.yml --repo "$owner/$app" --ref main | grep -oE 'https://[^ ]+/runs/[0-9]+') ||
    { report failure "Couldn't start $app"; exit 1; }
  echo "$app: $url"
  runs+=("${url##*/}")
done

failed=()
for i in "${!apps[@]}"; do
  app=${apps[$i]} run=${runs[$i]}
  result=$(result_of "$app" "$run")
  # Which version of the pipelines did it really use?
  used=$(gh api "repos/$owner/$app/actions/runs/$run" --jq '[.referenced_workflows[].sha] | unique | join(" ")')
  [ "$used" = "$commit" ] || result="it ran $used, not $commit"
  echo "$app: $result"
  [ "$result" = success ] || failed+=("$app")
done

[ "${#failed[@]}" -eq 0 ] || { report failure "Failed: ${failed[*]}"; exit 1; }
report success "${#apps[@]} demo apps shipped with this version"
