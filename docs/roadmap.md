# Roadmap

None of this is built yet. It's what I'd add, and why.

- [Next](#next)
- [For a company with many apps](#for-a-company-with-many-apps): an artifact store, a MobSF server and a signing service
- [Later](#later)

## Next

- **Test the release workflows here too.** Every pull request here runs the checks on a real app of each kind, but not a release. For v3.1.0, I ran a full release of each demo app before I published it. That should happen for every version, automatically, and the commit that was tested should be the one that gets the tag.
- **Release notes in the stores.** Each release already gets a GitHub Release, with notes from the merged pull requests. They'd also go to TestFlight's "What to Test" and to Play.
- **Crash symbols,** saved with every release and sent to the crash tool. Without them a production crash can be unreadable, and they can't always be recreated later. At Ally I sent them to Dynatrace from CI.
- **More checks on the signed app.** MobSF looks for security problems. I'd also stop a release that has the wrong ID or certificate, asks for a new permission, or grows too much.
- **Let each platform release by itself.** An app could use `ios-v1.0.5` or `android-v1.0.4` when the two have different schedules, so App Review can't hold up Android. A plain `v1.0.5` would still release both.
- **A way to ship a hotfix.** Releases only come from `main`, so a fix waits for whatever else is on it. I'd allow protected `release/*` branches, with the same checks and approvals.
- **A release team.** Today one admin can tag a release and approve it. With a team, whoever starts a release can't approve it, and admins can't skip the approval.
- **Promote from `main`.** A promotion runs the pipeline version its tag was built with, so a later fix to the promote step doesn't reach it. I'd run it from `main` and pass in the version to ship.

## For a company with many apps

Three services, in the order I'd add them. Each one is useful without the next.

```mermaid
flowchart TD
  A[App pipeline builds it, unsigned] --> B[Artifact store: unsigned]
  B --> C[MobSF server scans it and keeps the result]
  C --> D{Signing service: right origin, and a green scan of this exact file?}
  D -- no --> E[Stop, and tell the team why]
  D -- yes --> F[Sign, check and attest]
  F --> G[Artifact store: signed]
  G --> H[Approval, then the stores]
```

### 1. An artifact store: Artifactory or Nexus

**The problem:** GitHub deletes the builds after 14 days. After that, the only record of a release is its build number.

**What I'd do**
- Keep everything about a release together: the signed app, its crash symbols, SBOM, scan report, proof of origin and SHA-256.
- Use two repos, `unsigned` and `signed`. App pipelines can add to the first one. Only the signing service can add to the second.
- Never let anyone overwrite a file. A version means one build, for good.
- Delete unreleased builds after a few weeks. Keep released ones for as long as the company's retention policy says.
- Also use it as the proxy for packages. That's one place to block a bad one, and builds keep working when a public registry is down or limits downloads.

**Artifactory or Nexus?** Whichever the company already runs. Both can store any kind of file and stop overwrites. Artifactory accepts GitHub's short-lived OIDC tokens, so pipelines don't need a stored password. With Nexus, I'd check what the company's version supports first.

**The cost:** a service to run or pay for, and storage that grows with every release.

### 2. A MobSF server

**The problem:** each release starts its own MobSF, scans once and throws it away. The report is a file on one run, so nobody can see whether an app is getting better or worse.

**What I'd do**
- Run one server, with its database backed up. Security gets the history of every app, and can compare two builds.
- Use the company's single sign-on. App teams can view results. Only security can suppress a finding.
- **Keep the API key away from app pipelines.** MobSF has one key for everything, and it can also delete scans and suppress findings. So a workflow in the platform team's repo submits each build when it reaches the artifact store.
- Upgrade it on purpose, like any other pinned tool. New rules can fail an app that passed last week.

**The cost:** a server to patch, and every release waits for it.

### 3. A signing service

**The problem:** an app's own build code runs in the same job as the signing keys. Any `v*` tag unlocks those keys, whichever workflow asks for them. And one Apple certificate covers every app, so a leak in one is a leak in all of them.

**What I'd do:** app teams never touch a key. They hand in an unsigned build and get a signed one back. I've shipped an app this way, as one of the teams handing in builds: a separate service ran security checks, and only signed what passed.

A separate repo holds the keys and runs its own workflow. Before it signs, it checks that:
- **The build came from the right place:** the app's repo, a commit on `main`, built by the shared pipeline.
- **This exact file has a green scan.** It asks MobSF itself and compares the SHA-256 in the report. A version number isn't enough, because someone could scan one build and hand in another.
- **The scan is recent.** A pass from last year's rules doesn't count.

After it signs, it checks the app ID, the certificate and that debugging is off. Then it attests the signed file and records both checksums, because signing changes the file. The upload job only takes files from the `signed` repo.

**Why not just limit which workflow can get the keys?** GitHub's OIDC token names the workflow that's asking, so a secret manager like Vault can refuse the others. That's a good first step, and much less work. But the app's build code still runs next to the keys. A bad Gradle plugin can't steal a key that isn't there.

**The hard parts**
- **iOS takes more than signing one file.** Every extension and framework needs its own signature, with the right profile and entitlements. I'd hand over the Xcode archive and export it in the service. MobSF scans an `.ipa`, not an archive, so the service would also package the file that gets scanned. Android is much simpler.
- **Every release depends on it.** It needs monitoring, someone on call, and an emergency path that's logged and reviewed.
- **Starting it.** An upload has to trigger the signing repo without giving app teams access to it.

**When I wouldn't:** for one or two apps. What's here now is enough.

## Later

- **Pipeline metrics:** build time, failure rate, flaky tests, and time spent waiting for a Mac. They show what to fix next.
- **Rollouts that stop themselves.** Watch the crash rate during a rollout, and halt it if the rate climbs.
- **A launch test on a simulator and an emulator.** It catches a build that compiles but crashes on start. It's slow, so it would run before a release, not on every pull request.
- **Security rules for Dart and JavaScript.** mobsfscan has none for either. `flutter analyze` and ESLint look for bugs, not security holes. SonarQube and Snyk Code cover both languages, so I'd use whichever the company already pays for. Without either, Semgrep has free JavaScript rules, and I'd write a few for Dart: certificate checks turned off, plain `http://` URLs, secrets passed in with `--dart-define`, tokens in `SharedPreferences`, and WebViews that run any JavaScript.
- **A security scan of the workflows,** with zizmor: script injection, loose permissions, unpinned actions.
- **An SBOM for each release,** signed the same way as the builds.
