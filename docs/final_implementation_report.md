# Final implementation report

> **Historical record.** This is the report written when the plugin was
> first implemented, before the Flutter toolchains were available and before
> the project was licensed under MIT. Its verification and license
> statements are out of date; see `implementation_status.md` and
> `CHANGELOG.md` for the current state.

## Scope and status

This repository is a production-shaped, fail-closed Flutter plugin baseline for `indoor_spatial_engine` version `1.0.0` with identifier/namespace `com.devsolux.isengine`. It implements the architecture that can be implemented without guessing the missing model semantics. It is **not production-ready yet** because the uploaded materials do not include the actual verified LingBot/SkySeg `.ort` artifact or its validated input/output/state/preprocessing contract and golden fixtures. Native initialization therefore stops with `modelContractMismatch` after artifact/runtime session validation instead of fabricating inference behavior.

## Platform baseline

- iOS deployment target: **26.0**
- Android `minSdk`: **27**
- Android `compileSdk`: **36**
- Android `targetSdk`: **36**
- iOS ONNX Runtime: **1.30.0** (`onnxruntime-objc`)
- Android ONNX Runtime: **1.30.0** (`onnxruntime-android`)
- Android ARCore: **1.54.0**
- iOS preferred non-CPU EP: **CoreML**
- Android preferred non-CPU EP: **NNAPI**
- CPU fallback: retained by ONNX Runtime for unsupported nodes; explicit CPU-only startup after preferred-EP registration failure requires `allowCpuOnly`.

## Converter integration

The uploaded `skyseg-ort-converter.zip` is used as an **external model-build prerequisite**, not copied into the mobile runtime, because runtime conversion is explicitly outside the project architecture. `docs/model_preparation.md` records the uploaded archive/script/config hashes, the pinned ORT conversion version, the exact external invocation, and the converter metadata consumed by the mobile validators.

## Runtime responsibilities implemented

- ARKit / ARCore are the sole AR camera/session authorities.
- Native capture timestamps are normalized to monotonic microseconds.
- AR session epochs are incremented on frame-resetting restarts.
- Model bytes, converter provenance, SHA-256, runtime version, semantic-contract identity, and contract versions are validated before ORT use.
- Android verifies the temporary model copy before atomically replacing any installed known-good model.
- CoreML / NNAPI are registered at ORT session creation; no competing accelerator provider is configured.
- Dart owns platform-independent transforms, bounded pose history, temporal matching, model/AR epoch rejection, freshness/scale/geometry gating, and localization state transitions.
- Bad geometry/scale/output invalidates the anchor, so a later AR sample cannot silently resurrect stale valid tracking.
- Out-of-order AR samples and stale older model epochs are discarded without contaminating the current anchor.
- Public states are explicit: `Initializing`, `Tracking`, `Degraded`, `Lost`, `Unavailable`; only `Tracking.pose` is usable.
- Lifecycle is idempotent and cleanup-oriented; publication stops after disposal.

## Intentionally not implemented

The supplied files do not define enough information to correctly implement:

- image preprocessing (color order, resize/crop, normalization, tensor layout);
- transformed camera intrinsics;
- model input/output tensor names, shapes, and types;
- state input/output/reset sequencing;
- LingBot geometry/pose decoding;
- model-specific coordinate and scale semantics;
- golden numerical parity fixtures.

Those gaps are not filled with assumptions. `docs/required_model_contract.template.json` specifies the required external contract shape.

## Verification performed in this environment

- Parsed root/example YAML files.
- Parsed the model-contract JSON template.
- Recomputed converter archive/source/config SHA-256 values used in documentation.
- Performed source-level structural checks and Java compiler parsing; Java compilation cannot resolve Android/Flutter/ARCore/ORT classes because those SDKs are not installed here.
- Reviewed the generated native API calls against current Flutter/ARCore/ONNX Runtime API documentation during implementation.

## Verification not performed / release blockers

