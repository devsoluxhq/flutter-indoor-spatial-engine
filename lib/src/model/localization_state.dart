import 'localization_evidence.dart';
import 'localization_quality.dart';
import 'localization_reason.dart';
import 'spatial_pose.dart';

sealed class LocalizationState {
  const LocalizationState();
}

final class Initializing extends LocalizationState {
  const Initializing();
}

final class Tracking extends LocalizationState {
  const Tracking({
    required this.pose,
    required this.quality,
    required this.evidence,
  });

  final SpatialPose pose;
  final LocalizationQuality quality;
  final LocalizationEvidence evidence;
}

final class Degraded extends LocalizationState {
  const Degraded({required this.evidence, this.lastKnownPose});

  final LocalizationEvidence evidence;
  final SpatialPose? lastKnownPose;
}

final class Lost extends LocalizationState {
  const Lost({required this.reason, this.lastKnownPose});

  final LocalizationLossReason reason;
  final SpatialPose? lastKnownPose;
}

final class Unavailable extends LocalizationState {
  const Unavailable({required this.reason, this.message});

  final LocalizationUnavailableReason reason;
  final String? message;
}
