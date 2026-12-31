# Using it in an app

- [Checking pull requests](#checking-pull-requests)
- [Releasing](#releasing)
- [Sharing the lanes](#sharing-the-lanes)
- [What each file does](#what-each-file-does)
- [What an app can run into](#what-an-app-can-run-into)

For promoting a build to production, see [releasing](releasing.md).

## Checking pull requests

```yaml
# .github/workflows/check.yml in the app
on:
  pull_request:
  push:
    branches: [main] # fills the caches, and a release needs a passing check here
permissions:
  contents: read
jobs:
  flutter: # or react-native, kotlin-multiplatform, ios or android, each with its own check, like ios-check.yml
    uses: clintmod/mobile-workflows/.github/workflows/flutter-check.yml@main
```

The app needs these first:

- **Any app:** a `mise.toml` with the tools it needs, under `[tools]`. CI installs them from there, at the same versions as a laptop. Every app needs `ruby` (a `.ruby-version` file works too), and everything but a native iOS app needs `java`, like `java = "temurin-17.0.21+9"`. If one is missing, the check says which. Then `Gemfile` and `Gemfile.lock`. `fastlane/Fastfile` and `Appfile`, and for iOS a `Matchfile`, like [these](https://github.com/clintmod/mobile-demo-flutter/tree/main/fastlane)
- **Flutter:** an exact Flutter version in `pubspec.yaml`, under `environment: flutter:`, and a committed `pubspec.lock`. For Android, a Gradle file that [signs with the key the pipeline passes in](https://github.com/clintmod/mobile-demo-flutter/blob/main/android/app/build.gradle.kts). Flutter's own template signs with a debug key
- **React Native:** version 0.87 or later, on Swift Package Manager. An exact `node` version in `mise.toml`, a committed `package-lock.json`, and `lint`, `typecheck` and `test` scripts in `package.json`. One Xcode project in `ios/`, with a shared scheme and a target that have the project's name. A Gradle file that [reads the version and the signing key](https://github.com/clintmod/mobile-demo-react-native/blob/main/android/app/build.gradle), because React Native's template signs with a debug key
- **Kotlin Multiplatform:** the folders that [Kotlin's project wizard](https://kmp.jetbrains.com) makes: the Android app in a module named `androidApp`, and one Xcode project in `iosApp/`, with a shared scheme and a target that have the project's name. Shared code in its own modules, with `withHostTest {}` so its tests run without a phone. `gradlew` next to `fastlane/`. The versions and the signing key work the same way as in the native apps below
- **Native iOS:** one Xcode project next to `fastlane/`, with a shared scheme and a target that have the project's name. Its version has to come from the `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` build settings, which is how Xcode sets up a new project. The pipeline passes those in, and numbers typed into `Info.plist` would ignore them. With Swift packages, commit `Package.resolved`. With CocoaPods, commit `Podfile.lock`, and put `gem "cocoapods", "~> 1.17"` in the `Gemfile`. Without the version, Bundler can go back to 1.10, because newer ones need an older `public_suffix` than Fastlane's
- **Native Android:** a module named `app`, with a Gradle file that [reads the version and the signing key](https://github.com/clintmod/mobile-demo-android/blob/main/app/build.gradle.kts)

To protect the app's repo and create its environments, run `mise run setup-app OWNER/APP flutter` here, with the job name from its `check.yml`.

On an existing app, expect the first check to fail. It scans the whole git history for secrets, and every lockfile for known vulnerabilities. Keep the old pipeline running next to this one until you trust it. That's how I moved the iOS and Android builds at Levi's.

## Releasing

```yaml
# .github/workflows/release.yml in the app
on:
  push:
    tags: ['v*'] # v1.0.1 releases version 1.0.1
permissions:
  contents: read
jobs:
  flutter: # or react-native or kotlin-multiplatform, with this same release.yml. A native app uses ios-release.yml or android-release.yml
    uses: clintmod/mobile-workflows/.github/workflows/release.yml@main
    permissions:
      contents: write # writes down which build shipped, in a GitHub Release
      id-token: write # signs the proof of origin
      attestations: write
    with:
      upload-android: false # build and scan it, but don't send it. For a native app, it's upload: false
    secrets:
      MATCH_PASSWORD: ${{ secrets.MATCH_PASSWORD }}
      # ...and the others below, each passed by name
```

Keep the release secrets in two GitHub environments, not in the repo's own secrets. Both should only allow `v*` tags, and `beta` should also ask for approval. Let only admins create those tags: git can tag any commit, and a tag is what unlocks the signing keys.

**Create the environments before the first release.** GitHub makes a missing one by itself, with no approval and no limit on tags.

| Secret | Environment | Needed for |
|---|---|---|
| `MATCH_PASSWORD` | signing | iOS |
| `MATCH_GIT_PRIVATE_KEY` or `MATCH_GIT_BASIC_AUTHORIZATION` | signing | iOS: reading the certificates repo |
| `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` | signing | Android |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (base64) | beta | TestFlight. Use a key with only the **Developer** role, which can upload a build but can't release it. A key that can also make certificates could sign and ship an app by itself |
| `PLAY_JSON_KEY` | beta | Play |
| `HIDE_FROM_LOGS` | signing | Optional. In a public repo, hides the name on the certificate from the logs. The signed app still contains it, so [delete those files](https://github.com/clintmod/mobile-demo-flutter/blob/main/.github/workflows/release.yml) after the upload |

The Flutter app has a [full example](https://github.com/clintmod/mobile-demo-flutter/blob/main/.github/workflows/release.yml) and [setup steps](https://github.com/clintmod/mobile-demo-flutter/blob/main/docs/setup.md).

## Sharing the lanes

In CI, the lanes and Fastlane come from the same commit of this repo as the workflow that runs them. An app can't end up with a new workflow and old lanes, and Fastlane gets updated once, [here](../fastlane/mobile_lanes.gemspec).

The app's own `Gemfile` is for laptops, except that CI takes CocoaPods from it. The lanes are a small gem, and it brings Fastlane with it:

```ruby
# Gemfile
gem "mobile_lanes", git: "https://github.com/clintmod/mobile-workflows", branch: "main"

# fastlane/Fastfile
require "mobile_lanes"
import MobileLanes::FASTFILE
```

An app keeps only what's its own: its ID in `Appfile`, and where its certificates live in `Matchfile`. That also says `readonly true`, because `match` makes new certificates by default. Only the `certificates` lane may. If one app needs something different, it replaces that lane with `override_lane` and still shares the rest. If it needs a Fastlane plugin, add that to [fastlane/Gemfile](../fastlane/Gemfile) here, because CI only takes CocoaPods from the app's.

The checks are lanes too, so a laptop can run what a pull request runs. The first word is left out for Flutter and React Native, which have one set of source files for both platforms:

| Lane | Flutter | React Native | Kotlin Multiplatform | Native |
|---|---|---|---|---|
| `lint` | Format and `flutter analyze` | The app's `lint` and `typecheck` scripts | | |
| `test` | `flutter test` | The app's `test` script | | |
| `ios debug_build`, `android debug_build` | A debug build | A debug build | | |
| `ios lint` | | | Swift format | Swift format |
| `ios test` | | | The shared tests and the app's own, on a simulator | The app's tests, on a simulator |
| `android test` | | | Android lint, the shared tests on Java, the app's own tests and a debug build | Android lint, tests and a debug build |

A laptop uses the commit in the app's `Gemfile.lock`. Dependabot moves it every week, or run `bundle update mobile_lanes`.

Every lane is [tested against stubs](../fastlane/test/Fastfile_test.rb) here, because a mistake would reach every app. CI fails if a line or branch of the Fastfile has no test. Each pull request here also runs the new workflows and lanes on the five demo apps, since a stub can't tell whether an app really builds. I started testing Fastfiles at Flowcast, then took it to Ally and Levi's.

## What each file does

| File | What it does |
|---|---|
| [flutter-check.yml](../.github/workflows/flutter-check.yml) | Format, analysis, sharded tests and a debug build of each platform |
| [react-native-check.yml](../.github/workflows/react-native-check.yml) | The app's own lint, type check and Jest tests, and a debug build of each platform |
| [kotlin-multiplatform-check.yml](../.github/workflows/kotlin-multiplatform-check.yml) | The shared tests on Java and on a simulator, Swift format, Android lint, each app's own tests, and a debug build of each |
| [ios-check.yml](../.github/workflows/ios-check.yml) | Format, and the tests on a simulator |
| [android-check.yml](../.github/workflows/android-check.yml) | Android lint, unit tests and a debug build |
| [scan-source.yml](../.github/workflows/scan-source.yml) | Part of every check: secret, SAST and dependency scans, workflow linting, and a test that the app's Fastlane setup loads, plus its own `fastlane/Fastfile_test.rb` if it has one. The checks need no secrets, so they're safe on pull requests from forks |
| [ios-release.yml](../.github/workflows/ios-release.yml) | A signed build, proof of origin, a MobSF scan of the finished app, approval, then TestFlight. Writes down the build number it shipped |
| [android-release.yml](../.github/workflows/android-release.yml) | The same steps, ending in Play internal testing |
| [release.yml](../.github/workflows/release.yml) | For Flutter, React Native and Kotlin Multiplatform: runs both of those with one build number |
| [promote.yml](../.github/workflows/promote.yml) | Sends a build that testers approved to the App Store and Play. Never rebuilds |
| [fastlane/Fastfile](../fastlane/Fastfile) | The lanes that the workflows run: the checks above, and `build`, `upload` and `promote` for both platforms |

## What an app can run into

- **CocoaPods works in native and Kotlin Multiplatform apps.** If there's a `Podfile` next to the Xcode project, the lanes run `pod install --deployment` and build the workspace. It fails if `Podfile.lock` is out of date. CocoaPods 1.17 also fails the dependency scan, because it needs an `activesupport` with a known vulnerability. The iOS demo's [Gemfile](https://github.com/clintmod/mobile-demo-ios/blob/main/Gemfile) shows how to get the fix before CocoaPods releases it. The app can have Swift packages too. Then Xcode reads the `Package.resolved` in the workspace, not the one in the project, so commit that one. Nothing here runs `pod install` for React Native, which leaves out most older apps until they [move to Swift Package Manager](https://reactnative.dev/blog/2026/12/09/react-native-0.89), which is the default since 0.89.
- **React Native's own iOS frameworks aren't checked against a checksum.** They're downloaded for the exact version in `package-lock.json`, but React Native's own command doesn't compare them with the checksums it publishes. The JavaScript packages are checked, by `npm ci`.
- **React Native apps have to use npm.** Yarn and pnpm have their own lockfiles, and nothing here reads those.
- **Kotlin 2.5 can't build for iOS on an Intel Mac.** CI runs on Apple Silicon, so only laptops are affected. The Kotlin Multiplatform demo stays on 2.4 for that reason.
- **One app ID, with no flavors or app extensions.** An app with those replaces the `build` lane with `override_lane`.
- **An Android app whose version code is already higher than a timestamp can't switch to them.** Play refuses a lower number, and date-based codes like `2026122301` are higher.
- **An App Store update needs "What's New" text,** in the app's `fastlane/metadata/en-US/release_notes.txt`.
- **Gradle dependencies are only scanned if the app keeps a checksum list,** `android/gradle/verification-metadata.xml`. Flutter and React Native don't make one. The Flutter demo shows how; the React Native one doesn't have it yet.
- **MobSF scans the signed app, but it can't follow the Dart code inside it.** It does check the permissions, the app's settings, the native code and SDKs, and how the binaries were compiled. Flutter turns Dart into machine code, so insecure Dart has to be caught in the source. The same goes for React Native, which compiles its JavaScript to Hermes bytecode. That's why rules for both are on the [roadmap](roadmap.md#later).
- **If this repo were private too, Bundler would need a token to install the lanes.** The workflows don't take one yet.
- **It doesn't run on GitHub Enterprise Server.** `$/`, which reaches the actions in this repo, only works on github.com and Enterprise Cloud.
