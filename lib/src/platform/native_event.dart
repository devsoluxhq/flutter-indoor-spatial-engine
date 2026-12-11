import '../ar/ar_sample.dart';
import '../ar/ar_tracking_state.dart';
import '../diagnostics/spatial_diagnostics.dart';
import '../geometry/geometry_observation.dart';
import '../model/coordinate_frame_id.dart';
import '../model/localization_reason.dart';
import '../model/spatial_pose.dart';
import '../model/vector.dart';

sealed class NativeEvent {
  const NativeEvent();

  factory NativeEvent.fromMap(Map<Object?, Object?> map) {
    final type = map['type'];
    switch (type) {
      case 'arSample':
        return NativeArSampleEvent(_parseArSample(map));
      case 'geometryObservation':
        return NativeGeometryObservationEvent(_parseGeometry(map));
      case 'diagnostics':
        return NativeDiagnosticsEvent(SpatialDiagnostics.fromMap(map));
      case 'unavailable':
        return NativeUnavailableEvent(
          reason: _unavailableReason(map['reason'] as String?),
          message: map['message'] as String?,
        );
      case 'loss':
        return NativeLossEvent(
          reason: _lossReason(map['reason'] as String?),
          message: map['message'] as String?,
        );
      default:
        throw FormatException('Unknown native event type: $type');
    }
  }
}

final class NativeArSampleEvent extends NativeEvent {
  const NativeArSampleEvent(this.sample);
  final ArSample sample;
}

final class NativeGeometryObservationEvent extends NativeEvent {
  const NativeGeometryObservationEvent(this.observation);
  final GeometryObservation observation;
}

final class NativeDiagnosticsEvent extends NativeEvent {
  const NativeDiagnosticsEvent(this.diagnostics);
  final SpatialDiagnostics diagnostics;
}

final class NativeUnavailableEvent extends NativeEvent {
  const NativeUnavailableEvent({required this.reason, this.message});
  final LocalizationUnavailableReason reason;
  final String? message;
}

final class NativeLossEvent extends NativeEvent {
  const NativeLossEvent({required this.reason, this.message});
  final LocalizationLossReason reason;
  final String? message;
}

ArSample _parseArSample(Map<Object?, Object?> map) {
  final pose = _parsePose(map['pose'] as Map<Object?, Object?>);
  final trackingName = map['trackingState'] as String? ?? 'stopped';
  return ArSample(
    pose: pose,
    trackingState: ArTrackingState.values.firstWhere(
      (state) => state.name == trackingName,
      orElse: () => ArTrackingState.stopped,
    ),
  );
}

GeometryObservation _parseGeometry(Map<Object?, Object?> map) {
  final pose = _parsePose(map['pose'] as Map<Object?, Object?>);
  return GeometryObservation(
    devicePoseInModelFrame: pose,
    sourceTimestampUs: (map['sourceTimestampUs'] as num).toInt(),
    arSessionEpoch: (map['arSessionEpoch'] as num).toInt(),
    modelEpoch: (map['modelEpoch'] as num).toInt(),
    geometryConsistent: map['geometryConsistent'] as bool? ?? false,
    scaleValid: map['scaleValid'] as bool? ?? false,
  );
}

SpatialPose _parsePose(Map<Object?, Object?> map) {
  final position = (map['position'] as List<Object?>);
  final orientation = (map['orientation'] as List<Object?>);
  return SpatialPose(
    positionMeters: Vector3.fromList(position),
    orientation: Quaternion.fromList(orientation),
    timestampUs: (map['timestampUs'] as num).toInt(),
    sessionEpoch: (map['sessionEpoch'] as num).toInt(),
    frameId: CoordinateFrameId(map['frameId'] as String),
  );
}

LocalizationUnavailableReason _unavailableReason(String? value) =>
    LocalizationUnavailableReason.values.firstWhere(
      (reason) => reason.name == value,
      orElse: () => LocalizationUnavailableReason.internalError,
    );

LocalizationLossReason _lossReason(String? value) =>
    LocalizationLossReason.values.firstWhere(
      (reason) => reason.name == value,
      orElse: () => LocalizationLossReason.modelOutputInvalid,
    );
