# Decisions

## Choices and tradeoffs

| Choice | Why | The cost |
|---|---|---|
| iOS and Android are separate pipelines, with a thin one on top for Flutter, React Native and Kotlin Multiplatform | A problem on one platform doesn't hold up the other, and a native app only sees its own steps | The two files are alike, so a change to one often belongs in the other |
| Build steps are Fastlane lanes, not YAML | They run the same on a laptop, and another CI could run them as they are | One more tool to know. Only the lanes would move: approvals, environments and proof of origin are GitHub's, and would have to be rebuilt |
| Apps get the lanes as a gem | `Gemfile.lock` pins the exact version, and Dependabot can update it. Fastlane's own `import_from_git` can only pin a tag or a branch | Each app has two versions to keep in step, this gem and the pipelines. Both use the same tag |
| Apps pin the workflows to a commit, with the version in a comment | What ran yesterday runs today, and every update is a pull request that gets tested first | A fix waits until each app merges its Dependabot pull request. `@v3`, a tag that moves, is there for apps that want fixes right away |
| Third-party actions are pinned to a commit | A hijacked tag can't change what runs here | Updates come as pull requests from Dependabot. It doesn't cover Ruby, Java, Node, Flutter, Xcode or the scanners, so someone updates those by hand |
| Apps require one check, `flutter / passed` (`flutter` is the job name in `check.yml`) | Jobs can be added or renamed without touching each app's branch protection | You open the run to see which job failed |
| A known vulnerability fails the check | It gets fixed or ruled out before merge | A new report can block a pull request that didn't cause it |
| An upload doesn't wait for Apple to process the build | Processing can take a while, and a Mac costs money the whole time | If Apple rejects the build afterwards, the release still says it shipped. The fix needs a new version |
| A pull request here runs the checks on the demo apps | The shared repo checks out each app and runs the new version on it, so nobody has to open a test branch in every app | A Mac and about 6 minutes each time. If a demo app breaks by itself, changes here wait for the fix |
| React Native uses Swift Package Manager, not CocoaPods | It's the default since 0.89, and CocoaPods no longer takes new versions of libraries | An app that's still on CocoaPods has to move first |
| Kotlin Multiplatform's shared tests run twice, on Java and on an iOS simulator | iOS gets its own compiler, so code that passes on Android can still fail there | More time on a Mac |
| Debug builds on every pull request | Compile errors show up before merge | Two more jobs, one of them on a Mac |

## What's pinned, and what isn't

At Levi's, a hosted runner image changed underneath us and broke builds nobody had touched. So the aim here is a hermetic build: only declared inputs, and nothing changes unless someone changes it. Hosted runners can't get all the way there, so this pins what it can.

| Input | How |
|---|---|
| Actions, these templates, scanner images | Commit or digest |
| Ruby, Node, Flutter, Xcode, Gradle | Exact version, kept in the app: `mise.toml` or `.ruby-version`, `pubspec.yaml`, `.xcode-version`, and the Gradle wrapper, which also has a checksum |
| Java | Exact version, kept here. An app's `mise.toml` has to match it by hand |
| Dart and npm packages, gems, Android libraries | Exact version and checksum, kept in the app |
| Kotlin's compiler for iOS | Exact version and checksum, kept in the app. The LLVM tools it downloads come with an exact version, but no checksum |
| React Native's own iOS frameworks | Exact version, the same as the npm package. No checksum |
| The shared lanes, and Fastlane itself | Exact version, in the app's `Gemfile.lock` |
| Runner | OS version only. GitHub still updates what's inside it |
| Network | **Open.** A build can still download something nobody declared |

To close the last two, Android can build in a container pinned to a digest with the network off. iOS needs macOS, so it takes a Mac image you own, with Xcode baked in. At Levi's I built those with Packer and Tart. Until then, each release is built once and never rebuilt, so what was tested is what ships.
