# mobile-workflows

Reusable GitHub Actions pipelines for Flutter, native iOS and native Android apps. The platform team maintains one copy here, and each app points at a version.

I've built mobile pipelines at Levi Strauss, Ally Bank and Flowcast, and this is how I'd set one up from scratch today.

Three small apps use them: [Flutter](https://github.com/clintmod/mobile-demo-flutter), [iOS](https://github.com/clintmod/mobile-demo-ios) and [Android](https://github.com/clintmod/mobile-demo-android). To see how an app connects, look at these files in the Flutter one:

| Look at | What it shows |
|---|---|
| [A real release](https://github.com/clintmod/mobile-demo-flutter/actions/runs/51388237029) | From a tag to TestFlight in 8 minutes: built, signed, scanned, approved and uploaded |
| [check.yml](https://github.com/clintmod/mobile-demo-flutter/blob/main/.github/workflows/check.yml), [release.yml](https://github.com/clintmod/mobile-demo-flutter/blob/main/.github/workflows/release.yml), [promote.yml](https://github.com/clintmod/mobile-demo-flutter/blob/main/.github/workflows/promote.yml) | Each one calls the shared workflow for that step |
| [Fastfile](https://github.com/clintmod/mobile-demo-flutter/blob/main/fastlane/Fastfile) | Two lines that load the shared lanes |
| [Gemfile](https://github.com/clintmod/mobile-demo-flutter/blob/main/Gemfile) | Picks the version of the lanes |

## Where this comes from

| What's here | Where I learned it |
|---|---|
| Shared pipelines | At Levi's I moved the iOS and Android builds onto reusable workflows. I ran the old and new pipelines side by side until we trusted the new one |
| Parallel jobs and caching | At Levi's, 10 versions of the app built one after another took about 8 hours. I got them running in parallel, and a cached build down to about 5 minutes |
| Build once, then promote | At Flowcast, merging to `main` sent the App Store the same build QA had tested. Nothing was rebuilt |
| Timestamps as build numbers | I did this at Flowcast so parallel builds couldn't collide. At Levi's it replaced asking a server for the last number and adding one |
| Scanning the finished app | At Levi's I had MobSF scan the real app before QA got it. A high finding failed the build |
| Testing the Fastfile | I started this at Flowcast, then took it to Ally and Levi's |
| Pinning everything | At Levi's, a hosted runner image changed underneath us and broke builds nobody had touched |

## How a release works

```mermaid
flowchart TD
  T[Tag on main] --> V[One build number] --> B[Build and sign] --> A[Attest] --> M[Scan] --> R{Approval} --> C[Verify] --> S[TestFlight and Play internal testing]
  S --> N[Record the build number] --> P[Someone starts a promotion] --> Q{Approval} --> L[Same build, App Store and Play]
```

- **One pipeline per platform.** iOS and Android each have their own, with the same steps. A native app uses one. A Flutter app runs both side by side, with one version and one build number, so a problem on one side doesn't hold up the other.
- **Only from `main`.** The first job stops if the tagged commit was never merged. The tag is the version, and a Flutter app's `pubspec.yaml` has to match it.
- **Built once.** The file that was signed is the file that ships. Nothing is rebuilt after approval.
- **Verified before upload.** The upload job checks that the file was built by this template, from this commit. A changed file stops the release.
- **The finished app gets scanned.** MobSF opens the signed `.ipa` and `.aab`, so it sees what a source scan can't: what vendor SDKs add, the final permissions, how the binary was compiled. A high finding stops the release, except the missing signature MobSF always reports for an `.aab`. The build checks that one itself. The reports are saved with the run, so you can read them before you approve. To accept a finding, an app adds it to `mobsf-accepted.txt` with a reason. The source scan on pull requests has its own list, `.mobsf`.
- **No job can both sign and ship.** Build jobs get the signing keys. Upload jobs get the store login. Scan jobs get neither. The jobs that hold a store login don't read any cache, because caches aren't signed and a build could have changed one.
- **One build number for both platforms.** It's a timestamp, so it always goes up and nobody has to manage a counter.

## Using it

```yaml
# .github/workflows/check.yml in the app
on: pull_request
permissions:
  contents: read
jobs:
  flutter: # or ios, with ios-check.yml, or android, with android-check.yml
    uses: clintmod/mobile-workflows/.github/workflows/flutter-check.yml@<commit> # v3.1.0
```

The app needs these first:

- **Any app:** a Ruby version, in `mise.toml` or `.ruby-version`. `Gemfile` and `Gemfile.lock`. `fastlane/Fastfile` and `Appfile`, and for iOS a `Matchfile`, like [these](https://github.com/clintmod/mobile-demo-flutter/tree/main/fastlane)
- **Flutter:** an exact Flutter version in `pubspec.yaml`, under `environment: flutter:`, and a committed `pubspec.lock`. For Android, a Gradle file that [signs with the key the pipeline passes in](https://github.com/clintmod/mobile-demo-flutter/blob/main/android/app/build.gradle.kts). Flutter's own template signs with a debug key
- **Native iOS:** one Xcode project next to `fastlane/`, with a shared scheme and a target that have the project's name
- **Native Android:** a module named `app`, with a Gradle file that [reads the version and the signing key](https://github.com/clintmod/mobile-demo-android/blob/main/app/build.gradle.kts)

To protect the app's repo and create its environments, run `mise run setup-app OWNER/APP flutter` here, with the job name from its `check.yml`.

On an existing app, expect the first check to fail. It scans the whole git history for secrets, and every lockfile for known vulnerabilities.

| File | What it does |
|---|---|
| [flutter-check.yml](.github/workflows/flutter-check.yml) | Format, analysis, sharded tests and a debug build of each platform |
| [ios-check.yml](.github/workflows/ios-check.yml) | Format, and the tests on a simulator |
| [android-check.yml](.github/workflows/android-check.yml) | Android lint, unit tests and a debug build |
| [scan-source.yml](.github/workflows/scan-source.yml) | Part of every check: secret, SAST and dependency scans, workflow linting, and a test that the app's Fastlane setup loads, plus its own `fastlane/Fastfile_test.rb` if it has one. The checks need no secrets, so they're safe on pull requests from forks |
| [ios-release.yml](.github/workflows/ios-release.yml) | A signed build, proof of origin, a MobSF scan of the finished app, approval, then TestFlight. Writes down the build number it shipped |
| [android-release.yml](.github/workflows/android-release.yml) | The same steps, ending in Play internal testing |
| [release.yml](.github/workflows/release.yml) | For Flutter: runs both of those with one build number |
| [promote.yml](.github/workflows/promote.yml) | Sends a build that testers approved to the App Store and Play. Never rebuilds |
| [fastlane/Fastfile](fastlane/Fastfile) | The `build`, `upload` and `promote` lanes for both platforms, which the workflows run |

## Calling the release

```yaml
# .github/workflows/release.yml in the app
on:
  push:
    tags: ['v*'] # v1.0.1 releases version 1.0.1
permissions:
  contents: read
jobs:
  flutter: # or ios, with ios-release.yml, or android, with android-release.yml
    uses: clintmod/mobile-workflows/.github/workflows/release.yml@<commit> # v3.1.0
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

The demo app has a [full example](https://github.com/clintmod/mobile-demo-flutter/blob/main/.github/workflows/release.yml) and [setup steps](https://github.com/clintmod/mobile-demo-flutter/blob/main/docs/setup.md).

## Promoting to production

```yaml
# .github/workflows/promote.yml in the app
on:
  workflow_dispatch: # someone starts it, on the tag that passed testing
    inputs:
      ios: { type: boolean, default: true }
      android: { type: boolean, default: true }
      rollout: { default: "5", description: Percent of Android users }
permissions:
  contents: read
jobs:
  flutter:
    uses: clintmod/mobile-workflows/.github/workflows/promote.yml@<commit> # v3.1.0
    permissions:
      contents: write # marks the GitHub Release as the latest
    with:
      ios: ${{ inputs.ios }}
      android: ${{ inputs.android }}
      rollout: ${{ inputs.rollout }}
    secrets:
      ASC_KEY_ID: ${{ secrets.ASC_KEY_ID }}
      # ...and the other store logins
```

```sh
gh workflow run promote.yml --ref v1.0.2
gh workflow run promote.yml --ref v1.0.2 -f ios=false -f rollout=20 # later, to reach more Android users
```

It takes the store logins from a third environment, `production`. Create it first, and set it up like `beta`: only `v*` tags, and an approval. This Apple key needs the App Manager role, so it isn't the one in `beta`.

Turn on immutable releases in the app's settings too. Then nobody can change which build a version means after it ships.

| | How it goes out | To go further | If something's wrong |
|---|---|---|---|
| App Store | App Review, then a 7-day phased release | It's automatic | Pause it in App Store Connect |
| Play | To 5% of users | Run it again with a bigger `rollout` | Halt it in Play Console |

At Ally we also started Android at 5%.

Neither store can put an old version back on someone's phone. A feature flag can turn off what broke. Otherwise, ship a new version.

## Sharing the lanes

The lanes are a small gem in this repo. It brings Fastlane with it, so every app also gets the same Fastlane version.

```ruby
# Gemfile
gem "mobile_lanes", git: "https://github.com/clintmod/mobile-workflows", tag: "v3.1.0"

# fastlane/Fastfile
require "mobile_lanes"
import MobileLanes::FASTFILE
```

An app keeps only what's its own: its ID in `Appfile`, and where its certificates live in `Matchfile`. If one app needs something different, it replaces that lane with `override_lane` and still shares the rest.

Every lane is [tested against stubs](fastlane/test/Fastfile_test.rb) here, because a mistake would reach every app.

## Choices and tradeoffs

| Choice | Why | The cost |
|---|---|---|
| Build steps are Fastlane lanes, not YAML | They run the same on a laptop, and moving to another CI is a small job | One more tool to know |
| Apps get the lanes as a gem | `Gemfile.lock` pins the exact version, and Dependabot can update it. Fastlane's own `import_from_git` can only pin a tag or a branch | Each app has two versions to keep in step, this gem and the pipelines. Both use the same tag |
| Apps pin the workflows to a commit, with the version in a comment | What ran yesterday runs today, and every update is a pull request that gets tested first | A fix waits until each app merges its Dependabot pull request. `@v3`, a tag that moves, is there for apps that want fixes right away |
| Third-party actions are pinned to a commit | A hijacked tag can't change what runs here | Updates come as pull requests from Dependabot |
| Apps require one check, `flutter / passed` (`flutter` is the job name in `check.yml`) | Jobs can be added or renamed without touching each app's branch protection | You open the run to see which job failed |
| A known vulnerability fails the check | It gets fixed or ruled out before merge | A new report can block a pull request that didn't cause it |
| Debug builds on every pull request | Compile errors show up before merge | Two more jobs, one of them on a Mac |

## What's pinned, and what isn't

The aim is a hermetic build: only declared inputs, and nothing changes unless someone changes it. Hosted runners can't get all the way there, so this pins what it can.

| Input | How |
|---|---|
| Actions, these templates, scanner images | Commit or digest |
| Ruby, Flutter, Xcode, Gradle | Exact version, kept in the app: `mise.toml` or `.ruby-version`, `pubspec.yaml`, `.xcode-version`, and the Gradle wrapper, which also has a checksum |
| Java | Exact version, kept here. An app's `mise.toml` has to match it by hand |
| Dart packages, gems, Android libraries | Exact version and checksum, kept in the app |
| The shared lanes, and Fastlane itself | Exact version, in the app's `Gemfile.lock` |
| Runner | OS version only. GitHub still updates what's inside it |
| Network | **Open.** A build can still download something nobody declared |

To close the last two, Android can build in a container pinned to a digest with the network off. iOS needs macOS, so it takes a Mac image you own, with Xcode baked in. At Levi's I built those with Packer and Tart. Until then, each release is built once and never rebuilt, so what was tested is what ships.

## Limits

- **One app ID, with no flavors or app extensions.** An app with those replaces the `build` lane with `override_lane`.
- **In a private repo, apps need GitHub Enterprise Cloud.** GitHub only offers proof of origin and approvals there, or in public repos. A company's own copy also has to change the repo name in the two verify steps.
- **Promotion hasn't run against the real stores.** The demo apps stay in beta, so only its lanes and checks are tested.
- **An Android app whose version code is already higher than a timestamp can't switch to them.** Play refuses a lower number, and date-based codes like `2026122301` are higher.
- **An App Store update needs "What's New" text,** in the app's `fastlane/metadata/en-US/release_notes.txt`.
- **Gradle dependencies are only scanned if the app keeps a checksum list,** `android/gradle/verification-metadata.xml`. Flutter doesn't make one. The demo app shows how.
- **MobSF scans the signed app, but it can't follow the Dart code inside it.** It does check the permissions, the app's settings, the native code and SDKs, and how the binaries were compiled. Flutter turns Dart into machine code, so insecure Dart has to be caught in the source. That's why Dart rules are on the list above.
- **If this repo were private too, Bundler would need a token to install the lanes.** The workflows don't take one yet.
- **It doesn't run on GitHub Enterprise Server.** `$/`, which reaches the actions in this repo, only works on github.com and Enterprise Cloud.

## What I'd add next

**Next**
- **Test each change here against a real app.** The checks in this repo lint the workflows and test the lanes, but they don't run the workflows. For now, I point the demo app at a commit and run its checks before I publish a version.
- **Release notes in the stores.** Each release already gets a GitHub Release, with notes from the merged pull requests. They'd also go to TestFlight's "What to Test" and to Play.
- **Crash symbols,** saved with every release and sent to the crash tool. Without them a production crash can be unreadable, and they can't always be recreated later. At Ally I sent them to Dynatrace from CI.
- **More checks on the signed app.** MobSF looks for security problems. I'd also stop a release that has the wrong ID or certificate, asks for a new permission, or grows too much.

**Then**
- **Rollouts that stop themselves.** Watch the crash rate during a rollout, and halt it if the rate climbs.
- **A launch test on a simulator and an emulator.** It catches a build that compiles but crashes on start. It's slow, so it would run before a release, not on every pull request.
- **Security rules for Dart.** mobsfscan has none, and `flutter analyze` looks for bugs, not security holes. SonarQube and Snyk Code both have Dart rules, so I'd use whichever the company already pays for. Without either, I'd write a few Semgrep rules: certificate checks turned off, plain `http://` URLs, secrets passed in with `--dart-define`, tokens in `SharedPreferences`, and WebViews that run any JavaScript.
- **A security scan of the workflows,** with zizmor: script injection, loose permissions, unpinned actions.

**When there are more apps**
- **Pipeline metrics:** build time, failure rate, flaky tests, and time spent waiting for a Mac. They show what to fix next.
- **An SBOM for each release,** signed the same way as the builds.

## Releasing a new version

```sh
mise run release v1.2.3 notes.md
```

It tags the tip of `main`, never a branch, and only if the checks passed there. It also publishes the notes and moves the major tag, like `v3`. Only admins can create a version or move that tag, and nobody can move or delete an exact version. `mise run github` sets those rules.

A change that makes apps edit their files or settings is a new major version. `v3` was one: it renamed the release and promote workflows, so native apps can use them too. A new check that can fail an app is one too. v1.3.0 and v1.4.0 added checks in a minor version, and I wouldn't do that again.
