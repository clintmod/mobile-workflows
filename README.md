# mobile-workflows

Reusable GitHub Actions pipelines for Flutter, React Native, Kotlin Multiplatform, native iOS and native Android apps. The platform team maintains one copy here, and every app runs what's on `main`.

I've built mobile pipelines at Levi Strauss, Ally Bank and Flowcast, and this is how I'd set one up from scratch today. At Levi's, building 10 versions of the app one after another took about 8 hours. I got them running in parallel, and a cached build down to about 5 minutes.

Five small example apps use them: [Flutter](https://github.com/clintmod/mobile-demo-flutter), [React Native](https://github.com/clintmod/mobile-demo-react-native), [Kotlin Multiplatform](https://github.com/clintmod/mobile-demo-kotlin-multiplatform), [iOS](https://github.com/clintmod/mobile-demo-ios) and [Android](https://github.com/clintmod/mobile-demo-android). To see how an app connects, look at these files in the Flutter one:

| Look at | What it shows |
|---|---|
| [A real release](https://github.com/clintmod/mobile-demo-flutter/actions/runs/51422738554) | From a tag to TestFlight: built, signed, scanned, approved and uploaded |
| [check.yml](https://github.com/clintmod/mobile-demo-flutter/blob/main/.github/workflows/check.yml), [release.yml](https://github.com/clintmod/mobile-demo-flutter/blob/main/.github/workflows/release.yml), [promote.yml](https://github.com/clintmod/mobile-demo-flutter/blob/main/.github/workflows/promote.yml) | Each one calls the shared workflow for that step |
| [Fastfile](https://github.com/clintmod/mobile-demo-flutter/blob/main/fastlane/Fastfile) | Two lines that load the shared lanes |
| [Gemfile](https://github.com/clintmod/mobile-demo-flutter/blob/main/Gemfile) | Gets the same lanes on a laptop. CI doesn't use it |

| Docs | |
|---|---|
| [Using it](docs/using-it.md) | What an app needs, its secrets, and what each file does |
| [Releasing](docs/releasing.md) | How releases and promotions work, and what to do when one fails |
| [Decisions](docs/decisions.md) | What I chose, what it costs, and what's pinned |
| [Roadmap](docs/roadmap.md) | What I'd add next, including an artifact store, a MobSF server and a signing service |

## How a release works

```mermaid
flowchart TD
  T[Tag on main] --> V[One build number] --> B[Build and sign] --> A[Attest] --> M[Scan] --> R{Approval} --> C[Verify] --> S[TestFlight and Play internal testing]
  S --> N[Record the build number] --> P[Someone starts a promotion] --> Q{Approval} --> L[Same build, App Store and Play]
```

- **Built once.** The file that was signed and tested is the file that ships. Nothing is rebuilt after approval.
- **No release job can both sign and ship.** Build jobs get the signing keys, upload jobs get the store login, and scan jobs get neither.
- **Verified before upload.** The upload job checks that the file was built by this template, from this commit.
- **The finished app gets scanned,** not only the source. A high finding stops the release.
- **One pipeline per platform.** A Flutter, React Native or Kotlin Multiplatform app runs both side by side, with one build number.

[More about each of these](docs/releasing.md#what-a-release-guarantees)

## Using it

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

That's the whole check for an app. [Using it](docs/using-it.md) covers what the app needs first, and how to call the release.

## Limits

- **A bad merge here can reach every app,** because they all run `main`. [Decisions](docs/decisions.md#why-the-apps-follow-main) covers why I chose that, and what makes it safer.
- **Any `v*` tag unlocks the signing keys,** whichever workflow asks for them. Only admins can create one. A [signing service](docs/roadmap.md#3-a-signing-service) would close that.
- **It's set up for one person.** The same admin can tag a release and approve it. A company needs a [release team](docs/roadmap.md#next).
- **The key that promotes an iOS app is a strong one.** Submitting to the App Store takes Apple's App Manager role, which can do much more than submit. It stays in its own environment, behind an approval.
- **There's no hotfix path yet.** Every release comes from `main`.
- **Shipped builds aren't kept.** GitHub deletes them after 14 days, which is what the [artifact store](docs/roadmap.md#1-an-artifact-store-artifactory-or-nexus) is for.
- **Promotion hasn't run against the real stores.** The demo apps stay in beta, so only its lanes and checks are tested.
- **In a private repo, apps need GitHub Enterprise Cloud.** GitHub only offers proof of origin and approvals there, or in public repos. A company's own copy also has to change the repo name in the two verify steps.

Some limits only matter to certain apps, like flavors and app extensions. Those are in [using it](docs/using-it.md#what-an-app-can-run-into).
