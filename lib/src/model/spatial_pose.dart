import 'coordinate_frame_id.dart';
import 'vector.dart';

/// Transform from device coordinates into [frameId].
final class SpatialPose {
  SpatialPose({
    required this.positionMeters,
    required Quaternion orientation,
    required this.timestampUs,
    required this.sessionEpoch,
    required this.frameId,
  }) : orientation = orientation.normalized() {
    if (!positionMeters.isFinite || !this.orientation.isFinite) {
      throw ArgumentError('SpatialPose values must be finite.');
    }
  }

  final Vector3 positionMeters;
  final Quaternion orientation;
  final int timestampUs;
  final int sessionEpoch;
  final CoordinateFrameId frameId;

  SpatialPose withTimestamp(int newTimestampUs) => SpatialPose(
        positionMeters: positionMeters,
        orientation: orientation,
        timestampUs: newTimestampUs,
        sessionEpoch: sessionEpoch,
        frameId: frameId,
      );

  Map<String, Object> toMap() => <String, Object>{
        'position': positionMeters.toList(),
        'orientation': orientation.toList(),
        'timestampUs': timestampUs,
        'sessionEpoch': sessionEpoch,
        'frameId': frameId.value,
      };

  @override
  String toString() =>
      'SpatialPose(position: $positionMeters, orientation: $orientation, '
      'timestampUs: $timestampUs, epoch: $sessionEpoch, frame: $frameId)';
}

final class RigidTransform {
  RigidTransform({required this.translation, required Quaternion rotation})
      : rotation = rotation.normalized() {
    if (!translation.isFinite || !this.rotation.isFinite) {
      throw ArgumentError('RigidTransform values must be finite.');
    }
  }

  final Vector3 translation;
  final Quaternion rotation;

  static final identity = RigidTransform(
    translation: Vector3.zero,
    rotation: Quaternion.identity,
  );

  RigidTransform compose(RigidTransform child) => RigidTransform(
        translation: translation + rotation.rotate(child.translation),
        rotation: rotation * child.rotation,
      );

  RigidTransform inverse() {
    final inverseRotation = rotation.inverse().normalized();
    return RigidTransform(
      translation: inverseRotation.rotate(-translation),
      rotation: inverseRotation,
    );
  }

  factory RigidTransform.fromPose(SpatialPose pose) => RigidTransform(
        translation: pose.positionMeters,
        rotation: pose.orientation,
      );
}
