import '../model/spatial_pose.dart';

/// A decoded, platform-independent geometry result produced from one camera frame.
///
/// [devicePoseInModelFrame] is the transform from device coordinates into the
/// model/localization frame at [sourceTimestampUs]. The native model adapter is
/// responsible for producing this only when the external model contract defines
/// those semantics. The runtime must fail closed otherwise.
final class GeometryObservation {
  const GeometryObservation({
    required this.devicePoseInModelFrame,
    required this.sourceTimestampUs,
    required this.arSessionEpoch,
    required this.modelEpoch,
    required this.geometryConsistent,
    required this.scaleValid,
  });

  final SpatialPose devicePoseInModelFrame;
  final int sourceTimestampUs;
  final int arSessionEpoch;
  final int modelEpoch;
  final bool geometryConsistent;
  final bool scaleValid;
}