The current environment does not include Flutter/Dart, Android SDK/Gradle, Xcode/CocoaPods, or physical mobile devices. Therefore these release gates are **not claimed as passed**:

- `flutter analyze`
- `flutter test`
- Android example/plugin build
- iOS example/plugin build
- CoreML/NNAPI provider initialization on physical hardware
- numerical inference parity
- camera preprocessing correctness
- sustained latency/memory/thermal testing
- CPU fallback measurement
- full-vs-partial accelerator graph execution evidence

## Files created

- `.gitignore`
- `CHANGELOG.md`
- `LICENSE`
- `README.md`
- `analysis_options.yaml`
- `android/build.gradle.kts`
- `android/consumer-rules.pro`
- `android/settings.gradle.kts`
- `android/src/main/AndroidManifest.xml`
- `android/src/main/java/com/devsolux/isengine/ArCoreSessionController.java`
- `android/src/main/java/com/devsolux/isengine/EngineRuntime.java`
- `android/src/main/java/com/devsolux/isengine/IndoorSpatialEnginePlugin.java`
- `android/src/main/java/com/devsolux/isengine/ModelArtifactValidator.java`
- `android/src/main/java/com/devsolux/isengine/OrtRuntime.java`
- `android/src/main/java/com/devsolux/isengine/RuntimeConfig.java`
- `docs/final_implementation_report.md`
- `docs/implementation_status.md`
- `docs/model_preparation.md`
- `docs/required_model_contract.template.json`
- `example/README.md`
- `example/assets/model/README.md`
- `example/lib/main.dart`
- `example/pubspec.yaml`
- `ios/Classes/IndoorSpatialEnginePlugin.h`
- `ios/Classes/IndoorSpatialEnginePlugin.m`
- `ios/indoor_spatial_engine.podspec`
- `lib/indoor_spatial_engine.dart`
- `lib/src/ar/ar_sample.dart`
- `lib/src/ar/ar_tracking_state.dart`
- `lib/src/diagnostics/spatial_diagnostics.dart`
- `lib/src/engine/engine_lifecycle.dart`
- `lib/src/engine/indoor_spatial_engine_impl.dart`
- `lib/src/fusion/spatial_fusion_config.dart`
- `lib/src/fusion/spatial_fusion_engine.dart`
- `lib/src/fusion/temporal_pose_buffer.dart`
- `lib/src/geometry/geometry_observation.dart`
- `lib/src/model/coordinate_frame_id.dart`
- `lib/src/model/localization_evidence.dart`
- `lib/src/model/localization_quality.dart`
- `lib/src/model/localization_reason.dart`
- `lib/src/model/localization_state.dart`
- `lib/src/model/spatial_pose.dart`
- `lib/src/model/vector.dart`
- `lib/src/platform/indoor_spatial_platform.dart`
- `lib/src/platform/native_event.dart`
- `lib/src/runtime/indoor_spatial_engine_config.dart`
- `lib/src/runtime/model_artifact.dart`
- `pubspec.yaml`
- `test/engine_lifecycle_test.dart`
- `test/model_artifact_spec_test.dart`
- `test/native_event_test.dart`
- `test/spatial_fusion_engine_test.dart`
- `test/vector_and_transform_test.dart`

## Remaining production steps

1. Produce the approved `.ort` artifact with the supplied converter and ORT `1.30.0`.
2. Supply the converter metadata, approved SHA-256, semantic contract, and golden fixtures.
3. Implement the native `lingbot_pose_v1` preprocessing/state/inference/output adapter against those fixtures.
4. Add camera observation extraction required by that verified preprocessing contract (without introducing a second camera owner).
5. Run formatter/analyzer/tests and both platform builds in the actual Flutter/mobile toolchains.
6. Validate on at least one iOS 26+ device and one ARCore-supported Android API 27+ device.
7. Measure initialization, steady-state inference, frame drops, memory, thermals, and provider partitioning before declaring production readiness.
8. Replace the neutral license placeholder with the project owner's approved license before distribution.
