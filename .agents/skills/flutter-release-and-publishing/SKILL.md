---
name: flutter-release-and-publishing
description: Release indoor_spatial_engine to pub.dev under the verified publisher devsolux.com and publish the matching GitHub tag and release, with local quality, security, and exact-version verification gates.
---

# Flutter release and publishing

Project-owned skill for `indoor_spatial_engine`. Keep it separate from the
upstream-managed Flutter/Dart skills; never overwrite it with upstream copies.

Use it for every release of the package: version bump, pub.dev publication,
Git tag, and GitHub release. Each release needs the owner's explicit
authorization for that exact version; this skill grants none, and no earlier
authorization carries over.

## Fixed facts

- Package `indoor_spatial_engine` at the repository root (Flutter plugin,
  Android Java + iOS Objective-C/CocoaPods). `example/` is a separate Pub
  resolution root with `publish_to: none`; never publish it.
- Repository `https://github.com/devsoluxhq/flutter-indoor-spatial-engine`
  (public, default branch `main`, remote `origin`). Always pass
  `-R devsoluxhq/flutter-indoor-spatial-engine` to `gh`.
- Registry: `https://pub.dev` only. No `publish_to`, `PUB_HOSTED_URL`, or
  custom registry. Verified publisher: `devsolux.com`
  (`https://pub.dev/publishers/devsolux.com/packages`). A new package is
  first uploaded from a Google account and then transferred to the publisher
  (Admin tab, irreversible); later versions are uploaded by a publisher
  member and need no transfer. Check the package page for the current
  publisher before every release.
- Tags are annotated `vX.Y.Z` on the exact released commit. GitHub releases
  are titled `vX.Y.Z` and carry no binary assets.
- SDK baseline and dependency rules: see
  `flutter-dependency-and-runtime-standards` (Flutter 3.50.3+, Dart 3.14.3+,
  native pins ONNX Runtime 1.30.0, ARCore 1.54.0, Android 27/36, iOS 26.0).
- Local-first policy: no hosted CI, no automated publishing, no workflow that
  runs on push, tag, release, or schedule. Publishing is always a manual,
  local `flutter pub publish` (or its `dart pub publish` fallback, see gate
  11) by a publisher member.

## Gates (in order; stop dependent steps when one fails)

1. **State.** `git status`, `git fetch origin`, local `main` equals
   `origin/main`, no unrelated staged or untracked files in the release.
   Query `https://pub.dev/api/packages/indoor_spatial_engine` and
   `gh release list` and `git ls-remote --tags origin`: the new version, tag,
   and release must not exist yet (if they do, resume; see Recovery).
2. **Changelog and version.** Move `## Unreleased` entries into
   `## X.Y.Z` (semver from the actual changes), set `version:` in
   `pubspec.yaml` and `s.version` in the podspec and `version` in
   `android/build.gradle.kts`. README install snippet uses `^X.Y.Z` when the
   major or minor changes. Never invent release history.
3. **Upgrades.** Any SDK or dependency change follows the standards skill,
   including the mandatory changelog review, before the release commit.
4. **Quality.** In the root and `example/`: `flutter pub get`,
   `flutter pub outdated`, `flutter analyze --fatal-infos --fatal-warnings`,
   `flutter test`; from the root
   `dart format --output=none --set-exit-if-changed lib test example/lib example/test`.
   In a scratch copy with generated runners (see the standards skill):
   `flutter build apk --release`, `:indoor_spatial_engine:testDebugUnitTest`,
   `:indoor_spatial_engine:lintRelease`, and `flutter build ios --no-codesign`.
   Compile-check README code. A target that cannot be built is reported as
   unverified, never as passed.
5. **Security and exposure.** `gitleaks git --log-opts=--all --redact` and
   `gitleaks dir --redact` (report counts only, never values), `trivy fs`
   on the lockfiles, OSV checks for the native pins, and a review of every
   file in the dry-run list. No secrets, signing material, machine paths,
   personal contact or login data, or agent-only files in the package.
6. **Docs.** README states real platform support, limitations, and
   verification; links that must work on pub.dev are absolute GitHub URLs
   pinned to `vX.Y.Z` or `main`. Public API changes carry dartdoc.
7. **Dry run.** `flutter pub publish --dry-run` from the root must report
   0 warnings. Check the full file list against `.pubignore` (which replaces
   `.gitignore` for Pub here). Never use `--force` or skip validation.
8. **Commit and push.** Logical commits on `main` only (see `AGENTS.md`),
   push without force, then set `RELEASE_SHA` to `origin/main`.
9. **Clean source.** `git worktree add --detach <scratch> RELEASE_SHA`
   (outside the repository), rerun the dry run there, and record a manifest of
   the published paths with SHA-256 values outside the repository.
10. **Identity.** Before uploading, confirm in the authenticated pub.dev UI
    that the signing-in Google account is a member (admin for ownership
    actions) of `devsolux.com`. Do not trust a cached pub credential whose
    account is unknown; authenticate interactively instead, and never read,
    print, or commit credential files.
11. **Publish.** From the clean worktree: `flutter pub publish`, answering
    the confirmation only after reviewing the printed file list and
    warnings. If it prints nothing after the confirmation (no `Uploading...`
    line) for a minute or more, interrupt it, confirm on pub.dev that the
    version still does not exist, and run `dart pub publish` from the same
    worktree. Use the Dart bundled with the release Flutter SDK
    (`dart --version` must match the Dart that `flutter --version` reports),
    and review the file list and warnings again before confirming. For 1.0.0,
    the Flutter 3.50.3 wrapper stalled this way three times without
    uploading, while `dart pub publish` uploaded at once.
12. **Verify the upload.** `https://pub.dev/api/packages/indoor_spatial_engine/versions/X.Y.Z`
    returns the version with publisher `devsolux.com`; download
    `archive_url`, check `archive_sha256`, extract it into a fresh directory,
    and compare every file hash with the manifest. Resolve the hosted version
    in a fresh consumer project outside the repository (fresh `PUB_CACHE`)
    and analyze code that imports the public API.
13. **Tag and release.** `git tag -a vX.Y.Z -m "Release vX.Y.Z" RELEASE_SHA`,
    `git push origin refs/tags/vX.Y.Z`, verify the peeled remote tag, then
    `gh release create vX.Y.Z --verify-tag --draft --notes-file <notes outside the repo>`,
    review, and publish with
    `gh release edit vX.Y.Z --draft=false --latest`. Release notes come from
    `CHANGELOG.md` and link to the exact pub.dev version.

## Recovery

Remote state is authoritative; re-query it after any interruption.

- Upload failed, stalled, or timed out: query the exact version on pub.dev
  before any retry, including the `dart pub publish` fallback in gate 11.
  Never republish an existing version.
- Version published but archive or consumer verification fails: stop and
  report. Never retract, delete, or bump a version to hide a problem without
  the owner's decision (retraction is possible only within 7 days).
- Tag exists: reuse it only if it peels to `RELEASE_SHA`; never move, delete,
  or force-push tags. A matching draft release is finalized, not duplicated.
- Conflicting publisher, archive contents, tag, or release: stop that path
  and report it.
- Never rewrite history, force-push, change repository visibility, change
  publisher membership or settings, or add automated publishing as part of a
  release.
