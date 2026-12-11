import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:indoor_spatial_engine/indoor_spatial_engine.dart';
import 'package:indoor_spatial_engine/src/ar/ar_sample.dart';
import 'package:indoor_spatial_engine/src/geometry/geometry_observation.dart';
import 'package:indoor_spatial_engine/src/platform/indoor_spatial_platform.dart';
import 'package:indoor_spatial_engine/src/platform/native_event.dart';

void main() {
  const config = IndoorSpatialEngineConfig(
    model: ModelArtifactSpec(
      modelAssetPath: 'model.ort',
      converterMetadataAssetPath: 'model.ort.metadata.json',
      contractAssetPath: 'model.contract.json',
      expectedModelId: 'fixture',
      expectedModelVersion: '1',
      expectedSha256:
          '0000000000000000000000000000000000000000000000000000000000000000',
    ),
  );

  _FakePlatform fakePlatform({
    List<Object>? initializeErrors,
    Completer<void>? initializeGate,
  }) {
    final platform = _FakePlatform(
      initializeErrors: initializeErrors,
      initializeGate: initializeGate,
    );
    addTearDown(platform.close);
    return platform;
  }

  test('typed native initialization failure becomes Unavailable', () async {
    final platform = fakePlatform(
      initializeErrors: [
        PlatformException(code: 'modelMissing', message: 'fixture missing'),
      ],
    );
    final engine = IndoorSpatialEngine(config: config, platform: platform);

    await expectLater(engine.initialize(), throwsA(isA<PlatformException>()));
    expect(engine.currentState, isA<Unavailable>());
    expect(
      (engine.currentState as Unavailable).reason,
      LocalizationUnavailableReason.modelMissing,
    );
    expect(platform.disposeCalls, 1);
    expect(engine.lifecycle, EngineLifecycle.created);
    await engine.dispose();
  });

  test('start is idempotent and dispose is terminal', () async {
    final platform = fakePlatform();
    final engine = IndoorSpatialEngine(config: config, platform: platform);

    await engine.initialize();
    await engine.start();
    await engine.start();
    expect(platform.initializeCalls, 1);
    expect(platform.startCalls, 1);
    expect(engine.lifecycle, EngineLifecycle.running);

    await engine.stop();
    await engine.stop();
    expect(platform.stopCalls, 1);
    expect(engine.lifecycle, EngineLifecycle.stopped);

    await engine.dispose();
    await engine.dispose();
    expect(platform.disposeCalls, 1);
    expect(engine.lifecycle, EngineLifecycle.disposed);
    await expectLater(engine.start(), throwsA(isA<StateError>()));
  });

  test('overlapping initialize and start reach native once', () async {
    final gate = Completer<void>();
    final platform = fakePlatform(initializeGate: gate);
    final engine = IndoorSpatialEngine(config: config, platform: platform);

    final initializing = engine.initialize();
    final starting = engine.start();
    gate.complete();
    await Future.wait([initializing, starting]);

    expect(platform.initializeCalls, 1);
    expect(platform.startCalls, 1);
    expect(engine.lifecycle, EngineLifecycle.running);
    await engine.dispose();
  });

  test('dispose during initialize stays terminal', () async {
    final gate = Completer<void>();
    final platform = fakePlatform(initializeGate: gate);
    final engine = IndoorSpatialEngine(config: config, platform: platform);

    final initializing = engine.initialize();
    final disposing = engine.dispose();
    final starting = engine.start();
    gate.complete();
    await initializing;
    await disposing;

    await expectLater(starting, throwsA(isA<StateError>()));
    expect(engine.lifecycle, EngineLifecycle.disposed);
    expect(platform.startCalls, 0);
    expect(platform.disposeCalls, 1);
  });

  test('listeners can call back into the engine', () async {
    final platform = fakePlatform(
      initializeErrors: [PlatformException(code: 'arUnavailable')],
    );
    final engine = IndoorSpatialEngine(config: config, platform: platform);
    final retried = Completer<void>();
    final subscription = engine.localization.listen((state) {
      if (state is Unavailable && !retried.isCompleted) {
        retried.complete(engine.initialize());
      }
    });

    await expectLater(engine.initialize(), throwsA(isA<PlatformException>()));
    await retried.future;

    expect(platform.initializeCalls, 2);
    expect(engine.lifecycle, EngineLifecycle.initialized);
    await subscription.cancel();
    await engine.dispose();
  });

  test('stop reports Lost and ignores late evidence', () async {
    final platform = fakePlatform();
    final engine = IndoorSpatialEngine(config: config, platform: platform);
    await engine.start();
    platform
      ..emit(_arEvent(1_000_000, x: 0))
      ..emit(_geometryEvent(1_000_000, modelX: 10));
    expect(engine.currentState, isA<Tracking>());

    await engine.stop();
    final stopped = engine.currentState;
    expect(stopped, isA<Lost>());
    expect((stopped as Lost).reason, LocalizationLossReason.stopped);
    expect(stopped.lastKnownPose?.positionMeters.x, closeTo(10, 1e-9));

    platform.emit(_arEvent(1_100_000, x: 1));
    expect(engine.currentState, same(stopped));
    await engine.dispose();
  });

  test('native loss drops the anchor until fresh geometry', () async {
    final platform = fakePlatform();
    final engine = IndoorSpatialEngine(config: config, platform: platform);
    await engine.start();
    platform
      ..emit(_arEvent(1_000_000, x: 0))
      ..emit(_geometryEvent(1_000_000, modelX: 10))
      ..emit(
        const NativeLossEvent(reason: LocalizationLossReason.arTrackingLost),
      );

    final lost = engine.currentState;
    expect(lost, isA<Lost>());
    expect((lost as Lost).reason, LocalizationLossReason.arTrackingLost);
    expect(lost.lastKnownPose?.positionMeters.x, closeTo(10, 1e-9));

    platform.emit(_arEvent(1_100_000, x: 1));
    expect(engine.currentState, isA<Initializing>());
    await engine.dispose();
  });

  test('native Unavailable discards all fusion state', () async {
    final platform = fakePlatform();
    final engine = IndoorSpatialEngine(config: config, platform: platform);
    await engine.start();
    platform
      ..emit(_arEvent(1_000_000, x: 0))
      ..emit(_geometryEvent(1_000_000, modelX: 10))
      ..emit(
        const NativeUnavailableEvent(
          reason: LocalizationUnavailableReason.arUnavailable,
        ),
      );
    expect(engine.currentState, isA<Unavailable>());

    platform.emit(_arEvent(1_100_000, x: 1));
    expect(engine.currentState, isA<Initializing>());
    await engine.dispose();
  });
}

