# Decisions

## Choices and tradeoffs

| Choice | Why | The cost |
|---|---|---|
| iOS and Android are separate pipelines, with a thin one on top for Flutter, React Native and Kotlin Multiplatform | A problem on one platform doesn't hold up the other, and a native app only sees its own steps | The two files are alike, so a change to one often belongs in the other |
| Checks and build steps are Fastlane lanes, not YAML | They run the same on a laptop, and another CI could run them as they are | One more tool to know, and every job installs Ruby and Fastlane, which takes about 10 seconds. Only the lanes would move: approvals, environments and proof of origin are GitHub's, and would have to be rebuilt |
| The lanes and Fastlane come from the same commit as the workflow | They always match, and a Fastlane update is one tested pull request here | CI only takes CocoaPods from the app's `Gemfile`, so a Fastlane plugin has to be added here. On a laptop the lanes are a gem, and they can be a week behind |
| Apps run the pipelines on `main` | [One fix reaches every app](#why-the-apps-follow-main) | So does one mistake, and building an old commit again uses today's pipeline |
| CI gets Ruby, Java and Node from mise | One file in the app decides the versions, for CI and for laptops, so they can't drift apart. An app can move to a new Java by itself | One more tool that everything depends on. It's pinned to a version and a checksum. Xcode isn't in it, because it comes with GitHub's Mac. Neither is Flutter, because mise takes two minutes to unpack it on Linux and the Flutter action takes half a minute |
| Third-party actions are pinned to a commit | A hijacked tag can't change what runs here | Updates come as pull requests from Dependabot. It doesn't cover mise, Ruby, Java, Node, Flutter, Xcode or the scanners, so someone updates those by hand |
| Apps require one check, `flutter / passed` (`flutter` is the job name in `check.yml`) | Jobs can be added or renamed without touching each app's branch protection | You open the run to see which job failed |
| A known vulnerability fails the check | It gets fixed or ruled out before merge | A new report can block a pull request that didn't cause it |
| A release doesn't wait for Apple to process the build. A test does | Processing can take a while, and a Mac costs money the whole time | If Apple rejects the build afterwards, the release still says it shipped. The fix needs a new version |
| A pull request here runs the checks on the demo apps | The shared repo checks out each app and runs the new version on it, so nobody has to open a test branch in every app | Four Macs and about 10 minutes each time. If a demo app breaks by itself, changes here wait for the fix |
| A person starts the test release, with one command | Starting it from every pull request would give the signing keys to code nobody has read. It also doesn't need a token that can reach every app's repo | A pull request waits until someone runs it |
| React Native uses Swift Package Manager, not CocoaPods | It's the default since 0.89, and CocoaPods no longer takes new versions of libraries | An app that's still on CocoaPods has to move first |
| Kotlin Multiplatform's shared tests run twice, on Java and on an iOS simulator | iOS gets its own compiler, so code that passes on Android can still fail there | More time on a Mac |
| Debug builds on every pull request | Compile errors show up before merge | Two more jobs, one of them on a Mac |

## What gets cached

| Cache | Who reads it | Who saves it |
|---|---|---|
| Downloads: Gradle's libraries, Flutter, gems, npm and Dart packages, pods, Swift packages | Every job that builds | `main`. A pull request saves the small ones too, when it changes a lockfile |
| What Gradle and Xcode compiled | Checks only | `main` |

- **A signed build compiles the app itself.** Nothing checks that a file from a compile cache matches its source, so a bad one would end up on people's phones. A release turns Gradle's build cache off, and never gets Xcode's. It does read the downloads, and the copies of libraries that Gradle converted for Android, which have no checksum either. Only `main` can save those, so they come from reviewed code. The jobs that upload don't read a cache at all.
- **A pull request doesn't save its own Gradle or Flutter cache.** Only that pull request could read it, and at 1 to 2 GB each, a few of them push out what everyone else uses: GitHub keeps 10 GB for each repo. The cost is that a pull request that adds a library downloads that one library again on every push.
- **There's one Gradle cache for each app and platform,** not one for each job. Release builds find what the check on `main` saved.
- **Kotlin's compiler for iOS isn't cached.** Downloading it takes about as long as restoring 400 MB.
- **Flutter's Android build doesn't use Gradle's build cache.** It takes 12 seconds to restore 470 MB, and saves 9.
- **Gradle's configuration cache is off.** Flutter's plugin doesn't support it. For the others it saves 4 to 9 seconds, and to keep it between runs, every app would need another secret.
- **The simulator starts when the tests need it.** Its first start keeps a Mac with three processors busy for minutes. I tried starting it at the beginning of the job, and everything else slowed down so much that the job took longer.

The caching in `gradle/actions` is free for public repos. For private ones it's a free preview, and Gradle plans to charge large companies for it. Its `cache-provider: basic` setting stays free.

## Why the apps follow `main`

I used to pin each app to a commit of this repo. For a few apps that works. With ten, every fix needs a pull request in each one, and the app that skips a few is debugging a pipeline from three months ago.

Mobile only fixes forward anyway. Nobody can put an old version back on someone's phone, so every fix is a new build, and it should use the latest pipeline.

| | Pinned | On `main` |
|---|---|---|
| **A fix reaches an app** | When its update pull request merges | On its next run |
| **A bad change** | Hits the apps that merged it. Each one goes back by itself | Can hit every app. One revert fixes them all |
| **Building an old commit again** | Same pipeline as last time | Today's pipeline |

What makes it safer:

- **Every change is tested on real apps before it merges,** one of each kind. That includes [a real release](releasing.md#testing-a-release-before-you-merge), signed and uploaded to TestFlight.
- **A pull request has to include the latest `main`,** so what was tested is what merges.
- **A release is built once,** and that file is what ships. GitHub records which commit of the pipelines each run used, so a build can still be traced.
- **A merge here can reach every app's signing keys.** For one person, that's a pull request and green checks. A company should also require an approval from the platform team.

I'd still pin an app that has to freeze its pipeline, or when a security policy asks for it.

## What's pinned, and what isn't

At Levi's, a hosted runner image changed underneath us and broke builds nobody had touched. So everything that other people control is pinned. Our own pipelines aren't, and [that's on purpose](#why-the-apps-follow-main).

| Input | How |
|---|---|
| Other people's actions, scanner images | Commit or digest |
| These pipelines | **Not pinned.** Apps run `main` |
| Ruby, Java, Node | Exact version, kept in the app's `mise.toml` |
| mise | Exact version and checksum, kept here |
| Flutter, Xcode, Gradle | Exact version, kept in the app: `pubspec.yaml`, `.xcode-version`, and the Gradle wrapper, which also has a checksum |
| Dart and npm packages, gems, Android libraries | Exact version and checksum, kept in the app |
| Swift packages | Exact version and commit, kept in the app: `Package.resolved` |
| Pods | Exact version, kept in the app: `Podfile.lock`. Its checksums cover each pod's description, not its code |
| Kotlin's compiler for iOS | Exact version and checksum, kept in the app. The LLVM tools it downloads come with an exact version, but no checksum |
| React Native's own iOS frameworks | Exact version, the same as the npm package. No checksum |
| Fastlane and its gems | Exact version and checksum, kept here in `fastlane/Gemfile.lock` |
| Runner | OS version only. GitHub still updates what's inside it |
| Network | **Open.** A build can still download something nobody declared |

To close the last two, Android can build in a container pinned to a digest with the network off. iOS needs macOS, so it takes a Mac image you own, with Xcode baked in. At Levi's I built those with Packer and Tart. Until then, each release is built once and never rebuilt, so what was tested is what ships.
