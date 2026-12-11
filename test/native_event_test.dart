import 'package:flutter_test/flutter_test.dart';
import 'package:indoor_spatial_engine/src/platform/native_event.dart';

void main() {
  test('decodes AR event without leaking native platform types', () {
    final event = NativeEvent.fromMap(<Object?, Object?>{
      'type': 'arSample',
      'trackingState': 'tracking',
      'pose': <Object?, Object?>{
        'position': <Object?>[1.0, 2.0, 3.0],
        'orientation': <Object?>[0.0, 0.0, 0.0, 1.0],
        'timestampUs': 1234,
        'sessionEpoch': 7,
        'frameId': 'ar:7',
      },
    });

    expect(event, isA<NativeArSampleEvent>());
    final sample = (event as NativeArSampleEvent).sample;
    expect(sample.pose.timestampUs, 1234);
    expect(sample.pose.sessionEpoch, 7);
    expect(sample.pose.positionMeters.x, 1);
  });

  test('unknown unavailable reason maps to internalError', () {
    final event = NativeEvent.fromMap(<Object?, Object?>{
      'type': 'unavailable',
      'reason': 'futureUnknownReason',
      'message': 'future platform code',
    });

    expect(event, isA<NativeUnavailableEvent>());
    expect(
      (event as NativeUnavailableEvent).reason.name,
      'internalError',
    );
  });
}
