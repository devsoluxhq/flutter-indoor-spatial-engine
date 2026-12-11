## 1.0.0

Initial stable release of `indoor_spatial_engine`, licensed under the MIT
License.

### Features

- Public Dart API: `IndoorSpatialEngine` with `initialize`, `start`, `stop`,
  and `dispose`; a sealed `LocalizationState` hierarchy (`Initializing`,
  `Tracking`, `Degraded`, `Lost`, `Unavailable`) with typed reasons and
  evidence; `SpatialDiagnostics`; and immutable configuration
  (`IndoorSpatialEngineConfig`, `ModelArtifactSpec`, `SpatialFusionConfig`,
  `ExecutionProviderFailurePolicy`).
- Deterministic Dart spatial fusion: bounded AR pose history, temporal
  matching, AR and model epoch rejection, stale and out-of-order evidence
  rejection, and freshness, scale, and geometry gating. Geometry is anchored
  only on normally tracked AR poses, and invalid evidence drops the anchor.
- Serialized lifecycle: lifecycle calls run one at a time in call order,
  `stop()` reports `Lost(reason: LocalizationLossReason.stopped)`, and only
  one engine can own the native runtime at a time.
- Model artifact validation before any ONNX Runtime use: SHA-256, converter
  metadata (`output_sha256`, `onnxruntime_version`), semantic contract
  identity and versions, and the linked ONNX Runtime version, all compared
  strictly.
- Android (API 27+, compileSdk 36): ARCore 1.54.0 session ownership,
  ONNX Runtime 1.30.0 with NNAPI, camera permission handling, and native work
  on a background thread with replies and events on the main thread.
- iOS (26.0+): ARKit world tracking, ONNX Runtime 1.30.0
  (`onnxruntime-objc`) with CoreML, native work on a background queue,
  UIScene lifecycle handling, and a privacy manifest (no tracking, no
  collected data, no required-reason APIs).
- Diagnostics example app in `example/`.

### Known limitations

- Model inference is intentionally disabled. No verified model contract or
  inference adapter is included, so `initialize()` validates the artifact and
  the ONNX Runtime session and then fails with `modelContractMismatch` on
  every device. `Tracking` is not reachable on devices in this release.
- Web, macOS, Windows, and Linux are not supported. iOS support uses
  CocoaPods only; Swift Package Manager is not supported because ONNX Runtime
  ships its iOS runtime only as CocoaPods.
- No physical-device validation has been performed.

### Verification

With Flutter 3.50.3 and Dart 3.14.3 on macOS (Apple Silicon):

- `flutter analyze --fatal-infos --fatal-warnings`, `flutter test` (25 plugin
  tests, 1 example widget test), and `dart format` pass in the plugin and the
  example.
- Android: release APK of the example built with AGP 9.3.1 and Gradle 9.5.0;
  5 JVM unit tests for the runtime configuration parser pass. The plugin's
  Android lint reports only newer versions of the deliberately pinned
  compileSdk, ARCore, and ONNX Runtime.
- iOS: the Objective-C sources compile without errors or warnings
  (`clang -fsyntax-only`) against the Flutter 3.50.3 and ONNX Runtime 1.30.0
  headers. A full iOS build was not verified: `pod install` cannot download
  the ONNX Runtime 1.30.0 pods because `download.onnxruntime.ai` serves a TLS
  certificate for a different host.
