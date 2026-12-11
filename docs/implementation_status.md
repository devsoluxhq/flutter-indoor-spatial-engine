# Implementation status

Status of version `1.0.0`. `CHANGELOG.md` lists the verification performed
for each release.

## Implemented

- Public Dart API, typed localization states, reasons, evidence, and
  diagnostics.
- Deterministic spatial fusion: bounded pose history, temporal matching,
  AR and model epoch rejection, stale and out-of-order rejection, and
  freshness, scale, and geometry gating.
- Serialized lifecycle with a single native runtime owner.
- Android (API 27+): ARCore 1.54.0 session ownership, camera permission,
  ONNX Runtime 1.30.0 with NNAPI, strict artifact and contract validation.
- iOS (26.0+): ARKit world tracking, ONNX Runtime 1.30.0 with CoreML, strict
  artifact and contract validation, UIScene lifecycle, privacy manifest.
- Explicit CPU-only policy when the preferred execution provider fails;
  normal ONNX Runtime CPU fallback for unsupported nodes otherwise.

## Intentionally blocked

These need the verified model contract and golden fixtures, which are not
part of this repository:

- camera-frame preprocessing and transformed intrinsics;
- model input, output, and state handling;
- geometry and pose decoding;
- model-specific coordinate and scale semantics.

Until they exist, native initialization fails with `modelContractMismatch`
after validating the artifact and creating the ONNX Runtime session.

## Not verified yet

- Full iOS build: the ONNX Runtime 1.30.0 pods could not be downloaded at
  release time (`download.onnxruntime.ai` served a TLS certificate for another
  host); the Objective-C sources were compile-checked instead.
- Physical-device behavior on iOS and Android, CoreML/NNAPI graph
  partitioning, numerical parity, latency, memory, and thermal behavior.

## Production gate

Do not treat the runtime as production-ready until the model contract and
artifact are supplied, the native adapter is implemented against golden
fixtures, all builds and tests pass, and real-device validation passes on at
least one iOS 26+ device and one ARCore-supported Android API 27+ device.
