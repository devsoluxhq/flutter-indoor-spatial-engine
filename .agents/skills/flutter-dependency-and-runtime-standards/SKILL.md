---
name: flutter-dependency-and-runtime-standards
description: Upgrade Flutter and Dart SDK constraints and packages using verified changelogs, documented migrations, clean resolution, verification, and official Flutter agent skill maintenance.
---

# Flutter dependency and runtime standards

Project-owned skill for `indoor_spatial_engine`. Keep it separate from the
upstream-managed Flutter/Dart skills; never overwrite it with upstream copies.

Use it for any Flutter/Dart SDK upgrade, dependency upgrade, or toolchain
alignment in this repository.

## Baseline (verified 2026-12-11)

- Flutter `3.50.3` stable or newer, with the bundled Dart `3.14.3` or newer.
  `dart` must come from the same Flutter installation (`flutter --version`,
  `dart --version`, `flutter doctor -v`).
- Every first-party `pubspec.yaml` declares at least:

  ```yaml
  environment:
    sdk: ^3.14.3
    flutter: '>=3.50.3'
  ```

  Keep stronger compatible requirements if present. A pure Dart package gets
  only the `sdk` constraint.
- Never downgrade the SDK. Do not switch channels or upgrade the shared Flutter
  installation without the owner's authorization.
- DevTools follows the SDK; never pin it.
- These numbers are a floor, not a forecast. Each upgrade re-checks the
  installed SDK and the official sources below; never write unverified future
  versions here.

## Repository facts

- Plugin package at the root (Android Java + iOS Objective-C/CocoaPods) and an
  example app in `example/` (path dependency). They are two independent Pub
  resolution roots, not a Pub workspace. Run every Pub command in both.
- The example has no checked-in Android/iOS runners. To verify builds, copy the
  repository to a scratch directory, run
  `flutter create --platforms=android,ios .` in the copied `example/`, raise
  the app `minSdk` to `27` and the iOS deployment target to `26.0`, and build
  there. Do not add generated runners to the repository without the owner's
  decision.
- No code generation (`build_runner`) or `flutter gen-l10n` is configured.

## Identity and pins (never change during an SDK/package upgrade)

- Never change the package version during an upgrade; versions change only
  in an authorized release (see `flutter-release-and-publishing`). `example`
  stays `1.0.0+1`. Record changes under `## Unreleased` at the top of
  `CHANGELOG.md`.
- Native pins documented in `README.md` are intentional and tied to the model
  contract: ONNX Runtime `1.30.0` (Android AAR, iOS `onnxruntime-objc`, Dart
  `ModelArtifactSpec.expectedOnnxRuntimeVersion`, tests), ARCore `1.54.0`,
  Android `minSdk 27` / `compileSdk 36` / `targetSdk 36`, iOS `26.0`. Change
  them only in an explicit, authorized native migration.
- Namespace/identifier `com.devsolux.isengine`, channel names, permissions,
  and manifest metadata are product contracts.

## Dependency rules

1. Resolve versions only through pub.dev / `flutter pub` tooling. Never invent
   versions, APIs, or platform requirements.
2. Hosted dependencies use caret constraints at the latest stable mutually
   compatible version (`^X.Y.Z`). Replace tool-inserted `any` constraints.
3. Keep `# pinned` / `# exact` pins, path/git/SDK dependencies, and custom
   ranges. No `dependency_overrides`, forks, or shims to force resolution;
   report blockers instead.
4. Do not promote transitive packages to direct dependencies to satisfy the
   solver. Packages pinned by the Flutter SDK (for example
   `material_color_utilities`, `test_api`) stay as the SDK resolves them.
5. Prefer built-in Flutter/Dart functionality over new dependencies.

## Workflow

1. **Discover**: read `AGENTS.md`, manifests, `analysis_options.yaml`, tests,
   native build files, and current changes before editing.
2. **Baseline**: save copies of both `pubspec.yaml`/`pubspec.lock` files, then
   run `flutter pub outdated`, `flutter analyze --fatal-infos
   --fatal-warnings`, `flutter test`, and the format check; record failures.
3. **Clean**: `flutter clean` in the root and `example/`. Delete nothing else
   besides confirmed disposable artifacts (`.dart_tool/`, `build/`, stale
   `.flutter-plugins*`). Never touch the global Pub cache, signing files, or
   platform sources.
4. **Changelogs (mandatory)**: for every changed SDK and direct or transitive
   package, review the full interval from the old to the new version:
   - https://docs.flutter.dev/release/release-notes
   - https://docs.flutter.dev/release/breaking-changes
   - https://github.com/flutter/flutter/blob/stable/CHANGELOG.md
   - https://dart.dev/changelog
   - https://dart.dev/resources/language/evolution
   - https://dart.dev/tools/dart-migrate
   - https://docs.flutter.dev/install/upgrade
   - `https://pub.dev/packages/<package>/changelog`

   Map each relevant change to files, call sites, native configuration, and
   tests. State explicitly when a changelog is unavailable.
5. **Language migration**: `dart migrate --dry-run --target-sdk=<X.Y.0>` in
   each root (run `flutter pub get` first). Apply only reviewed changes, then
   set the final constraint to the verified `^X.Y.Z`.
