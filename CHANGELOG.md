## Unreleased

- Licensed under the MIT License (replaces the license placeholder); the podspec now declares `MIT`.
- Raised the SDK floor to Flutter 3.50.3 (stable) / Dart 3.14.3 for the plugin and the example (`sdk: ^3.14.3`, `flutter: '>=3.50.3'`). `dart migrate --target-sdk=3.14.0` reported no required or optional code changes.
- Example: migrated from the deprecated `package:flutter/material.dart` to `package:material_ui/material_ui.dart` (`material_ui: ^1.13.0`), following the Flutter 3.50 Material/Cupertino package migration.
- Library directive is now unnamed (`library;`), per the `unnecessary_library_name` lint.
- Dart sources reformatted with the Dart 3.14 formatter.
- Android: `OrtRuntime.close()` now handles the checked `OrtException` thrown by `OrtSession.close()` (the module did not compile before) and always releases the session options.
- Android: the expected SHA-256 is lower-cased with `Locale.ROOT`, so the result no longer depends on the device locale.
- Consuming Android apps need Android Gradle Plugin 9.1.1+ and Gradle 9.3.1+ (Flutter 3.50 minimums).
- Agent tooling: added `AGENTS.md`, `CLAUDE.md`, and the project skill `.agents/skills/flutter-dependency-and-runtime-standards`. Installed the official Flutter agent skills (25 skills from `flutter/agent-plugins` at commit `ff6d472`, tracked in `skills-lock.json`) in `.agents/skills/` with `npx skills`. Claude Code loads the same skills from the user-level `dart-flutter` plugin, so `.claude/skills/` links only the project skill. The repository adds no MCP server.
- Verification (Flutter 3.50.3, Dart 3.14.3): analyzer clean, 16/16 tests, formatter clean, Android release APK built with AGP 9.3.1 / Gradle 9.5.0. Not passing yet: the plugin's Android lint fails only on newer compileSdk/targetSdk, ARCore and ONNX Runtime versions (pinned, unchanged); the iOS build stopped at `pod install` because `download.onnxruntime.ai` served a TLS certificate for another host.

## 1.0.0

- Initial architecture and implementation of `indoor_spatial_engine`.
- iOS 26+ ARKit provider and Android API 27+ ARCore provider.
- ONNX Runtime 1.30.0 session bootstrap with CoreML / NNAPI registration.
- SHA-256 and metadata/contract validation before session creation.
- Deterministic Dart spatial fusion, bounded pose history, epoch rejection, and typed localization states.
- Technical example and model-preparation documentation.
- Fail-closed behavior when the verified model contract/artifact is absent.
