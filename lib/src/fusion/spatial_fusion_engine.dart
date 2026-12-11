import '../ar/ar_sample.dart';
import '../ar/ar_tracking_state.dart';
import '../geometry/geometry_observation.dart';
import '../model/coordinate_frame_id.dart';
import '../model/localization_evidence.dart';
import '../model/localization_quality.dart';
import '../model/localization_reason.dart';
import '../model/localization_state.dart';
import '../model/spatial_pose.dart';
import 'spatial_fusion_config.dart';
import 'temporal_pose_buffer.dart';

final class SpatialFusionEngine {
  SpatialFusionEngine(this.config)
    : _poses = TemporalPoseBuffer(capacity: config.maxPoseBufferSamples);

  final SpatialFusionConfig config;
  final TemporalPoseBuffer _poses;

  RigidTransform? _modelFromAr;
  int? _anchorArEpoch;
  int? _anchorModelEpoch;
  int? _latestModelEpoch;
  CoordinateFrameId? _anchorFrameId;
  int? _lastGeometryTimestampUs;
  int? _lastTimestampSkewUs;
  bool _geometryConsistent = false;
  bool _scaleValid = false;
  SpatialPose? _lastKnownPose;

  void reset() {
    _poses.clear();
    _invalidateAnchor();
    _latestModelEpoch = null;
    _lastKnownPose = null;
  }

  /// Drops the model-from-AR anchor so that only new geometry evidence can
  /// restore [Tracking], and reports [reason] with the last known pose.
  Lost invalidate(LocalizationLossReason reason) {
    _invalidateAnchor();
    return Lost(reason: reason, lastKnownPose: _lastKnownPose);
  }

  LocalizationState addArSample(ArSample sample) {
    final previousEpoch = _poses.currentEpoch;
    final accepted = _poses.add(sample);
    if (!accepted) {
      final latest = _poses.latest;
      return latest == null ? const Initializing() : _evaluate(latest);
    }
    if (previousEpoch != null && previousEpoch != sample.pose.sessionEpoch) {
      _invalidateAnchor();
      return Lost(
        reason: LocalizationLossReason.sessionRestarted,
        lastKnownPose: _lastKnownPose,
      );
    }
    return _evaluate(sample);
  }

  LocalizationState addGeometryObservation(GeometryObservation observation) {
    final latest = _poses.latest;
    if (latest == null) {
      return const Initializing();
    }
    if (observation.arSessionEpoch != latest.pose.sessionEpoch) {
      return _modelFromAr == null
          ? Lost(
              reason: LocalizationLossReason.sessionRestarted,
              lastKnownPose: _lastKnownPose,
            )
          : _evaluate(latest);
    }
    if (observation.modelEpoch <= 0) {
      _invalidateAnchor();
      return Lost(
        reason: LocalizationLossReason.modelStateInvalid,
        lastKnownPose: _lastKnownPose,
      );
    }
    final latestModelEpoch = _latestModelEpoch;
    if (latestModelEpoch != null && observation.modelEpoch < latestModelEpoch) {
      return _modelFromAr == null
          ? Lost(
              reason: LocalizationLossReason.modelSessionRestarted,
              lastKnownPose: _lastKnownPose,
            )
          : _evaluate(latest);
    }
    if (latestModelEpoch == null || observation.modelEpoch > latestModelEpoch) {
      _latestModelEpoch = observation.modelEpoch;
      _invalidateAnchor();
    }
    if (observation.devicePoseInModelFrame.timestampUs !=
            observation.sourceTimestampUs ||
        observation.devicePoseInModelFrame.sessionEpoch !=
            observation.arSessionEpoch) {
      _invalidateAnchor();
      return Lost(
        reason: LocalizationLossReason.modelOutputInvalid,
        lastKnownPose: _lastKnownPose,
      );
    }
    if (!observation.scaleValid) {
      _invalidateAnchor();
      return Lost(
        reason: LocalizationLossReason.scaleInvalid,
        lastKnownPose: _lastKnownPose,
      );
    }
    if (!observation.geometryConsistent) {
      _invalidateAnchor();
      return Lost(
        reason: LocalizationLossReason.geometryInconsistent,
        lastKnownPose: _lastKnownPose,
      );
    }

    final sourceAr = _poses.nearestTracking(
      timestampUs: observation.sourceTimestampUs,
      sessionEpoch: observation.arSessionEpoch,
    );
    if (sourceAr == null) {
      return _modelFromAr == null
          ? Lost(
              reason: LocalizationLossReason.observationsStale,
              lastKnownPose: _lastKnownPose,
            )
          : _evaluate(latest);
    }
    final skewUs = (sourceAr.pose.timestampUs - observation.sourceTimestampUs)
        .abs();
    if (skewUs > config.maxTimestampSkewUs) {
      return _modelFromAr == null
          ? Lost(
              reason: LocalizationLossReason.observationsStale,
              lastKnownPose: _lastKnownPose,
            )
          : _evaluate(latest);
    }

    final modelFromDevice = RigidTransform.fromPose(
      observation.devicePoseInModelFrame,
    );
    final arFromDevice = RigidTransform.fromPose(sourceAr.pose);
    _modelFromAr = modelFromDevice.compose(arFromDevice.inverse());
    _anchorArEpoch = observation.arSessionEpoch;
    _anchorModelEpoch = observation.modelEpoch;
    _anchorFrameId = observation.devicePoseInModelFrame.frameId;
    _lastGeometryTimestampUs = observation.sourceTimestampUs;
    _lastTimestampSkewUs = skewUs;
    _geometryConsistent = true;
    _scaleValid = true;
    return _evaluate(latest);
  }

