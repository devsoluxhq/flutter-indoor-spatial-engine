import '../fusion/spatial_fusion_config.dart';
import 'model_artifact.dart';

enum ExecutionProviderFailurePolicy {
  failClosed,
  allowCpuOnly,
}

final class IndoorSpatialEngineConfig {
  const IndoorSpatialEngineConfig({
    required this.model,
    this.fusion = const SpatialFusionConfig(),
    this.providerFailurePolicy = ExecutionProviderFailurePolicy.failClosed,
  });

  final ModelArtifactSpec model;
  final SpatialFusionConfig fusion;
  final ExecutionProviderFailurePolicy providerFailurePolicy;

  Map<String, Object> toMap() => <String, Object>{
        'model': model.toMap(),
        'providerFailurePolicy': providerFailurePolicy.name,
      };
}
