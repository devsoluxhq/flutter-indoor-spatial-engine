/// Lifecycle phase of an `IndoorSpatialEngine`.
enum EngineLifecycle {
  /// Constructed; the native runtime has not been initialized yet.
  created,

  /// The model artifact was validated and the native runtime is ready.
  initialized,

  /// AR tracking is running.
  running,

  /// AR tracking was stopped; the engine can be started again.
  stopped,

  /// The native runtime was released; the engine cannot be used anymore.
  disposed,
}
