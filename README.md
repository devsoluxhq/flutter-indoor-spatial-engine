# Indoor Spatial Engine

[![pub package](https://img.shields.io/pub/v/indoor_spatial_engine.svg)](https://pub.dev/packages/indoor_spatial_engine)
[![pub points](https://img.shields.io/pub/points/indoor_spatial_engine)](https://pub.dev/packages/indoor_spatial_engine/score)
[![publisher](https://img.shields.io/pub/publisher/indoor_spatial_engine)](https://pub.dev/publishers/devsolux.com/packages)
[![license: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/blob/main/LICENSE)
![platforms: Android | iOS](https://img.shields.io/badge/platforms-Android%20%7C%20iOS-informational)

A fail-closed indoor localization runtime for Flutter. It combines native AR
tracking (ARKit on iOS, ARCore on Android) with geometry from a verified
ONNX Runtime model, aligns both in time with deterministic Dart spatial
fusion, and reports a pose only when the evidence is current and consistent.

> **Status of 1.0.0: model inference is intentionally disabled.**
> The runtime boundary is complete: AR session ownership, model artifact
> validation, ONNX Runtime session creation with CoreML or NNAPI,
> deterministic fusion, typed states, and a serialized lifecycle. No verified
> model contract ships with this release, so `initialize()` validates your
> model artifact and ONNX Runtime session and then fails with
> `modelContractMismatch` on every device. The engine never guesses tensor
> names, preprocessing, or output semantics. See
> [Production inference](#production-inference).

## Features

- **Fail-closed states.** A sealed `LocalizationState` hierarchy
  (`Initializing`, `Tracking`, `Degraded`, `Lost`, `Unavailable`). Only
  `Tracking.pose` is usable; every other state carries a typed reason.
- **Single AR owner.** ARKit or ARCore is the only camera and session owner.
  Poses carry native monotonic capture timestamps (microseconds) and AR
  session epochs.
- **Artifact validation before any inference.** The model's SHA-256,
  converter metadata, semantic contract identity and versions, and the linked
  ONNX Runtime version are checked before a session is created.
- **ONNX Runtime 1.30.0** with the CoreML execution provider on iOS and NNAPI
  on Android. A CPU-only session after a provider failure is an explicit
  opt-in.
- **Deterministic fusion.** Bounded pose history, temporal matching, epoch,
  staleness, and out-of-order rejection, and freshness, scale, and geometry
  gating. Bad evidence drops the anchor, so stale tracking cannot come back.
- **Serialized lifecycle.** `initialize`, `start`, `stop`, and `dispose` run
  one at a time in call order, and only one engine can own the native runtime.
- **Diagnostics stream** with the platform, model identity, ONNX Runtime
  version, and execution provider status.

## Platform support

| Platform | Minimum OS | AR framework | ONNX Runtime | Preferred execution provider |
|---|---|---|---|---|
| Android | API 27 (Android 8.1) | ARCore `1.54.0`, AR Required | `onnxruntime-android` `1.30.0` | NNAPI |
| iOS | 26.0 | ARKit world tracking | `onnxruntime-objc` `1.30.0` (CocoaPods) | CoreML |

Web, macOS, Windows, and Linux are not supported.

Verification for 1.0.0: Dart unit tests cover fusion, transforms, event
decoding, lifecycle, and runtime ownership; the Android plugin builds in a
release APK and its JVM unit tests pass. The iOS Objective-C sources are
compile-checked, but a full iOS build could not be verified at release time
(see the [changelog](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/blob/v1.0.0/CHANGELOG.md)).
The plugin has not been validated on physical devices.

## Installation

```sh
flutter pub add indoor_spatial_engine
```

or add it to `pubspec.yaml`:

```yaml
dependencies:
  indoor_spatial_engine: ^1.0.0
```

Requires Flutter 3.50.3 or newer (Dart 3.14.3 or newer).

### Android

- Set `minSdk = 27` in the app's `android/app/build.gradle.kts`.
- Use Android Gradle Plugin 9.1.1+ and Gradle 9.3.1+ (Flutter 3.50 minimums).
- The plugin manifest adds the `CAMERA` permission, requires the
  `android.hardware.camera.ar` feature, and marks ARCore as required
  (`com.google.ar.core` = `required`). Google Play therefore offers the app
  only to ARCore-supported devices.
- Google Play Services for AR must be installed and up to date. The plugin
  does not prompt for installation; it reports `arUnavailable` (or
  `unsupportedDevice`) instead.
- The camera permission is requested when `start()` runs.

### iOS

- Set the deployment target to 26.0 (`platform :ios, '26.0'` in the `Podfile`
  and in the Runner project).
- Add `NSCameraUsageDescription` to `ios/Runner/Info.plist`. The plugin never
  supplies permission text on the app's behalf.
- Use the UIScene lifecycle with `FlutterSceneDelegate`, as current Flutter
  templates do; background and foreground handling relies on it.
- The plugin is distributed through CocoaPods. Swift Package Manager is not
  supported yet because ONNX Runtime publishes its iOS runtime only as
  CocoaPods.
- The pod ships a privacy manifest: no tracking, no collected data, and no
  required-reason APIs.

## Model assets

A model bundle consists of three Flutter assets declared by the application:

1. the verified ONNX Runtime model (`.ort`);
2. the converter-generated `<model>.ort.metadata.json`;
3. a separately reviewed semantic contract JSON for the model.

```yaml
flutter:
  assets:
    - assets/indoor/model.ort
    - assets/indoor/model.ort.metadata.json
    - assets/indoor/model.contract.json
```

Model conversion stays outside the app. See
[model preparation](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/blob/v1.0.0/docs/model_preparation.md)
and the
[contract template](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/blob/v1.0.0/docs/required_model_contract.template.json).

## Usage

```dart
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:indoor_spatial_engine/indoor_spatial_engine.dart';

Future<IndoorSpatialEngine?> startLocalization() async {
  final engine = IndoorSpatialEngine(
    config: const IndoorSpatialEngineConfig(
      model: ModelArtifactSpec(
        modelAssetPath: 'assets/indoor/model.ort',
        converterMetadataAssetPath: 'assets/indoor/model.ort.metadata.json',
        contractAssetPath: 'assets/indoor/model.contract.json',
        // Replace with the identity, version, and SHA-256 of your approved
        // model. Never ship placeholder values.
        expectedModelId: 'your-model-id',
        expectedModelVersion: 'your-model-version',
        expectedSha256:
            '0000000000000000000000000000000000000000000000000000000000000000',
      ),
    ),
  );

  final subscription = engine.localization.listen((state) {
    switch (state) {
      case Tracking(:final pose, :final quality):
        // The only usable pose.
        debugPrint('${pose.positionMeters} in ${pose.frameId} ($quality)');
      case Degraded():
        // Evidence is insufficient for a current pose.
        break;
      case Lost(:final reason):
        // Unusable until fresh evidence arrives.
        debugPrint('lost: $reason');
      case Unavailable(:final reason, :final message):
        // A capability, the model, or the runtime cannot operate.
        debugPrint('unavailable: $reason $message');
      case Initializing():
        break;
    }
  });

  try {
    await engine.start(); // Initializes first when needed.
    return engine;
  } on PlatformException catch (error) {
    // In 1.0.0 this is `modelContractMismatch` on every device; see
    // "Production inference". The failed engine is released here.
    debugPrint('start failed: ${error.code}');
    await subscription.cancel();
    await engine.dispose();
    return null;
  }
}
```

When the app no longer needs localization, call `stop()` to pause tracking
or `dispose()` to release the native runtime and close both streams.

### Lifecycle

- `initialize()` validates the artifact and prepares the native runtime;
  `start()` initializes first when needed and then starts AR tracking.
- Calls run one at a time in call order, so overlapping calls never race.
  Calls after `dispose()` fail through their `Future`.
- `stop()` reports `Lost(reason: LocalizationLossReason.stopped)`. Evidence
  that arrives while the engine is not running is ignored.
- A native loss, an AR session reset, or the app moving to the background
  drops the anchor; only fresh geometry evidence restores `Tracking`.
- The native runtime exists once per Flutter engine. A second
  `IndoorSpatialEngine` is rejected with a `StateError` until the first one is
  disposed.
- Native work (validation, ONNX Runtime, AR session control) runs off the UI
  thread; states and diagnostics are delivered on the platform main thread and
  published on asynchronous broadcast streams.

### Configuration

- `ExecutionProviderFailurePolicy.failClosed` (default) fails initialization
  when CoreML or NNAPI cannot be initialized. `allowCpuOnly` continues with a
  CPU-only ONNX Runtime session and should be an explicit product decision.
  A configured CoreML or NNAPI session keeps the normal CPU fallback for
  unsupported graph nodes either way.
- `SpatialFusionConfig` sets the timestamp skew, geometry age, and pose
  history limits used by fusion.

### Coordinate and time contract

- Right-handed coordinates in meters: `+X` right, `+Y` up, `-Z` forward at
  identity. Quaternions use `[x, y, z, w]` order.
- `SpatialPose` is the transform from device coordinates into the current
  localization frame (`frameId`).
- Timestamps are native monotonic capture times in microseconds. Inference
  completion time is never substituted for observation time.
- AR session epochs and model epochs are independent; evidence from an older
  epoch is rejected.

## Production inference

Production localization needs a verified model package that defines:

- input names, shapes, data types, and RGB/BGR order;
- orientation, mirroring, resize, crop, and interpolation;
- normalization and tensor layout;
- transformed camera intrinsics;
- state inputs and outputs and their reset semantics;
- output tensor names, shapes, and types, and pose or geometry decoding;
- coordinate-frame and scale semantics;
- golden preprocessing and inference fixtures.

The native inference adapter is implemented only against such a verified
contract. Until then, initialization fails with `modelContractMismatch`, by
design. Physical-device validation of CoreML/NNAPI execution, numerical
parity, latency, memory, and thermal behavior is also still required.

## Example

[`example/`](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/tree/v1.0.0/example)
contains a diagnostics app. It ships no model and refuses to start until a
verified model bundle is configured. Its README explains how to generate the
Android and iOS runners.

## Documentation

- [API reference](https://pub.dev/documentation/indoor_spatial_engine/latest/)
- [Changelog](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/blob/v1.0.0/CHANGELOG.md)
- [Model preparation](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/blob/v1.0.0/docs/model_preparation.md)

## Contributing and support

Report bugs and request features in the
[issue tracker](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/issues).
See
[CONTRIBUTING.md](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/blob/main/CONTRIBUTING.md)
for local checks, and
[SECURITY.md](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/blob/main/SECURITY.md)
to report vulnerabilities privately.

## License

MIT. See
[LICENSE](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/blob/main/LICENSE)
and the
[third-party notices](https://github.com/devsoluxhq/flutter-indoor-spatial-engine/blob/main/THIRD_PARTY_NOTICES.md).
