# Releasing

- [What a release guarantees](#what-a-release-guarantees)
- [Promoting to production](#promoting-to-production)
- [If something fails](#if-something-fails)
- [Changing the pipelines](#changing-the-pipelines)
  - [Testing a release before you merge](#testing-a-release-before-you-merge)
  - [Publishing a version](#publishing-a-version)

To set up an app's `release.yml`, see [using it](using-it.md#releasing).

## What a release guarantees

- **One pipeline per platform.** iOS and Android each have their own, with the same steps. A native app uses one. A Flutter, React Native or Kotlin Multiplatform app runs both side by side, with one version and one build number, so a problem on one side doesn't hold up the other.
- **Only from `main`.** The first job stops if the tagged commit was never merged. The tag is the version, and a Flutter app's `pubspec.yaml` has to match it.
- **Built once.** The file that was signed is the file that ships. Nothing is rebuilt after approval. I worked this way at Flowcast too: merging to `main` sent the App Store the same build QA had tested.
- **Verified before upload.** The upload job checks that the file was built by this template, from this commit. A changed file stops the release.
- **The finished app gets scanned.** MobSF opens the signed `.ipa` and `.aab`, so it sees what a source scan can't: what vendor SDKs add, the final permissions, how the binary was compiled. A high finding stops the release, except the missing signature MobSF always reports for an `.aab`. The build checks that one itself. The reports are saved with the run, so you can read them before you approve. At Levi's I had MobSF scan the real app before QA got it, and a high finding failed the build. To accept a finding, an app adds it to `mobsf-accepted.txt` with a reason. The source scan on pull requests has its own list, `.mobsf`.
- **No release job can both sign and ship.** Build jobs get the signing keys. Upload jobs get the store login. Scan jobs get neither. The jobs that hold a store login don't read any cache, because caches aren't signed and a build could have changed one.
- **One build number for both platforms.** It's a timestamp, so it always goes up and nobody has to manage a counter. At Levi's it replaced asking a server for the last number and adding one.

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
    uses: clintmod/mobile-workflows/.github/workflows/promote.yml@main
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

## If something fails

- **One job failed, for example a download timed out.** Use "Re-run failed jobs". It keeps the same build number, and the other platform isn't touched. "Re-run all jobs" makes a new build number, so it's refused once either platform has shipped that version. If the app deletes its signed iOS files after every run, as the Flutter app does, there's nothing left to upload again. Use "Re-run all jobs" if nothing has shipped, or raise the version if something has.
- **The scan found something.** Fix it, or accept it in `mobsf-accepted.txt` with a reason. Either way it's a new commit, so raise the version and tag again.
- **Testers found a bug.** Don't promote it. Fix it on `main` and release the next version.
- **It's already in production.** Pause or halt it in the store, as in the table above. Then turn the feature off or ship a new version.

## Changing the pipelines

Every app runs `main`, so a merge here reaches it on its next run. A pull request can't merge until it includes the latest `main`, the checks pass on every demo app, and a test release has worked.

- **If a change breaks the apps, revert it.** One revert fixes all of them.
- **A change can't ask apps to edit their files first.** Add the new way next to the old one, move the apps over, then remove the old one.
- **A new check that can fail an app starts as an input that's off.** One app turns it on, then the rest. Then it becomes the default, and the input goes away.

### Testing a release before you merge

The checks never sign or upload anything, so a change could pass them and still break every release. This runs the real thing:

```sh
mise run test-release 31 # the number of the pull request
```

It points the `candidate` branch at the pull request, and starts `test-pipelines.yml` in each demo app, which calls the pipelines on that branch. Then it writes the result on the pull request.

| App | What the test does |
|---|---|
| iOS | Signs, scans, uploads to TestFlight and waits for Apple to accept the build |
| Flutter | The same for iOS. Android is signed and scanned, but not uploaded until the Play account is verified |
| Android | Signs and scans. It has no Play listing |
| React Native, Kotlin Multiplatform | Signs and scans the Android half. The iOS half needs its Apple setup first |

- **Nobody approves it.** The keys are in an environment of their own, `pipeline-test`, that only the app's `main` can use. Real releases still wait for an approval.
- **So read the change first.** The command gives unmerged code the demo apps' keys. That's why someone runs it, instead of every pull request starting it by itself.
- **The uploads are real,** as version 0.0.1 for the native app, so it's never the newest one in TestFlight. The build isn't added to any testing group. A group with automatic distribution turned on would still get it.
- **A change that can't affect a release passes right away,** like one that only touches the docs.
- **Promotion isn't tested,** because it sends an app to the public stores.

### Publishing a version

The demo apps don't need this. It's for an app that has to freeze its pipeline, for a big launch or an audit: it points its workflows at a version instead of `main`.

```sh
mise run release v1.2.3 notes.md
```

It tags the tip of `main`, never a branch, and only if the checks passed there. It also publishes the notes and moves the major tag, like `v3`. Only admins can create a version or move that tag, and nobody can move or delete an exact version. `mise run github` sets those rules.

For an app on a version, a change that makes it edit its files or settings is a new major version. `v3` was one: it renamed the release and promote workflows, so native apps can use them too. A new check that can fail an app is one too. v1.3.0 and v1.4.0 added checks in a minor version, and I wouldn't do that again.
