#!/usr/bin/env bash
# Sets up the protection an app's releases rely on. Safe to run again.
#   main:     changes need a pull request and a green check. Nobody can force-push or delete it
#   v* tags:  only an admin can create one, because a tag starts a release. Nobody can move or delete one
#   signing:  only a v* tag can use it
#   beta:     the same, and you must approve each release
#   production: the same as beta, for promoting to the public stores
#   pipeline-test: only main can use it, and nobody approves. For testing the pipelines on this app
#   releases: once published, nobody can change its files, which say what build a version is
#
#   setup-app.sh OWNER/APP JOB    JOB is the job name in the app's check.yml, like flutter or kotlin-multiplatform
set -euo pipefail

[ $# -eq 2 ] || { echo "Usage: $0 OWNER/APP JOB" >&2; exit 1; }
repo=$1 job=$2
me=$(gh api user --jq .id)

# Creates the rule, or updates it if it's already there.
rule() {
  local name=$1 settings=$2 id
  id=$(gh api "repos/$repo/rulesets" --jq ".[] | select(.name == \"$name\").id")
  if [ -n "$id" ]; then
    gh api --method PUT "repos/$repo/rulesets/$id" --input - <<<"$settings" >/dev/null
  else
    gh api --method POST "repos/$repo/rulesets" --input - <<<"$settings" >/dev/null
  fi
  echo "$repo: $name"
}

# 15368 is GitHub Actions, so nothing else can report the check as passed.
# No approvals: GitHub doesn't let you approve your own pull request. A team should ask for one.
rule "Protect main" '{
  "name": "Protect main", "target": "branch", "enforcement": "active",
  "conditions": {"ref_name": {"include": ["~DEFAULT_BRANCH"], "exclude": []}},
  "rules": [
    {"type": "deletion"},
    {"type": "non_fast_forward"},
    {"type": "pull_request", "parameters": {
      "required_approving_review_count": 0, "dismiss_stale_reviews_on_push": false,
      "require_code_owner_review": false, "require_last_push_approval": false,
      "required_review_thread_resolution": true, "allowed_merge_methods": ["squash"]}},
    {"type": "required_status_checks", "parameters": {
      "strict_required_status_checks_policy": false,
      "required_status_checks": [{"context": "'"$job"' / passed", "integration_id": 15368}]}}
  ]
}'

# 5 is the admin role.
rule "Only admins create version tags" '{
  "name": "Only admins create version tags", "target": "tag", "enforcement": "active",
  "bypass_actors": [{"actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always"}],
  "conditions": {"ref_name": {"include": ["refs/tags/v*"], "exclude": []}},
  "rules": [{"type": "creation"}]
}'

# A separate rule, because an admin who can skip a rule skips all of it.
rule "Lock version tags" '{
  "name": "Lock version tags", "target": "tag", "enforcement": "active",
  "conditions": {"ref_name": {"include": ["refs/tags/v*"], "exclude": []}},
  "rules": [{"type": "deletion"}, {"type": "update"}]
}'

# The rules above come first: they're what makes it safe to let a tag, or main, use the secrets.
# environment NAME SETTINGS tag|branch PATTERN
environment() {
  local name=$1 settings=$2 type=$3 pattern=$4 policies="repos/$repo/environments/$1/deployment-branch-policies" id
  local wanted=".type == \"$type\" and .name == \"$pattern\""
  gh api --method PUT "repos/$repo/environments/$name" --input - <<<"$settings" >/dev/null
  if [ -z "$(gh api "$policies" --jq ".branch_policies[] | select($wanted).id")" ]; then
    gh api --method POST "$policies" -f name="$pattern" -f type="$type" >/dev/null
  fi
  for id in $(gh api "$policies" --jq ".branch_policies[] | select($wanted | not).id"); do
    gh api --method DELETE "$policies/$id"
  done
  echo "$repo: $name is for the $type $pattern"
}

own_rules='"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}'
environment signing "{$own_rules}" tag 'v*'
environment pipeline-test "{$own_rules}" branch main
for name in beta production; do
  environment "$name" "{$own_rules, \"reviewers\": [{\"type\": \"User\", \"id\": $me}]}" tag 'v*'
done

gh api --method PUT "repos/$repo/immutable-releases" >/dev/null
echo "$repo: published releases can't be changed"
