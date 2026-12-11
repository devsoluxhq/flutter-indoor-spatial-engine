/// Why the engine cannot operate; carried by `Unavailable`.
///
/// Native initialization failures use these names as `PlatformException`
/// codes.
enum LocalizationUnavailableReason {
  /// The device does not support the required AR or runtime capabilities.
  unsupportedDevice,

  /// The user denied camera access.
  cameraPermissionDenied,

  /// ARKit or ARCore is unavailable (for example, Google Play Services for AR
  /// is missing or outdated).
  arUnavailable,

  /// The AR session could not be started.
  arSessionInitializationFailed,

  /// The model asset could not be found.
  modelMissing,

  /// The model bytes do not match the expected SHA-256.
  modelIntegrityFailed,

  /// The converter metadata asset is missing or invalid.
  modelMetadataMissing,

  /// The model identity or version does not match the expected values.
  modelVersionMismatch,

  /// The semantic model contract is missing, invalid, or not supported by
  /// the native runtime adapter. Reported for every model until a verified
  /// model adapter exists.
  modelContractMismatch,

  /// The linked ONNX Runtime version differs from the version the model was
  /// converted for.
  modelRuntimeVersionMismatch,

  /// ONNX Runtime could not create a session for the model.
  modelInitializationFailed,

  /// The preferred execution provider (CoreML or NNAPI) is not available.
  executionProviderUnavailable,

  /// The preferred execution provider failed to initialize.
  executionProviderInitializationFailed,

  /// An unexpected internal error occurred.
  internalError,
}

/// Why localization was lost; carried by `Lost`.
enum LocalizationLossReason {
  /// The AR session stopped tracking.
  arTrackingLost,

  /// The AR session is relocalizing.
  relocalizing,

  /// AR and geometry evidence are too old or too far apart in time.
  observationsStale,

  /// The model reported inconsistent geometry.
  geometryInconsistent,

  /// The model reported an invalid scale.
  scaleInvalid,

  /// The anchor between the AR and model frames is invalid.
  anchorInvalid,

  /// Model inference failed.
  modelInferenceFailed,

  /// The model produced invalid output.
  modelOutputInvalid,

  /// The model reported an invalid model epoch or state.
  modelStateInvalid,

  /// The AR session restarted with a new epoch; the anchor was dropped.
  sessionRestarted,

  /// Geometry from an older model epoch arrived after a newer one.
  modelSessionRestarted,

  /// The application stopped the engine; only fresh evidence after a restart
  /// can produce a usable pose again.
  stopped,
}
