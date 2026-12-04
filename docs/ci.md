# GitHub setup and mobile acceptance

ZooM CRM uses `prakash111/perfex-mobile` with a protected `main` branch. Require a pull request and the **checks** status before merging. Enable GitHub Actions and Dependabot version updates. Use read-only workflow permissions by default. Enable **Allow GitHub Actions to create and approve pull requests** for the manual golden workflow, which creates a review PR. Limit the `android-release` environment to the protected distribution branch and configure its five secrets from the inventory. Encode the Android upload keystore and the matching Firebase **Android client** configuration as single-line base64. The Firebase server credential stays in the connector. Ordinary CI uses no release secrets.

## Updating the screen baselines

Dispatch **update-goldens** using your feature branch as the ref. GitHub Actions runs the pinned Flutter SDK on Linux, formats the sources and updates the golden PNGs. Review the generated pull request, including the dark and light theme baselines, then merge it into the feature branch. Push and pull request CI compare against those baselines.

## First push for a new repository

These commands describe the original setup with an empty `main` branch and implementation commits on `feature/mobile-ci`. Use them for a fresh installation with the equivalent source history. Substitute your SSH alias for CRM_HOST.

```sh
git clone -b feature/mobile-ci CRM_HOST:/home/zoomnearby-crm/perfex-mobile perfex-mobile
cd perfex-mobile
git remote rename origin crm
git branch main crm/main
OWNER=$(gh api user --jq .login)
gh repo create "$OWNER/perfex-mobile" --private
git remote add origin "git@github.com:$OWNER/perfex-mobile.git"
git push -u origin feature/mobile-ci
git push origin main
gh repo edit "$OWNER/perfex-mobile" --default-branch feature/mobile-ci
gh run list -R "$OWNER/perfex-mobile" --workflow ci.yml --branch feature/mobile-ci
```

The feature branch temporarily serves as the default so GitHub can discover the manual workflow before the first merge. Capture the push run ID, watch it, and retrieve diagnostics with the commands below. If the run has not appeared yet, repeat the list command. Generate the initial formatting and Linux PNG baselines with the manual workflow.

```sh
REPO="$OWNER/perfex-mobile"
RUN=$(gh run list -R "$REPO" --workflow ci.yml --branch feature/mobile-ci --limit 1 --json databaseId --jq '.[0].databaseId')
gh run watch "$RUN" -R "$REPO" --exit-status
gh run view "$RUN" -R "$REPO" --json url,headSha,jobs
gh run view "$RUN" -R "$REPO" --log-failed
gh workflow run update-goldens.yml -R "$REPO" --ref feature/mobile-ci
```

Inspect the golden PR's formatting and images. GitHub may suppress CI on a PR opened with the workflow token. A maintainer can close and reopen that PR to trigger the pull request check. Merge the golden update into the feature branch. Switch the default to main, require a pull request and the **checks** status on main, then open the feature PR. Keep the App Builder dispatch disabled until the workflow exists on the protected default branch and the owner approves the verifier.

```sh
gh repo edit "$REPO" --default-branch main
gh pr create -R "$REPO" --base main --head feature/mobile-ci --title 'Add staff mobile client and mobile CI' --body 'Review the mobile client and CI setup.'
```

For each failure, inspect the failed step, correct it on the feature branch, push, and watch the new run. Stop after five attempts at the same problem. Record the commit, run URL, individual job conclusions, test counts and line coverage from the summary. Record release artifact bytes from the release job.

## Build dispatch

Run against the protected ref. Replace the example values with the installation's approved branding and Firebase-registered package ID.

```sh
gh workflow run build.yml -R "$REPO" --ref main \
  -f build_id=staging-001 -f app_name='Perfex CRM' \
  -f package_id=com.example.perfex -f server_url=https://crm.example.com \
  -f accent_color='#4F46E5' -f logo_url=https://crm.example.com/logo.png \
  -f version=1.0.0+1 -f build_type=aab
```

Use `apk` for an APK. The logo input accepts a public HTTPS PNG up to 4 MiB and 4096 pixels per side. The Android job compares the complete release artifact to 25,000,000 bytes and retains eligible artifacts for three days. APK and AAB file sizes are separate from per-device Play download size.

## Acceptance outside Actions

The macOS job compiles with signing disabled. Signed iOS distribution requires an Apple Developer team, a registered bundle ID, an appropriate distribution certificate and provisioning profile, client Firebase configuration and APNs setup for push. On the owner's signing system, configure Runner signing, archive with Xcode, and export/upload using the team's distribution method.

Startup, scroll FPS, battery use, real Firebase delivery, biometric hardware and signed distribution are not run. Measure on a release build and record device/OS details when handset or device-farm access is available. Laravel staging checks belong to the connector's staging copy.

For standalone Android downloads, dispatch with `build_type=apk` and `split_apks=true`. The artifact contains one installable APK per supported ABI. Use the arm64-v8a APK for a 64-bit ARM device. CI checks the signing certificate and the 25,000,000-byte limit for each file and lists its SHA-256 in the summary. The default APK is universal. AAB dispatch measures the complete bundle.

### Cloud App Builder platforms

Android remains in `build.yml` and produces a signed APK or AAB. The
`cloud-platform-build.yml` workflow accepts one `platform` per dispatch.
The `ios` job produces an unsigned Xcode application bundle archive for
signing on macOS. It is not an installable IPA. The `windows` job produces
a portable x64 package containing the executable, DLLs, and data directory.
The Windows runner scaffold is generated on the Actions runner using the
pinned Flutter version when the checkout has no Windows runner.

The CRM can submit multiple platforms as separate builds. Each platform uses
one build slot and has its own result and completion email. The new choices
become available when the platform workflow is active on the default branch.
