# indoor_spatial_engine

`indoor_spatial_engine` is a Flutter plugin for fail-closed indoor localization on **iOS 26+** and **Android API 27+**.

- Package: `indoor_spatial_engine`
- Version: `1.0.0`
- Flutter SDK: `3.50.3+` (stable) with bundled Dart `3.14.3+`
- Identifier / Android namespace / channel prefix: `com.devsolux.isengine`
- iOS minimum deployment target: `26.0`
- Android `minSdk`: `27`
- Android `compileSdk` / `targetSdk`: `36`
- ONNX Runtime: `1.30.0` on iOS and Android
- Preferred iOS EP: CoreML, with normal ORT CPU fallback for unsupported nodes
- Preferred Android EP: NNAPI, with normal ORT CPU fallback for unsupported nodes
- AR authority: ARKit on iOS, ARCore on Android

## Current implementation status

The package contains the runtime architecture, artifact validation, native AR session ownership, ONNX Runtime session configuration, deterministic spatial fusion, lifecycle handling, typed states/reasons, diagnostics, and tests.

It intentionally **fails closed before model inference** because the supplied inputs do not include the verified LingBot/SkySeg model artifact or the model-specific input/output/state/preprocessing contract. The supplied `skyseg-ort-converter.zip` only converts an externally supplied ONNX model into a portable ORT artifact and emits conversion metadata; it does not define the missing model semantics.

That is deliberate: this package never fabricates tensor names, shapes, image normalization, state progression, coordinate semantics, or output decoding.

## Architecture

```text
ARKit / ARCore (sole camera owner)
        │
        ├── metric device pose + native monotonic timestamp
        │
        └── camera observation (consumed natively once model adapter exists)
                     │
                     ▼
          verified ORT model session
          CoreML / NNAPI + CPU fallback
                     │
                     ▼
            GeometryObservation
                     │
                     ├────────── AR pose history
                     ▼
             SpatialFusionEngine
                     │
                     ▼
             LocalizationState
```

Responsibilities do not overlap: native AR owns tracking/camera/timestamps; ONNX Runtime owns tensor execution; the model adapter will own preprocessing/state/output decoding; Dart fusion owns temporal/coordinate alignment and deterministic usability gating.

## Model preparation

Model conversion stays **outside** this mobile package. The supplied converter is consumed as an external build prerequisite; this repository validates the metadata format it emits (`output_sha256`, `onnxruntime_version`, and related provenance fields).

See [`docs/model_preparation.md`](docs/model_preparation.md) for the exact external command and recorded converter hashes.

A production bundle must provide three Flutter assets:

1. the verified `.ort` model;
2. the converter-generated `<model>.ort.metadata.json`;
3. a separately validated model contract JSON defining the LingBot/SkySeg semantics required by the runtime.

## Application setup

Declare the model assets in the consuming application's `pubspec.yaml`:

```yaml
flutter:
  assets:
    - assets/indoor/lingbot.ort
    - assets/indoor/lingbot.ort.metadata.json
    - assets/indoor/lingbot.contract.json
```

Create the engine with the immutable approved artifact identity:

```dart
final engine = IndoorSpatialEngine(
  config: IndoorSpatialEngineConfig(
    model: const ModelArtifactSpec(
      modelAssetPath: 'assets/indoor/lingbot.ort',
      converterMetadataAssetPath: 'assets/indoor/lingbot.ort.metadata.json',
      contractAssetPath: 'assets/indoor/lingbot.contract.json',
      expectedModelId: 'YOUR_VERIFIED_MODEL_ID',
      expectedModelVersion: 'YOUR_VERIFIED_MODEL_VERSION',
      expectedSha256: '0000000000000000000000000000000000000000000000000000000000000000',
    ),
  ),
);

await engine.initialize();
await engine.start();

final subscription = engine.localization.listen((state) {
  switch (state) {
    case Tracking():
      // Only Tracking.pose is currently usable.
    case Degraded():
      // Evidence is insufficient for a current usable pose.
    case Lost():
      // Localization is unusable; lastKnownPose is diagnostic history only.
    case Unavailable():
      // Required capability/model/runtime cannot operate.
    case Initializing():
      // Awaiting fresh valid evidence.
  }
});
```

