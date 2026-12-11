import '../fusion/spatial_fusion_config.dart';
import 'model_artifact.dart';

/// What to do when the preferred hardware execution provider (CoreML on iOS,
/// NNAPI on Android) fails to initialize.
///
/// Either way, a successfully configured CoreML or NNAPI session keeps the
/// normal ONNX Runtime CPU fallback for unsupported graph nodes.
enum ExecutionProviderFailurePolicy {
  /// Fail initialization (default).
  failClosed,

  /// Continue with a CPU-only ONNX Runtime session. Use only as an explicit
  /// application decision.
  allowCpuOnly,
}

/// Immutable configuration of an `IndoorSpatialEngine`.
final class IndoorSpatialEngineConfig {
  /// Creates an engine configuration.
  const IndoorSpatialEngineConfig({
    required this.model,
    this.fusion = const SpatialFusionConfig(),
    this.providerFailurePolicy = ExecutionProviderFailurePolicy.failClosed,
  });

  /// Approved model artifact identity and asset paths.
  final ModelArtifactSpec model;

  /// Fusion thresholds.
  final SpatialFusionConfig fusion;

  /// Behavior when the preferred execution provider fails to initialize.
  final ExecutionProviderFailurePolicy providerFailurePolicy;

  /// Serializes the native part of this configuration for the platform
  /// channel.
  Map<String, Object> toMap() => <String, Object>{
    'model': model.toMap(),
    'providerFailurePolicy': providerFailurePolicy.name,
  };
}
