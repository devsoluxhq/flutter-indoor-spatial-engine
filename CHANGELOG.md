## Unreleased

- Licensed under the MIT License (replaces the license placeholder); the podspec now declares `MIT`.
- Raised the SDK floor to Flutter 3.50.3 (stable) / Dart 3.14.3 for the plugin and the example (`sdk: ^3.14.3`, `flutter: '>=3.50.3'`). `dart migrate --target-sdk=3.14.0` reported no required or optional code changes.
- Example: migrated from the deprecated `package:flutter/material.dart` to `package:material_ui/material_ui.dart` (`material_ui: ^1.13.0`), following the Flutter 3.50 Material/Cupertino package migration.
- Library directive is now unnamed (`library;`), per the `unnecessary_library_name` lint.
- Dart sources reformatted with the Dart 3.14 formatter.
- Android: `OrtRuntime.close()` now handles the checked `OrtException` thrown by `OrtSession.close()` (the module did not compile before) and always releases the session options.
- Android: the expected SHA-256 is lower-cased with `Locale.ROOT`, so the result no longer depends on the device locale.
- Consuming Android apps need Android Gradle Plugin 9.1.1+ and Gradle 9.3.1+ (Flutter 3.50 minimums).
- Engine lifecycle: `initialize`, `start`, `stop`, and `dispose` now run one at a time in call order. Overlapping calls no longer initialize twice, and `dispose()` during an in-flight `initialize()` stays terminal instead of resurrecting the engine. Calls after `dispose()` fail through their `Future`.
- Localization streams are asynchronous broadcast streams, so a listener may call back into the engine (for example to retry) without a "Cannot fire new event" error.
- `stop()` now reports `Lost(reason: LocalizationLossReason.stopped)` (new enum value) instead of leaving the last `Tracking` state current; AR or geometry evidence that arrives while the engine is not running is ignored.
- A native loss event drops the model-from-AR anchor, and a native `Unavailable` event resets fusion, so only fresh geometry evidence can restore `Tracking`.
- Fusion anchors geometry only on AR samples whose tracking state is `tracking`; limited, relocalizing, or stopped poses (including ARCore `PAUSED`) can no longer seed an anchor.
- Only one engine can own the native runtime at a time; a second engine is rejected with a `StateError` and can no longer take over the event channel or tear down the owner's runtime. `dispose()` no longer issues a separate native `stop`.
- `ArTrackingState` and `EngineLifecycle` are exported, because public API (`LocalizationEvidence.arTrackingState`, `IndoorSpatialEngine.lifecycle`) already exposed them.
- Android: model copy/hash, ONNX Runtime and ARCore session work runs on a dedicated background thread instead of the UI thread (ANR risk); replies and events go through the main looper, so events are no longer dropped while no Activity is attached.
- Android: a pending camera-permission request is completed with `arUnavailable` when the Activity or engine detaches, instead of leaving the Dart future pending forever.
- Android: pausing the host Activity emits a loss event; a user `stop()` while paused is no longer undone on resume.
- Android: ARCore availability uses `checkAvailabilityAsync`, so the transient `UNKNOWN_CHECKING` state on first launch no longer fails initialization; ARCore must be `SUPPORTED_INSTALLED`.
- Android: the loaded ONNX Runtime version (`OrtEnvironment.getVersion()`) is checked against the model instead of a hard-coded constant; session options are released when session creation fails, and execution-provider failures are reported separately from model-load failures (`modelInitializationFailed`).
- Android: contract/metadata validation is strict and matches iOS: identities are compared case-sensitively, strings must be JSON strings, contract versions must be JSON integers (no coercion of `"1"`, `1.5`, or numbers to strings), and the runtime adapter is checked before the model is copied. The model is copied and hashed in a single pass.
- Android: an ARCore session start timeout now tears down the late session instead of leaking the camera; re-initialization always starts from a clean runtime (for example after a hot restart).
- Android build migrated to the Flutter 3.50 plugin template style: `build.gradle.kts`/`settings.gradle.kts` with the `plugins {}` block; the empty `buildscript` block was removed. `targetSdk 36` moved from the library `defaultConfig` (deprecated for libraries) to `lint` and `testOptions`. Added JVM unit tests for the configuration parser.
- iOS: SHA-256 hashing streams the model through `NSFileHandle` instead of a 1 MiB stack buffer that could overflow the thread stack; artifact validation and ORT session creation run on a background queue instead of the main thread.
- iOS: ARKit callbacks run on the main queue and ignore stale sessions, removing the data race on the session epoch; background/foreground handling uses Flutter's scene lifecycle (`addSceneDelegate:`) and reports a loss when ARKit pauses; the plugin is published so `detachFromEngineForRegistrar:` tears the runtime down, and `dealloc` no longer dispatches events.
- iOS: contract versions reject booleans and floating-point values, semantics strings must contain non-whitespace, the linked runtime version is checked with `ORTVersion()`, and re-initialization starts from a clean runtime.
- iOS: added a privacy manifest (`PrivacyInfo.xcprivacy`, no tracking, no collected data, no required-reason APIs); the podspec drops the unused C++17 setting and the duplicate deployment target and points `homepage` at the repository.
- Example: a failed start disposes the engine so it can be retried, adds a Stop action, describes states with an exhaustive switch, and uses the default Material 3 theme. Added a widget test for the example.
- Agent tooling: added `AGENTS.md`, `CLAUDE.md`, and the project skill `.agents/skills/flutter-dependency-and-runtime-standards`. Installed the official Flutter agent skills (25 skills from `flutter/agent-plugins` at commit `ff6d472`, tracked in `skills-lock.json`) in `.agents/skills/` with `npx skills`. Claude Code loads the same skills from the user-level `dart-flutter` plugin, so `.claude/skills/` links only the project skill. The repository adds no MCP server.
- Verification (Flutter 3.50.3, Dart 3.14.3): analyzer clean in both roots, 25/25 plugin tests and 1/1 example test, formatter clean, Android release APK built with AGP 9.3.1 / Gradle 9.5.0, 5/5 Android JVM unit tests, and the iOS sources compile without errors or warnings (`clang -fsyntax-only`) against the Flutter 3.50.3 and ONNX Runtime 1.30.0 Objective-C headers. Not passing yet: the plugin's Android lint fails only on newer compileSdk, ARCore, and ONNX Runtime versions (pinned, unchanged); the full iOS build is unverified because `pod install` cannot download the ONNX Runtime pods (`download.onnxruntime.ai` serves a TLS certificate for another host).

## 1.0.0

- Initial architecture and implementation of `indoor_spatial_engine`.
- iOS 26+ ARKit provider and Android API 27+ ARCore provider.
- ONNX Runtime 1.30.0 session bootstrap with CoreML / NNAPI registration.
- SHA-256 and metadata/contract validation before session creation.
- Deterministic Dart spatial fusion, bounded pose history, epoch rejection, and typed localization states.
- Technical example and model-preparation documentation.
- Fail-closed behavior when the verified model contract/artifact is absent.
