#!/usr/bin/env bash
# Scans signed apps with MobSF and fails on a high finding.
#
#   scan.sh build/app.ipa build/app.aab
#
# Reports go to mobsf-reports/. To accept a finding, add its title and a reason to the app's
# mobsf-accepted.txt, one per line:   Title of the finding # why it's fine
set -euo pipefail

image=opensecurity/mobile-security-framework-mobsf:v4.7.1@sha256:1b45341273da0e3e520a979903b5c75a5814d165e31e3093fe20540ae70dec96
accepted=mobsf-accepted.txt
reports=mobsf-reports
url=http://127.0.0.1:${MOBSF_PORT:-8000}

key=$(openssl rand -hex 32) # only for this run
container=$(docker run --detach --rm --publish "127.0.0.1:${MOBSF_PORT:-8000}:8000" --env MOBSF_API_KEY="$key" "$image")
trap 'docker stop "$container" >/dev/null' EXIT

api() { curl --fail --silent --show-error --max-time 900 --header "Authorization: $key" "$url/api/v1/$1" "${@:2}"; }

for _ in $(seq 60); do
  curl --fail --silent --output /dev/null "$url/login/" && break
  sleep 2
done

mkdir -p "$reports"
failed=0
for app in "$@"; do
  name=$(basename "$app")
  echo "Scanning $name"
  hash=$(api upload --form "file=@$app" | jq --exit-status --raw-output .hash)
  api scan --data "hash=$hash" >/dev/null
  api report_json --data "hash=$hash" >"$reports/$name.json"
  api download_pdf --data "hash=$hash" >"$reports/$name.pdf"
  api scorecard --data "hash=$hash" >"$reports/$name.scorecard.json"

  # An empty or broken report must not count as a pass.
  jq --exit-status '.high | type == "array"' "$reports/$name.scorecard.json" >/dev/null || {
    echo "::error::MobSF didn't return a usable report for $name"
    exit 1
  }

  while IFS= read -r title; do
    # MobSF turns an .aab into an .apk to scan it, which drops the signature. Not a finding.
    # The build checks the signature instead.
    if [[ $name == *.aab && $title == "Missing Code Signing certificate" ]]; then
      echo "  skipped: $title (MobSF drops the signature when it converts an .aab)"
      continue
    fi
    if [ -f "$accepted" ] && reason=$(awk -v t="$title" 'index($0, t " # ") == 1 { print substr($0, length(t) + 4); found = 1; exit } END { exit !found }' "$accepted"); then
      echo "  accepted: $title ($reason)"
    else
      echo "::error::$name: $title"
      failed=1
    fi
  done < <(jq --raw-output '.high[].title' "$reports/$name.scorecard.json")
  jq --raw-output '"  high \(.high | length), warning \(.warning | length), score \(.security_score)"' "$reports/$name.scorecard.json"
done
exit "$failed"
