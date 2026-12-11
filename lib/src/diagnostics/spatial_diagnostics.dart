/// Snapshot of native runtime diagnostics published by
/// `IndoorSpatialEngine.diagnostics`.
///
/// Fields the native runtime has not reported are `null` (counters `0`). The
/// current runtime reports the platform, AR capability, model identity, ONNX
/// Runtime version, execution provider status, and AR session epoch;
/// inference timing and frame counters are reserved for the model adapter.
final class SpatialDiagnostics {
  /// Creates a diagnostics snapshot.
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

  /// Native platform name (`android` or `ios`).
  final String? platform;

  /// AR framework in use (`ARKit` or `ARCore`).
  final String? arCapability;

  /// Native AR tracking state.
  final String? arTrackingState;

  /// Validated model version.
  final String? modelVersion;

  /// Validated model SHA-256.
  final String? modelSha256;

  /// Version of the linked ONNX Runtime.
  final String? onnxRuntimeVersion;

  /// Preferred execution provider (CoreML or NNAPI).
  final String? preferredExecutionProvider;

  /// Result of the execution-provider initialization.
  final String? providerInitialization;

  /// Duration of the last inference, in microseconds.
  final int? inferenceDurationUs;

  /// Age of the last source frame, in microseconds.
  final int? sourceFrameAgeUs;

  /// Number of frames received from the AR session.
  final int rawFrameCount;

  /// Number of frames accepted for processing.
  final int acceptedFrameCount;

  /// Number of frames dropped.
  final int droppedFrameCount;

  /// Latest timestamp skew between geometry and AR evidence, in
  /// microseconds.
  final int? timestampSkewUs;

  /// Current AR session epoch.
  final int? arSessionEpoch;

  /// Current model session epoch.
  final int? modelEpoch;

  /// Last native error message.
  final String? lastError;

  /// Decodes a diagnostics event map sent by the native runtime.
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
        acceptedFrameCount: (map['acceptedFrameCount'] as num?)?.toInt() ?? 0,
        droppedFrameCount: (map['droppedFrameCount'] as num?)?.toInt() ?? 0,
        timestampSkewUs: (map['timestampSkewUs'] as num?)?.toInt(),
        arSessionEpoch: (map['arSessionEpoch'] as num?)?.toInt(),
        modelEpoch: (map['modelEpoch'] as num?)?.toInt(),
        lastError: map['lastError'] as String?,
      );
}
