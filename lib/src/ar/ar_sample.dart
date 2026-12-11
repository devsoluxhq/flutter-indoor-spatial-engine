import '../model/spatial_pose.dart';
import 'ar_tracking_state.dart';

final class ArSample {
  const ArSample({
    required this.pose,
    required this.trackingState,
  });

  final SpatialPose pose;
  final ArTrackingState trackingState;
}
