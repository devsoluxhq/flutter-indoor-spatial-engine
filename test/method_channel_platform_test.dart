import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:indoor_spatial_engine/indoor_spatial_engine.dart';
import 'package:indoor_spatial_engine/src/platform/indoor_spatial_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannel = MethodChannel(
    'com.devsolux.isengine/indoor_spatial_engine',
  );
  const eventChannel = EventChannel(
    'com.devsolux.isengine/indoor_spatial_engine/events',
  );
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
  final calls = <String>[];

  setUp(() {
    calls.clear();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger
      ..setMockMethodCallHandler(methodChannel, (call) async {
        calls.add(call.method);
        return null;
      })
      ..setMockStreamHandler(
        eventChannel,
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(methodChannel, null)
      ..setMockStreamHandler(eventChannel, null);
  });

  test('only one platform instance owns the native runtime', () async {
    final first = MethodChannelIndoorSpatialPlatform();
    final second = MethodChannelIndoorSpatialPlatform();

    await first.initialize(config);
    await expectLater(second.initialize(config), throwsStateError);
    await expectLater(second.start(), throwsStateError);
    await second.dispose();
    expect(calls, ['initialize']);

    await first.dispose();
    await second.initialize(config);
    await second.dispose();
    expect(calls, ['initialize', 'dispose', 'initialize', 'dispose']);
  });

  test('a rejected engine leaves the owning engine running', () async {
    final owner = IndoorSpatialEngine(config: config);
    final intruder = IndoorSpatialEngine(config: config);

    await owner.start();
    await expectLater(intruder.initialize(), throwsStateError);
    expect(intruder.currentState, isA<Unavailable>());
    await intruder.dispose();
    expect(calls, ['initialize', 'start']);
    expect(owner.lifecycle, EngineLifecycle.running);

    await owner.dispose();
    expect(calls, ['initialize', 'start', 'dispose']);
  });
}