NativeEvent _arEvent(int timestampUs, {required double x}) =>
    NativeArSampleEvent(
      ArSample(
        pose: SpatialPose(
          positionMeters: Vector3(x, 0, 0),
          orientation: Quaternion.identity,
          timestampUs: timestampUs,
          sessionEpoch: 1,
          frameId: const CoordinateFrameId('ar:1'),
        ),
        trackingState: ArTrackingState.tracking,
      ),
    );

NativeEvent _geometryEvent(int timestampUs, {required double modelX}) =>
    NativeGeometryObservationEvent(
      GeometryObservation(
        devicePoseInModelFrame: SpatialPose(
          positionMeters: Vector3(modelX, 0, 0),
          orientation: Quaternion.identity,
          timestampUs: timestampUs,
          sessionEpoch: 1,
          frameId: const CoordinateFrameId('model:fixture'),
        ),
        sourceTimestampUs: timestampUs,
        arSessionEpoch: 1,
        modelEpoch: 1,
        geometryConsistent: true,
        scaleValid: true,
      ),
    );

final class _FakePlatform implements IndoorSpatialPlatform {
  _FakePlatform({List<Object>? initializeErrors, this.initializeGate})
    : _initializeErrors = [...?initializeErrors];

  final List<Object> _initializeErrors;
  final Completer<void>? initializeGate;
  final StreamController<NativeEvent> _events =
      StreamController<NativeEvent>.broadcast(sync: true);

  int initializeCalls = 0;
  int startCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;

  void emit(NativeEvent event) => _events.add(event);

  Future<void> close() => _events.close();

  @override
  Stream<NativeEvent> get events => _events.stream;

  @override
  Future<void> initialize(IndoorSpatialEngineConfig config) async {
    initializeCalls += 1;
    await initializeGate?.future;
    if (_initializeErrors.isNotEmpty) {
      throw _initializeErrors.removeAt(0);
    }
  }

  @override
  Future<void> start() async {
    startCalls += 1;
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
  }

  @override
  Future<void> dispose() async {
    disposeCalls += 1;
  }
}
