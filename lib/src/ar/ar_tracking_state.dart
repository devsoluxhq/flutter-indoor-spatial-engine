/// Tracking quality reported by the native AR session (ARKit or ARCore).
enum ArTrackingState {
  /// The AR session tracks the device normally. Only poses in this state can
  /// anchor model geometry.
  tracking,

  /// Tracking is available but limited, for example because of fast motion
  /// or poor lighting.
  limited,

  /// The AR session is relocalizing after an interruption.
  relocalizing,

  /// The AR session is not tracking (stopped or paused).
  stopped,
}
