import 'localization_evidence.dart';
import 'localization_quality.dart';
import 'localization_reason.dart';
import 'spatial_pose.dart';

/// Localization result published by `IndoorSpatialEngine.localization`.
///
/// The hierarchy is sealed, so a `switch` over it is exhaustive. Only
/// [Tracking.pose] is a usable pose; every other state means the application
/// must not act on a position.
sealed class LocalizationState {
  /// Base constructor for the sealed subclasses.
  const LocalizationState();
}

/// The engine is waiting for fresh, valid AR and geometry evidence.
final class Initializing extends LocalizationState {
  /// Creates the initializing state.
  const Initializing();
}

/// A usable, current pose backed by consistent evidence.
final class Tracking extends LocalizationState {
  /// Creates a tracking state.
  const Tracking({
    required this.pose,
    required this.quality,
    required this.evidence,
  });

  /// Device pose in the localization frame. This is the only usable pose.
  final SpatialPose pose;

  /// Quality grade of [pose].
  final LocalizationQuality quality;

  /// Evidence that produced [pose].
  final LocalizationEvidence evidence;
}

/// Evidence exists but is not sufficient for a current usable pose, for
/// example because the anchoring geometry is getting old or AR tracking is
/// limited.
final class Degraded extends LocalizationState {
  /// Creates a degraded state.
  const Degraded({required this.evidence, this.lastKnownPose});

  /// Evidence that was evaluated.
  final LocalizationEvidence evidence;

  /// Last usable pose, for diagnostics only. Do not use it as a position.
  final SpatialPose? lastKnownPose;
}

/// Localization is unusable until fresh evidence restores [Tracking].
final class Lost extends LocalizationState {
  /// Creates a lost state.
  const Lost({required this.reason, this.lastKnownPose});

  /// Why localization was lost.
  final LocalizationLossReason reason;

  /// Last usable pose, for diagnostics only. Do not use it as a position.
  final SpatialPose? lastKnownPose;
}

/// A required capability, model, or runtime cannot operate.
final class Unavailable extends LocalizationState {
  /// Creates an unavailable state.
  const Unavailable({required this.reason, this.message});

  /// Why the engine cannot operate.
  final LocalizationUnavailableReason reason;

  /// Optional native or Dart error detail, for diagnostics.
  final String? message;
}