  LocalizationState _evaluate(ArSample latest) {
    if (latest.trackingState == ArTrackingState.relocalizing) {
      return Lost(
        reason: LocalizationLossReason.relocalizing,
        lastKnownPose: _lastKnownPose,
      );
    }
    if (latest.trackingState == ArTrackingState.stopped) {
      return Lost(
        reason: LocalizationLossReason.arTrackingLost,
        lastKnownPose: _lastKnownPose,
      );
    }

    final anchor = _modelFromAr;
    final geometryTimestampUs = _lastGeometryTimestampUs;
    final skewUs = _lastTimestampSkewUs;
    final modelEpoch = _anchorModelEpoch;
    final frameId = _anchorFrameId;
    if (anchor == null ||
        geometryTimestampUs == null ||
        skewUs == null ||
        modelEpoch == null ||
        frameId == null ||
        _anchorArEpoch != latest.pose.sessionEpoch) {
      return const Initializing();
    }

    final geometryAgeUs = latest.pose.timestampUs - geometryTimestampUs;
    if (geometryAgeUs < 0 || geometryAgeUs > config.lostGeometryAgeUs) {
      return Lost(
        reason: LocalizationLossReason.observationsStale,
        lastKnownPose: _lastKnownPose,
      );
    }

    final evidence = LocalizationEvidence(
      arTimestampUs: latest.pose.timestampUs,
      geometryTimestampUs: geometryTimestampUs,
      timestampSkewUs: skewUs,
      arSessionEpoch: latest.pose.sessionEpoch,
      modelEpoch: modelEpoch,
      arTrackingState: latest.trackingState,
      geometryConsistent: _geometryConsistent,
      scaleValid: _scaleValid,
      anchorValid: true,
    );

    if (geometryAgeUs > config.maxGeometryAgeUs ||
        latest.trackingState == ArTrackingState.limited) {
      return Degraded(evidence: evidence, lastKnownPose: _lastKnownPose);
    }

    final arFromDevice = RigidTransform.fromPose(latest.pose);
    final modelFromDevice = anchor.compose(arFromDevice);
    final pose = SpatialPose(
      positionMeters: modelFromDevice.translation,
      orientation: modelFromDevice.rotation,
      timestampUs: latest.pose.timestampUs,
      sessionEpoch: latest.pose.sessionEpoch,
      frameId: frameId,
    );
    _lastKnownPose = pose;
    final quality =
        skewUs <= config.goodTimestampSkewUs &&
            latest.trackingState == ArTrackingState.tracking
        ? LocalizationQuality.good
        : LocalizationQuality.limited;
    return Tracking(pose: pose, quality: quality, evidence: evidence);
  }

  void _invalidateAnchor() {
    _modelFromAr = null;
    _anchorArEpoch = null;
    _anchorModelEpoch = null;
    _anchorFrameId = null;
    _lastGeometryTimestampUs = null;
    _lastTimestampSkewUs = null;
    _geometryConsistent = false;
    _scaleValid = false;
  }
}