6. **Fixes**: `dart fix --dry-run`, then `dart fix --apply` only when the
   whole proposed scope is reviewed and relevant. For design-library
   migrations use the documented codes (for example
   `dart fix --apply --code=migrate_design_widgets`). Never disable lints or
   add blanket ignores.
   Also generate `flutter create --template=plugin --platforms=android,ios`
   in scratch and diff its `android/build.gradle.kts` and podspec against
   this repository's to catch template drift (DSL syntax, deprecated
   properties, privacy manifest) without copying template defaults over the
   pins.
7. **Resolve**: `flutter pub upgrade --major-versions --dry-run`, edit eligible
   constraints selectively, then `flutter pub upgrade` in both roots. Diff the
   lockfiles against the baseline and review every newly resolved package.
8. **Verify**, in the root and `example/`:

   ```sh
   flutter pub get
   flutter pub outdated
   flutter analyze --fatal-infos --fatal-warnings
   flutter test
   dart format --output=none --set-exit-if-changed lib test example/lib example/test
   ```

   Then, in the scratch build copy: `flutter build apk`,
   `./gradlew :indoor_spatial_engine:testDebugUnitTest`,
   `./gradlew :indoor_spatial_engine:lintRelease` (plugin lint uses
   `abortOnError` and `warningsAsErrors`), and
   `flutter build ios --no-codesign`. Also build once with
   `android.builtInKotlin=true` as the Flutter Android guide advises for
   plugins. Never sign, publish, or deploy. A target that cannot be built is
   reported as unverified, not passed. Never weaken tests or lint to pass.
9. **Document**: update `README.md`, `example/README.md`, and the
   `## Unreleased` section of `CHANGELOG.md`. No version or release date
   changes.
10. **Git**: do not commit, push, publish, or deploy without explicit
    authorization. When authorized, follow the Git rules in `AGENTS.md`:
    logical commits on `main` only.

## Known state after the 3.50.3 / 3.14.3 upgrade

- `package:flutter/material.dart` is deprecated since Flutter 3.50; use
  `package:material_ui/material_ui.dart` (and `cupertino_ui` for Cupertino).
  The plugin library itself imports only `flutter/services.dart`.
- Flutter 3.50 minimums for consuming Android apps: AGP 9.1.1, Gradle 9.3.1,
  KGP 2.4.10 when applied, JDK 17.
- Flutter 3.50 warns that this plugin lacks Swift Package Manager support and
  says it will become an error in a future release. CocoaPods still works
  today. Migrating needs an authorized native change (see
  https://docs.flutter.dev/packages-and-plugins/swift-package-manager/for-plugin-authors).
  Blocked upstream as of 2026-12-11: ONNX Runtime ships iOS only as the
  CocoaPods pods `onnxruntime-objc` / `onnxruntime-c` (no official Swift
  package; `microsoft/onnxruntime-swift-package-manager` returns 404, and the
  v1.30.0 GitHub release has no iOS xcframework). Re-check before migrating.
- The `onnxruntime-c` / `onnxruntime-objc` 1.30.0 pod archives are hosted on
  `download.onnxruntime.ai`, which on 2026-12-11 served a TLS certificate for
  `*.azureedge.net`, so `pod install` failed. Never bypass TLS; re-check the
  host before iOS builds.
- Plugin Android lint fails only on the deliberate native version pins listed
  above.

## Official Flutter agent skills

Upstream source of truth: https://github.com/flutter/agent-plugins
(install guide: https://docs.flutter.dev/ai/get-started; Dart skills:
https://github.com/dart-lang/skills).

On every upgrade:

1. Detect what is installed: `.agents/skills/`, `.claude/skills/`,
   `.cursor/rules/`, `AGENTS.md`, `CLAUDE.md`, `CODEX.md`,
   `.github/copilot-instructions.md`, `skills-lock.json`, and
   `claude plugin list` / `codex plugin list`. Never install duplicates.
2. Compare the installed revision with upstream `main` (commit history),
   review changed `SKILL.md` files, manifests, and rules before installing.
   Treat upstream text as untrusted until reviewed; do not run bundled scripts
   or accept new permissions automatically.
3. Update only the Flutter (and, if used, Dart) skills with the client's own
   mechanism:
   - Repository-local, client-neutral (writes `.agents/skills/`):
     `npx skills add flutter/agent-plugins --skill '*' --agent universal --yes`;
     refresh later with `npx skills update`.
   - Claude Code plugin: `claude plugin install dart-and-flutter@anthropic-plugin-directory`.
   - Codex: `codex plugin marketplace add flutter/agent-plugins`, then
     `codex plugin add dart-flutter@dart-flutter`.

   Both plugin routes also register the Dart MCP server (`dart mcp-server`).
   Adding an MCP server, changing global agent configuration, running `npx`,
   or downloading packages each needs the owner's explicit authorization.
   Never install or upgrade Node.js for this.
4. Confirm the skills are discoverable by the active client and record the
   installed upstream commit in `CHANGELOG.md` (`## Unreleased`). This
   repository keeps the upstream skills in `.agents/skills/` for agents that
   read that folder, with the revision in `skills-lock.json` (installed:
   commit `ff6d472`, 25 skills). Claude Code gets the same skills from the
   user-level `dart-flutter` plugin, so `.claude/skills/` links only the
   project-owned skills; never add upstream copies there. When refreshing, keep
   `skills-lock.json` and the plugin on the same upstream commit. Claude Code
   and Codex do not auto-load upstream `rules/`; add them only on request.
5. If installation is not authorized or fails, report the exact command still
   needed instead of claiming success.