Lifecycle calls run one at a time in call order, so overlapping `initialize`, `start`, `stop`, and `dispose` calls never race. `stop()` leaves the state at `Lost(reason: LocalizationLossReason.stopped)`; evidence that arrives while the engine is not running is ignored, and a native loss or an app moving to the background drops the anchor until fresh geometry evidence arrives. The native runtime exists once per Flutter engine, so only one `IndoorSpatialEngine` may own it at a time: dispose the current engine before initializing another one.

By default, failure to initialize the preferred hardware execution provider is fail-closed. `ExecutionProviderFailurePolicy.allowCpuOnly` is available only as an explicit application decision. CPU fallback for unsupported graph nodes remains part of a successfully configured CoreML/NNAPI session either way.

## Coordinate and time contract

The shared convention is:

- right-handed coordinates;
- meters;
- `+X` right, `+Y` up, `-Z` forward at identity;
- quaternion order `[x, y, z, w]`;
- `SpatialPose` means **device -> current localization frame**;
- AR/model observations use capture/source monotonic timestamps in microseconds;
- inference-completion time is never substituted for observation time;
- AR session epoch and model epoch are independent.

## Platform configuration

### Android

The plugin pins:

```text
minSdk 27
compileSdk 36
targetSdk 36 (lint and unit tests; the consuming app sets its own targetSdk)
com.google.ar:core:1.54.0
com.microsoft.onnxruntime:onnxruntime-android:1.30.0
```

The manifest declares camera permission and AR Required metadata. ARCore is the sole camera/session owner. Model validation, ONNX Runtime, and ARCore session control run on one background thread; replies and events are delivered on the main thread. Initialization requires Google Play Services for AR to be installed and current (`SUPPORTED_INSTALLED`), and the loaded ONNX Runtime library must report the model's expected version.

The consuming application supplies the Android toolchain. Flutter 3.50 requires at least Android Gradle Plugin 9.1.1 and Gradle 9.3.1, and the application's `minSdk` must be raised to `27` to match this plugin.

### iOS

The podspec pins:

```text
iOS deployment target 26.0
onnxruntime-objc 1.30.0
```

CoreML is registered before ORT session creation. ARKit is the sole camera/session owner. The consuming iOS application must provide an `NSCameraUsageDescription` entry in its `Info.plist`; the plugin never supplies application-facing permission copy on the app's behalf.

Artifact validation and ORT session creation run on a background queue; ARKit callbacks and events stay on the main thread. Background/foreground handling uses Flutter's scene lifecycle (`addSceneDelegate:`), so the app must use the UIScene lifecycle with `FlutterSceneDelegate`, as current Flutter templates do. The linked ONNX Runtime must report the model's expected version (`ORTVersion()`). The pod ships a privacy manifest (`PrivacyInfo.xcprivacy`) declaring no tracking, no collected data, and no required-reason APIs.

## Verification

The repository includes deterministic Dart tests for transforms, fusion, timestamp/epoch rejection, lifecycle/error-state behavior, and native-runtime ownership, a widget test for the example, and JVM unit tests for the Android configuration parser (`./gradlew :indoor_spatial_engine:testDebugUnitTest` from a generated host app). Physical-device validation remains mandatory for CoreML/NNAPI execution, numerical parity, camera preprocessing, sustained latency, memory, and thermal behavior.

Every change must pass `flutter analyze --fatal-infos --fatal-warnings`, `flutter test`, `dart format --output=none --set-exit-if-changed lib test example/lib example/test`, an Android release build, the plugin's Android lint (`abortOnError`, `warningsAsErrors`), and an iOS build (`flutter build ios --no-codesign`) in the target toolchains before release. See `CHANGELOG.md` for the most recent verification status; device validation is still required.

## What is still required for production inference

The missing external model package must include the actual `.ort` artifact plus validated fixtures/contracts for:

- input names, shapes, data types, RGB/BGR ordering;
- orientation/mirroring/resize/crop/interpolation;
- normalization and tensor layout;
- transformed camera intrinsics;
- state inputs/outputs and reset semantics;
- output tensor names/shapes/types;
- pose/geometry decoding;
- coordinate-frame and scale semantics;
- golden preprocessing and inference fixtures.

Until those are supplied and implemented, initialization returns `modelContractMismatch` by design.

## License

MIT — see [`LICENSE`](LICENSE). Third-party notices are in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
