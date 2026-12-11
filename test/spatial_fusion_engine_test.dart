import 'package:flutter_test/flutter_test.dart';
import 'package:indoor_spatial_engine/indoor_spatial_engine.dart';
import 'package:indoor_spatial_engine/src/ar/ar_sample.dart';
import 'package:indoor_spatial_engine/src/ar/ar_tracking_state.dart';
import 'package:indoor_spatial_engine/src/fusion/spatial_fusion_engine.dart';
import 'package:indoor_spatial_engine/src/geometry/geometry_observation.dart';

void main() {
  const config = SpatialFusionConfig(
    maxTimestampSkewUs: 80_000,
    goodTimestampSkewUs: 30_000,
    maxGeometryAgeUs: 750_000,
    lostGeometryAgeUs: 2_500_000,
  );

  test('geometry anchors AR motion into model frame', () {
    final fusion = SpatialFusionEngine(config);
    fusion.addArSample(_ar(timestampUs: 1_000_000, x: 0));

    final anchored = fusion.addGeometryObservation(
      _geometry(timestampUs: 1_000_000, modelX: 10),
    );
    expect(anchored, isA<Tracking>());
    expect((anchored as Tracking).pose.positionMeters.x, closeTo(10, 1e-9));

    final moved = fusion.addArSample(_ar(timestampUs: 1_100_000, x: 1));
    expect(moved, isA<Tracking>());
    expect((moved as Tracking).pose.positionMeters.x, closeTo(11, 1e-9));
    expect(moved.pose.frameId, const CoordinateFrameId('model:fixture'));
  });

  test(
    'limited AR tracking degrades instead of publishing a new usable pose',
    () {
      final fusion = SpatialFusionEngine(config);
      fusion.addArSample(_ar(timestampUs: 1_000_000, x: 0));
      fusion.addGeometryObservation(
        _geometry(timestampUs: 1_000_000, modelX: 10),
      );

      final degraded = fusion.addArSample(
        _ar(
          timestampUs: 1_100_000,
          x: 1,
          trackingState: ArTrackingState.limited,
        ),
      );

      expect(degraded, isA<Degraded>());
      expect(
        (degraded as Degraded).lastKnownPose?.positionMeters.x,
        closeTo(10, 1e-9),
      );
    },
  );

  test('stale geometry becomes lost', () {
    final fusion = SpatialFusionEngine(config);
    fusion.addArSample(_ar(timestampUs: 1_000_000, x: 0));
    fusion.addGeometryObservation(
      _geometry(timestampUs: 1_000_000, modelX: 10),
    );

    final state = fusion.addArSample(_ar(timestampUs: 3_600_001, x: 1));

    expect(state, isA<Lost>());
    expect((state as Lost).reason, LocalizationLossReason.observationsStale);
  });

  test('excessive source timestamp skew is rejected', () {
    final fusion = SpatialFusionEngine(config);
    fusion.addArSample(_ar(timestampUs: 1_000_000, x: 0));

    final state = fusion.addGeometryObservation(
      _geometry(timestampUs: 1_100_001, modelX: 10),
    );

    expect(state, isA<Lost>());
    expect((state as Lost).reason, LocalizationLossReason.observationsStale);
  });

  test('AR epoch change invalidates the anchor', () {
    final fusion = SpatialFusionEngine(config);
    fusion.addArSample(_ar(timestampUs: 1_000_000, x: 0));
    fusion.addGeometryObservation(
      _geometry(timestampUs: 1_000_000, modelX: 10),
    );

    final state = fusion.addArSample(
      _ar(timestampUs: 2_000_000, x: 0, arEpoch: 2),
    );

    expect(state, isA<Lost>());
    expect((state as Lost).reason, LocalizationLossReason.sessionRestarted);

    final next = fusion.addArSample(
      _ar(timestampUs: 2_100_000, x: 1, arEpoch: 2),
    );
    expect(next, isA<Initializing>());
  });

  test('invalid scale invalidates an existing anchor until fresh evidence', () {
    final fusion = SpatialFusionEngine(config);
    fusion.addArSample(_ar(timestampUs: 1_000_000, x: 0));
    fusion.addGeometryObservation(
      _geometry(timestampUs: 1_000_000, modelX: 10),
    );

    final invalid = fusion.addGeometryObservation(
      _geometry(timestampUs: 1_000_000, modelX: 10, scaleValid: false),
    );
    expect(invalid, isA<Lost>());
    expect((invalid as Lost).reason, LocalizationLossReason.scaleInvalid);

    final after = fusion.addArSample(_ar(timestampUs: 1_100_000, x: 1));
    expect(after, isA<Initializing>());
  });

  test('stale model epoch cannot replace a newer anchor', () {
    final fusion = SpatialFusionEngine(config);
    fusion.addArSample(_ar(timestampUs: 1_000_000, x: 0));
    fusion.addGeometryObservation(
      _geometry(timestampUs: 1_000_000, modelX: 10),
    );
    fusion.addArSample(_ar(timestampUs: 1_100_000, x: 1));

    final newer = fusion.addGeometryObservation(
      _geometry(timestampUs: 1_100_000, modelX: 20, modelEpoch: 2),
    );
    expect(newer, isA<Tracking>());
    expect((newer as Tracking).pose.positionMeters.x, closeTo(20, 1e-9));

    final stale = fusion.addGeometryObservation(
      _geometry(timestampUs: 1_100_000, modelX: 100, modelEpoch: 1),
    );
    expect(stale, isA<Tracking>());
    expect((stale as Tracking).pose.positionMeters.x, closeTo(20, 1e-9));
  });

  test('out-of-order AR samples are ignored', () {
    final fusion = SpatialFusionEngine(config);
    fusion.addArSample(_ar(timestampUs: 1_000_000, x: 0));
    fusion.addGeometryObservation(
      _geometry(timestampUs: 1_000_000, modelX: 10),
    );
    final current = fusion.addArSample(_ar(timestampUs: 1_100_000, x: 1));
    expect(current, isA<Tracking>());

    final stale = fusion.addArSample(_ar(timestampUs: 1_050_000, x: 99));
    expect(stale, isA<Tracking>());
    expect((stale as Tracking).pose.positionMeters.x, closeTo(11, 1e-9));
    expect(stale.pose.timestampUs, 1_100_000);
  });

  test('non-tracking AR poses never anchor geometry', () {
    final fusion = SpatialFusionEngine(config);
    fusion.addArSample(
      _ar(timestampUs: 1_000_000, x: 0, trackingState: ArTrackingState.limited),
    );

    final state = fusion.addGeometryObservation(
      _geometry(timestampUs: 1_000_000, modelX: 10),
    );
    expect(state, isA<Lost>());
    expect((state as Lost).reason, LocalizationLossReason.observationsStale);

    final next = fusion.addArSample(_ar(timestampUs: 1_010_000, x: 0));
    expect(next, isA<Initializing>());
  });

  test('invalid scale never anchors', () {
    final fusion = SpatialFusionEngine(config);
    fusion.addArSample(_ar(timestampUs: 1_000_000, x: 0));

    final state = fusion.addGeometryObservation(
      _geometry(timestampUs: 1_000_000, modelX: 10, scaleValid: false),
    );

    expect(state, isA<Lost>());
    expect((state as Lost).reason, LocalizationLossReason.scaleInvalid);
  });
}

ArSample _ar({
  required int timestampUs,
  required double x,
  int arEpoch = 1,
  ArTrackingState trackingState = ArTrackingState.tracking,
}) => ArSample(
  pose: SpatialPose(
    positionMeters: Vector3(x, 0, 0),
    orientation: Quaternion.identity,
    timestampUs: timestampUs,
    sessionEpoch: arEpoch,
    frameId: CoordinateFrameId('ar:$arEpoch'),
  ),
  trackingState: trackingState,
);

GeometryObservation _geometry({
  required int timestampUs,
  required double modelX,
  int arEpoch = 1,
  int modelEpoch = 1,
  bool geometryConsistent = true,
  bool scaleValid = true,
}) => GeometryObservation(
  devicePoseInModelFrame: SpatialPose(
    positionMeters: Vector3(modelX, 0, 0),
    orientation: Quaternion.identity,
    timestampUs: timestampUs,
    sessionEpoch: arEpoch,
    frameId: const CoordinateFrameId('model:fixture'),
  ),
  sourceTimestampUs: timestampUs,
  arSessionEpoch: arEpoch,
  modelEpoch: modelEpoch,
  geometryConsistent: geometryConsistent,
  scaleValid: scaleValid,
);
