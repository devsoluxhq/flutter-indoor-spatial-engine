final class SpatialDiagnostics {
  const SpatialDiagnostics({
    this.platform,
    this.arCapability,
    this.arTrackingState,
    this.modelVersion,
    this.modelSha256,
    this.onnxRuntimeVersion,
    this.preferredExecutionProvider,
    this.providerInitialization,
    this.inferenceDurationUs,
    this.sourceFrameAgeUs,
    this.rawFrameCount = 0,
    this.acceptedFrameCount = 0,
    this.droppedFrameCount = 0,
    this.timestampSkewUs,
    this.arSessionEpoch,
    this.modelEpoch,
    this.lastError,
  });

  final String? platform;
  final String? arCapability;
  final String? arTrackingState;
  final String? modelVersion;
  final String? modelSha256;
  final String? onnxRuntimeVersion;
  final String? preferredExecutionProvider;
  final String? providerInitialization;
  final int? inferenceDurationUs;
  final int? sourceFrameAgeUs;
  final int rawFrameCount;
  final int acceptedFrameCount;
  final int droppedFrameCount;
  final int? timestampSkewUs;
  final int? arSessionEpoch;
  final int? modelEpoch;
  final String? lastError;

  factory SpatialDiagnostics.fromMap(Map<Object?, Object?> map) =>
      SpatialDiagnostics(
        platform: map['platform'] as String?,
        arCapability: map['arCapability'] as String?,
        arTrackingState: map['arTrackingState'] as String?,
        modelVersion: map['modelVersion'] as String?,
        modelSha256: map['modelSha256'] as String?,
        onnxRuntimeVersion: map['onnxRuntimeVersion'] as String?,
        preferredExecutionProvider:
            map['preferredExecutionProvider'] as String?,
        providerInitialization: map['providerInitialization'] as String?,
        inferenceDurationUs: (map['inferenceDurationUs'] as num?)?.toInt(),
        sourceFrameAgeUs: (map['sourceFrameAgeUs'] as num?)?.toInt(),
        rawFrameCount: (map['rawFrameCount'] as num?)?.toInt() ?? 0,
        acceptedFrameCount:
            (map['acceptedFrameCount'] as num?)?.toInt() ?? 0,
        droppedFrameCount: (map['droppedFrameCount'] as num?)?.toInt() ?? 0,
        timestampSkewUs: (map['timestampSkewUs'] as num?)?.toInt(),
        arSessionEpoch: (map['arSessionEpoch'] as num?)?.toInt(),
        modelEpoch: (map['modelEpoch'] as num?)?.toInt(),
        lastError: map['lastError'] as String?,
      );
}
