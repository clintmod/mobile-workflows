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
| [flutter-check.yml](.github/workflows/flutter-check.yml) | Secret, SAST and dependency scans, format, analysis, sharded tests, the app's `fastlane/Fastfile_test.rb` if it has one, and a debug build of each platform. Needs no secrets, so it's safe on pull requests from forks |
| [flutter-release.yml](.github/workflows/flutter-release.yml) | Signed builds, proof of origin, approval, then TestFlight and Play internal testing |

## Calling the release

```yaml
# .github/workflows/release.yml in the app
on: workflow_dispatch
permissions:
  contents: read
jobs:
  flutter:
    uses: clintmod/mobile-workflows/.github/workflows/flutter-release.yml@v1
    permissions:
      contents: read
      id-token: write # signs the proof of origin
      attestations: write
    with:
      upload-android: false # TestFlight only
    secrets:
      MATCH_PASSWORD: ${{ secrets.MATCH_PASSWORD }}
      # ...and the others below, each passed by name
```

Keep the secrets in two GitHub environments, not in the repo's own secrets. `signing` should only allow `main`. `store` should also ask for approval.

| Secret | Environment | Needed for |
|---|---|---|
| `MATCH_PASSWORD` | signing | iOS |
| `MATCH_GIT_PRIVATE_KEY` or `MATCH_GIT_BASIC_AUTHORIZATION` | signing | iOS: reading the certificates repo |
| `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` | signing | Android |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (base64) | store | TestFlight |
| `PLAY_JSON_KEY` | store | Play |

The app's Fastfile needs `build` and `upload` lanes for each platform. The demo app has a [full example](https://github.com/clintmod/mobile-demo-app/blob/main/.github/workflows/release.yml) and [setup steps](https://github.com/clintmod/mobile-demo-app/blob/main/docs/setup.md).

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
| Apps point at `@v1`, a tag that moves | A fix reaches every app on its next run | A bad release reaches every app too. Apps that need more control can pin an exact version or a commit |
| Third-party actions are pinned to a commit | A hijacked tag can't change what runs here | Updates come as pull requests from Dependabot |
| Apps require one check, named `passed` | Jobs can be added or renamed without touching each app's branch protection | You open the run to see which job failed |
| A known vulnerability fails the check | It gets fixed or ruled out before merge | A new report can block a pull request that didn't cause it |
| Debug builds on every pull request | Compile errors show up before merge | Two more jobs, one of them on a Mac |

## What I'd add next

In this order:

1. **Security rules for Dart.** The SAST job covers the native code and settings, but mobsfscan has no Dart rules, and `flutter analyze` looks for bugs, not security holes. SonarQube and Snyk Code both have Dart rules, so I'd use whichever the company already pays for. Without either, I'd write a few Semgrep rules: certificate checks turned off, plain `http://` URLs, secrets passed in with `--dart-define`, tokens in `SharedPreferences`, and WebViews that run any JavaScript.
2. **A look inside the signed app before upload.** The release proves where the file came from, not what's in it. I'd stop it if the app is debuggable, has the wrong ID or certificate, asks for a new permission, or grows too much.
3. **A security scan of the workflows,** with zizmor: script injection, loose permissions, unpinned actions.
4. **A launch test on a simulator and an emulator.** It catches a build that compiles but crashes on start. It's slow, so it would run before a release, not on every pull request.
5. **An SBOM for each release,** signed the same way as the builds.

## Limits

- **Releases stop at the testing tracks.** Promotion to production isn't included.
- **Gradle dependencies aren't scanned.** That needs a lockfile, and Flutter doesn't make one for Android.
- **It doesn't run on GitHub Enterprise Server.** `$/`, which reaches the actions in this repo, only works on github.com and Enterprise Cloud.

## Releasing a new version

```sh
git tag v1.3.1 && git push origin v1.3.1   # never moves: a rule on the repo blocks it
git tag -f v1 && git push -f origin v1     # moves to the latest compatible version
```

A change that makes apps edit their files is a new major version, `v2`.
