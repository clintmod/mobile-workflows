#!/usr/bin/env bash
# Works out which tools this job needs, and checks that the app's mise.toml has a version for each.
# Reads GEMS, JAVA and FRAMEWORK, the inputs of action.yml. Writes `needed`, and the version of each.
set -euo pipefail

needed=()
if [ "$GEMS" = true ]; then needed+=(ruby); fi
if [ "$JAVA" = true ]; then needed+=(java); fi
if [ "$FRAMEWORK" = true ]; then
  # The same test as kotlin_multiplatform? in fastlane/Fastfile. In these apps, Xcode runs Gradle to
  # build the shared code, so the Mac needs Java too.
  if [ -e iosApp ] && [ "$RUNNER_OS" = macOS ] && [ "$JAVA" != true ]; then needed+=(java); fi
  # The same test as react_native? in fastlane/Fastfile.
  if [ -f package.json ] && grep -q '"react-native"' package.json; then needed+=(node); fi
fi

if [ "${#needed[@]}" -eq 0 ]; then exit 0; fi

versions=$(mise ls --current --json)
missing=""
for tool in "${needed[@]}"; do
  version=$(jq --raw-output --arg tool "$tool" '.[$tool][0].version // empty' <<<"$versions")
  echo "$tool=$version" | tee -a "$GITHUB_OUTPUT"
  if [ -n "$version" ]; then continue; fi
  case $tool in
    ruby) example=3.4.13 ;;
    java) example=temurin-17.0.21+9 ;;
    node) example=24.24.0 ;;
  esac
  missing+=" $tool = \"$example\""
done

if [ -n "$missing" ]; then
  echo "::error file=mise.toml::This job needs a tool that isn't in the app's mise.toml. Add it under [tools], with the exact version your app uses, for example:$missing"
  exit 1
fi
echo "needed=${needed[*]}" >> "$GITHUB_OUTPUT"
