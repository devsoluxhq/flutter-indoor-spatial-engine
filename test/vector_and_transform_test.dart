import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:indoor_spatial_engine/indoor_spatial_engine.dart';

void main() {
  test('quaternion rotation and inverse are deterministic', () {
    final half = math.pi / 4;
    final rotation = Quaternion(0, 0, math.sin(half), math.cos(half));
    final rotated = rotation.rotate(const Vector3(1, 0, 0));

    expect(rotated.x, closeTo(0, 1e-9));
    expect(rotated.y, closeTo(1, 1e-9));
    expect(rotated.z, closeTo(0, 1e-9));

    final restored = rotation.inverse().rotate(rotated);
    expect(restored.x, closeTo(1, 1e-9));
    expect(restored.y, closeTo(0, 1e-9));
    expect(restored.z, closeTo(0, 1e-9));
  });

  test('rigid transform composition applies child then parent', () {
    final parent = RigidTransform(
      translation: const Vector3(10, 0, 0),
      rotation: Quaternion.identity,
    );
    final child = RigidTransform(
      translation: const Vector3(2, 3, 4),
      rotation: Quaternion.identity,
    );

    final composed = parent.compose(child);
    expect(composed.translation, const Vector3(12, 3, 4));

    final identity = composed.compose(composed.inverse());
    expect(identity.translation.x, closeTo(0, 1e-9));
    expect(identity.translation.y, closeTo(0, 1e-9));
    expect(identity.translation.z, closeTo(0, 1e-9));
    expect(identity.rotation.x, closeTo(0, 1e-9));
    expect(identity.rotation.y, closeTo(0, 1e-9));
    expect(identity.rotation.z, closeTo(0, 1e-9));
    expect(identity.rotation.w, closeTo(1, 1e-9));
  });
}
