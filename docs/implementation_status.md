# Implementation status

## Implemented

- Flutter plugin package metadata and public API (`1.0.0`, `com.devsolux.isengine`).
- iOS deployment target `26.0`.
- Android `minSdk 27`, `compileSdk 36`, `targetSdk 36`.
- Pinned ONNX Runtime `1.30.0` on both platforms.
- Pinned ARCore `1.54.0` on Android.
- ARKit and ARCore capability/session setup.
- One authoritative AR camera/session owner per platform.
- Converter metadata + model SHA-256 + semantic-contract validation.
- Android verifies temporary model bytes before atomic known-good replacement.
- CoreML EP registration on iOS and NNAPI registration on Android.
- Explicit optional CPU-only initialization policy when preferred EP registration itself fails.
- Normal ORT CPU fallback retained for unsupported nodes in CoreML/NNAPI sessions.
- Capture/source monotonic timestamps and AR session epochs.
- Platform-independent spatial pose, typed states/reasons/evidence, diagnostics.
- Deterministic temporal pose buffer and spatial fusion.
- Cross-epoch rejection, stale-observation rejection, stale model-epoch rejection, and out-of-order AR-sample rejection.
- Invalid model output/scale/geometry invalidates the anchor until fresh evidence arrives.
- Lifecycle idempotence/cleanup boundaries.
- Unit-test sources for math, fusion, event decoding, and engine lifecycle.

## Intentionally blocked / not claimed

- Model inference and preprocessing: blocked by missing verified model semantic contract and model artifact.
- Stateful model progression: blocked by missing model state contract.
- Camera-frame-to-model preprocessing: blocked by missing image/tensor contract.
- Geometry output decoding: blocked by missing output contract.
- Full CoreML/NNAPI graph offload: not claimed; provider registration is not equivalent to full graph execution.
- `flutter analyze`, `flutter test`, Android build, iOS build: not executed in this environment because the respective SDK/toolchains are not installed.
- Physical-device validation/performance: not executed.

## Production release gate

Do not publish this package as production-ready until the missing model contract/artifact is supplied, the native adapter is implemented against golden fixtures, all automated builds/tests pass, and real-device validation passes on at least one iOS 26+ device and one ARCore-supported Android API 27+ device.
