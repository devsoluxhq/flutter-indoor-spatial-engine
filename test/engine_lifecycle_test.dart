import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:indoor_spatial_engine/indoor_spatial_engine.dart';
import 'package:indoor_spatial_engine/src/engine/engine_lifecycle.dart';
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

  test('typed native initialization failure becomes Unavailable', () async {
    final platform = _FakePlatform(
      initializeError: PlatformException(
        code: 'modelMissing',
        message: 'fixture missing',
      ),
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
    final platform = _FakePlatform();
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
}

final class _FakePlatform implements IndoorSpatialPlatform {
  _FakePlatform({this.initializeError});

  final PlatformException? initializeError;
  final StreamController<NativeEvent> _events =
      StreamController<NativeEvent>.broadcast();

  int initializeCalls = 0;
  int startCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;

  @override
  Stream<NativeEvent> get events => _events.stream;

  @override
  Future<void> initialize(IndoorSpatialEngineConfig config) async {
    initializeCalls += 1;
    final error = initializeError;
    if (error != null) throw error;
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
    if (!_events.isClosed) {
      await _events.close();
    }
  }
}
