# mobile-workflows

Reusable GitHub Actions pipelines for Flutter apps. The platform team maintains one copy here, and each app points at a version.

See it in use: [mobile-demo-app](https://github.com/clintmod/mobile-demo-app).

## Using it

```yaml
# .github/workflows/check.yml in the app
on: pull_request
permissions:
  contents: read
jobs:
  flutter:
    uses: clintmod/mobile-workflows/.github/workflows/flutter-check.yml@v1
```

| Template | What it does |
|---|---|
| [flutter-check.yml](.github/workflows/flutter-check.yml) | Secret scan, format, analysis, sharded tests, the app's `fastlane/Fastfile_test.rb` if it has one, and a debug build of each platform. Needs no secrets, so it's safe on pull requests from forks |
| [flutter-release.yml](.github/workflows/flutter-release.yml) | Signed builds, proof of origin, approval, then TestFlight and Play internal testing |

## How a release works

```mermaid
flowchart LR
  V[One build number] --> B[Build and sign] --> A[Attest] --> R{Approval} --> C[Verify] --> S[TestFlight and Play]
```

- **Built once.** The file that was signed is the file that ships. Nothing is rebuilt after approval.
- **Verified before upload.** The upload job checks that the file was built by this template, from this commit. A changed file stops the release.
- **No job can both sign and ship.** Build jobs get the signing keys. Upload jobs get the store login.
- **One build number for both platforms.** It's a timestamp, so it always goes up and nobody has to manage a counter.

## Choices and tradeoffs

| Choice | Why | The cost |
|---|---|---|
| Build steps live in each app's Fastfile, not in the YAML | They run the same on a laptop, and moving to another CI is a small job | A little repetition between apps. With several apps, share the lanes too, using `import_from_git` |
| Apps point at `@v1`, a tag that moves | A fix reaches every app on its next run | A bad release reaches every app too. Apps that need more control can pin `@v1.0.0` or a commit |
| Third-party actions are pinned to a commit | A hijacked tag can't change what runs here | Updates come as pull requests from Dependabot |
| Apps require one check, named `passed` | Jobs can be added or renamed without touching each app's branch protection | You open the run to see which job failed |
| Debug builds on every pull request | Compile errors show up before merge | Two more jobs, one of them on a Mac |

## Not included

- **Promotion to production.** Releases stop at the testing tracks.
- **SAST and dependency scans.** They'd be extra jobs in `flutter-check.yml`, added to the `needs` list of `passed`.
- **GitHub Enterprise Server.** `$/`, which reaches the actions in this repo, only works on github.com and Enterprise Cloud.

## Releasing a new version

```sh
git tag v1.0.1 && git push origin v1.0.1   # never moves
git tag -f v1 && git push -f origin v1     # moves to the latest compatible version
```

A change that makes apps edit their files is a new major version, `v2`.
