enum LocalizationUnavailableReason {
  unsupportedDevice,
  cameraPermissionDenied,
  arUnavailable,
  arSessionInitializationFailed,
  modelMissing,
  modelIntegrityFailed,
  modelMetadataMissing,
  modelVersionMismatch,
  modelContractMismatch,
  modelRuntimeVersionMismatch,
  modelInitializationFailed,
  executionProviderUnavailable,
  executionProviderInitializationFailed,
  internalError,
}

enum LocalizationLossReason {
  arTrackingLost,
  relocalizing,
  observationsStale,
  geometryInconsistent,
  scaleInvalid,
  anchorInvalid,
  modelInferenceFailed,
  modelOutputInvalid,
  modelStateInvalid,
  sessionRestarted,
  modelSessionRestarted,

  /// The application stopped the engine; only fresh evidence after a restart
  /// can produce a usable pose again.
  stopped,
}
