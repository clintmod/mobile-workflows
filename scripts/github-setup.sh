#!/usr/bin/env bash
# Protects this repo, because every app runs what's in it. Safe to run again.
#   main:    changes need a pull request that includes the latest main, and a green check. Nobody can
#            force-push or delete it
#   candidate: only an admin can move it, because a demo app gives it the keys without an approval
#   v* tags: only an admin can create or move one, because apps run whatever it points at
#   v1.2.3:  once published, nobody can move or delete it. Only a major tag, like v1, moves
set -euo pipefail

repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)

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

# 15368 is GitHub Actions, so nothing else can report that check as passed. release-test comes from
# scripts/test-release.sh, which runs on a laptop.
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
      "strict_required_status_checks_policy": true,
      "required_status_checks": [
        {"context": "passed", "integration_id": 15368},
        {"context": "release-test"}]}}
  ]
}'

# 5 is the admin role.
rule "Only admins move candidate" '{
  "name": "Only admins move candidate", "target": "branch", "enforcement": "active",
  "bypass_actors": [{"actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always"}],
  "conditions": {"ref_name": {"include": ["refs/heads/candidate"], "exclude": []}},
  "rules": [{"type": "creation"}, {"type": "update"}, {"type": "deletion"}, {"type": "non_fast_forward"}]
}'

rule "Only admins create or move version tags" '{
  "name": "Only admins create or move version tags", "target": "tag", "enforcement": "active",
  "bypass_actors": [{"actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always"}],
  "conditions": {"ref_name": {"include": ["refs/tags/v*"], "exclude": []}},
  "rules": [{"type": "creation"}, {"type": "update"}, {"type": "deletion"}]
}'

# A separate rule, because an admin who can skip a rule skips all of it.
rule "Lock released versions" '{
  "name": "Lock released versions", "target": "tag", "enforcement": "active",
  "conditions": {"ref_name": {"include": ["refs/tags/v*.*.*"], "exclude": []}},
  "rules": [{"type": "deletion"}, {"type": "update"}]
}'
