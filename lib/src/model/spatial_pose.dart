import 'coordinate_frame_id.dart';
import 'vector.dart';

/// Transform from device coordinates into [frameId].
///
/// Right-handed, in meters, with `+X` right, `+Y` up, and `-Z` forward at
/// identity. The orientation is normalized on construction.
final class SpatialPose {
  /// Creates a pose. Throws an [ArgumentError] for non-finite values.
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

  /// Device position in [frameId], in meters.
  final Vector3 positionMeters;

  /// Normalized device orientation in [frameId].
  final Quaternion orientation;

  /// Native monotonic capture timestamp, in microseconds.
  final int timestampUs;

  /// AR session epoch the pose belongs to.
  final int sessionEpoch;

  /// Frame the pose is expressed in.
  final CoordinateFrameId frameId;

  /// Returns a copy of this pose with [newTimestampUs].

  SpatialPose withTimestamp(int newTimestampUs) => SpatialPose(
    positionMeters: positionMeters,
    orientation: orientation,
    timestampUs: newTimestampUs,
    sessionEpoch: sessionEpoch,
    frameId: frameId,
  );

  /// Serializes this pose for platform channels and logging.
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

/// Rigid-body transform (rotation followed by translation).
final class RigidTransform {
  /// Creates a transform. Throws an [ArgumentError] for non-finite values.
  RigidTransform({required this.translation, required Quaternion rotation})
    : rotation = rotation.normalized() {
    if (!translation.isFinite || !this.rotation.isFinite) {
      throw ArgumentError('RigidTransform values must be finite.');
    }
  }

  /// Translation, in meters.
  final Vector3 translation;

  /// Normalized rotation.
  final Quaternion rotation;

  /// The identity transform.
  static final identity = RigidTransform(
    translation: Vector3.zero,
    rotation: Quaternion.identity,
  );

  /// Returns `this * child`: applies [child] first, then this transform.
  RigidTransform compose(RigidTransform child) => RigidTransform(
    translation: translation + rotation.rotate(child.translation),
    rotation: rotation * child.rotation,
  );

  /// Returns the inverse transform.
  RigidTransform inverse() {
    final inverseRotation = rotation.inverse().normalized();
    return RigidTransform(
      translation: inverseRotation.rotate(-translation),
      rotation: inverseRotation,
    );
  }

  /// Creates the transform that maps device coordinates into the pose frame.
  factory RigidTransform.fromPose(SpatialPose pose) => RigidTransform(
    translation: pose.positionMeters,
    rotation: pose.orientation,
  );
}
