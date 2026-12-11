## 1.0.0

- Initial architecture and implementation of `indoor_spatial_engine`.
- iOS 26+ ARKit provider and Android API 27+ ARCore provider.
- ONNX Runtime 1.30.0 session bootstrap with CoreML / NNAPI registration.
- SHA-256 and metadata/contract validation before session creation.
- Deterministic Dart spatial fusion, bounded pose history, epoch rejection, and typed localization states.
- Technical example and model-preparation documentation.
- Fail-closed behavior when the verified model contract/artifact is absent.
