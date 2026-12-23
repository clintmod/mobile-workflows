# mobile-workflows

Reusable GitHub Actions pipelines for Flutter, native iOS and native Android apps. The platform team maintains one copy here, and each app points at a version.

I've built mobile pipelines at Levi Strauss, Ally Bank and Flowcast, and this is how I'd set one up from scratch today.

Three small example apps use them: [Flutter](https://github.com/clintmod/mobile-demo-flutter), [iOS](https://github.com/clintmod/mobile-demo-ios) and [Android](https://github.com/clintmod/mobile-demo-android). To see how an app connects, look at these files in the Flutter one:

| Look at | What it shows |
|---|---|
| [A real release](https://github.com/clintmod/mobile-demo-flutter/actions/runs/51417139298) | From a tag to TestFlight: built, signed, scanned, approved and uploaded |
| [check.yml](https://github.com/clintmod/mobile-demo-flutter/blob/main/.github/workflows/check.yml), [release.yml](https://github.com/clintmod/mobile-demo-flutter/blob/main/.github/workflows/release.yml), [promote.yml](https://github.com/clintmod/mobile-demo-flutter/blob/main/.github/workflows/promote.yml) | Each one calls the shared workflow for that step |
| [Fastfile](https://github.com/clintmod/mobile-demo-flutter/blob/main/fastlane/Fastfile) | Two lines that load the shared lanes |
| [Gemfile](https://github.com/clintmod/mobile-demo-flutter/blob/main/Gemfile) | Picks the version of the lanes |

| Docs | |
|---|---|
| [Using it](docs/using-it.md) | What an app needs, its secrets, and what each file does |
| [Releasing](docs/releasing.md) | How releases and promotions work, and what to do when one fails |
| [Decisions](docs/decisions.md) | What I chose, what it costs, and what's pinned |
| [Roadmap](docs/roadmap.md) | What I'd add next, including an artifact store, a MobSF server and a signing service |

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

- **Built once.** The file that was signed and tested is the file that ships. Nothing is rebuilt after approval.
- **No job can both sign and ship.** Build jobs get the signing keys, upload jobs get the store login, and scan jobs get neither.
- **Verified before upload.** The upload job checks that the file was built by this template, from this commit.
- **The finished app gets scanned,** not only the source. A high finding stops the release.
- **One pipeline per platform.** A Flutter app runs both side by side, with one build number.

[More about each of these](docs/releasing.md#what-a-release-guarantees)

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

That's the whole check for an app. [Using it](docs/using-it.md) covers what the app needs first, and how to call the release.

## Limits

- **Any `v*` tag unlocks the signing keys,** whichever workflow asks for them. Only admins can create one. A [signing service](docs/roadmap.md#3-a-signing-service) would close that.
- **It's set up for one person.** The same admin can tag a release and approve it. A company needs a [release team](docs/roadmap.md#next).
- **There's no hotfix path yet.** Every release comes from `main`.
- **Shipped builds aren't kept.** GitHub deletes them after 14 days, which is what the [artifact store](docs/roadmap.md#1-an-artifact-store-artifactory-or-nexus) is for.
- **Promotion hasn't run against the real stores.** The demo apps stay in beta, so only its lanes and checks are tested.
- **In a private repo, apps need GitHub Enterprise Cloud.** GitHub only offers proof of origin and approvals there, or in public repos. A company's own copy also has to change the repo name in the two verify steps.

Some limits only matter to certain apps, like flavors and app extensions. Those are in [using it](docs/using-it.md#what-an-app-can-run-into).
