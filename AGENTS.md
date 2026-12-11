# AGENTS.md — indoor_spatial_engine

Flutter plugin (Android Java + iOS Objective-C) for fail-closed indoor
localization. See `README.md` for architecture and the coordinate/time
contract.

## Layout

- `lib/`: public Dart API (`lib/indoor_spatial_engine.dart`) and `lib/src/`.
- `test/`: deterministic Dart unit tests.
- `android/`, `ios/`: native plugin sources and build configuration.
- `example/`: diagnostics example app (path dependency, separate Pub
  resolution root, no checked-in platform runners).
- `docs/`, `tool/`: model-preparation and runtime documentation.
- `.pubignore`: replaces `.gitignore` for `pub publish` in the root; keep both
  in sync and keep maintainer/agent files out of the package.

## Toolchain

- Flutter `3.50.3+` stable with the bundled Dart `3.14.3+`
  (`sdk: ^3.14.3`, `flutter: '>=3.50.3'` in every first-party pubspec).

## Required checks (root and `example/`)

```sh
flutter pub get
flutter analyze --fatal-infos --fatal-warnings
flutter test
dart format --output=none --set-exit-if-changed lib test example/lib example/test
```

## Rules

- Releases go to pub.dev under the verified publisher `devsolux.com`.
  Change the package version only in an authorized release; log changes under
  `## Unreleased` at the top of `CHANGELOG.md` (`example` stays `1.0.0+1`).
- Keep the native pins documented in `README.md` (ONNX Runtime `1.30.0`,
  ARCore `1.54.0`, Android SDK levels, iOS `26.0`) unless the owner authorizes
  a native migration.
- Never fabricate model semantics; the runtime must keep failing closed
  without a verified model contract.
- Do not commit, push, publish, or deploy without explicit authorization. When
  authorized, follow the Git rules below: logical commits on `main`.

## Git

Work on `main` only; do not create or keep other local or remote branches.
When committing is authorized, split work into logical commits (one concern
each, generated files with their source) and push `main` only when authorized.

## Skills

- Releases (version bump, pub.dev publication, tag, GitHub release) must follow
  [`.agents/skills/flutter-release-and-publishing/SKILL.md`](.agents/skills/flutter-release-and-publishing/SKILL.md).
  It is project-owned, like the standards skill below.
- Any Flutter/Dart SDK or dependency upgrade must follow
  [`.agents/skills/flutter-dependency-and-runtime-standards/SKILL.md`](.agents/skills/flutter-dependency-and-runtime-standards/SKILL.md).
  It is project-owned; keep it separate from upstream-managed Flutter skills.
- Official Flutter skills come from https://github.com/flutter/agent-plugins
  and are installed or refreshed only through the procedure in that skill.
  They live in `.agents/skills/` (revision tracked in `skills-lock.json`).
  Claude Code loads them from the user-level `dart-flutter` plugin instead;
  `.claude/skills/` links only the project-owned skills.
