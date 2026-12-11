import 'dart:math' as math;

final class Vector3 {
  const Vector3(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  static const zero = Vector3(0, 0, 0);

  bool get isFinite => x.isFinite && y.isFinite && z.isFinite;

  double get length => math.sqrt((x * x) + (y * y) + (z * z));

  Vector3 operator +(Vector3 other) =>
      Vector3(x + other.x, y + other.y, z + other.z);

  Vector3 operator -(Vector3 other) =>
      Vector3(x - other.x, y - other.y, z - other.z);

  Vector3 operator -() => Vector3(-x, -y, -z);

  Vector3 operator *(double scalar) =>
      Vector3(x * scalar, y * scalar, z * scalar);

  List<double> toList() => <double>[x, y, z];

  factory Vector3.fromList(List<Object?> values) {
    if (values.length != 3) {
      throw const FormatException('Vector3 requires exactly 3 values.');
    }
    return Vector3(
      (values[0] as num).toDouble(),
      (values[1] as num).toDouble(),
      (values[2] as num).toDouble(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Vector3 && x == other.x && y == other.y && z == other.z;

  @override
  int get hashCode => Object.hash(x, y, z);

  @override
  String toString() => 'Vector3($x, $y, $z)';
}

final class Quaternion {
  const Quaternion(this.x, this.y, this.z, this.w);

  final double x;
  final double y;
  final double z;
  final double w;

  static const identity = Quaternion(0, 0, 0, 1);

  bool get isFinite => x.isFinite && y.isFinite && z.isFinite && w.isFinite;

  double get norm => math.sqrt((x * x) + (y * y) + (z * z) + (w * w));

  Quaternion normalized() {
    final value = norm;
    if (!value.isFinite || value <= 1e-12) {
      throw StateError('Cannot normalize a zero or non-finite quaternion.');
    }
    return Quaternion(x / value, y / value, z / value, w / value);
  }

  Quaternion inverse() {
    final n2 = (x * x) + (y * y) + (z * z) + (w * w);
    if (!n2.isFinite || n2 <= 1e-24) {
      throw StateError('Cannot invert a zero or non-finite quaternion.');
    }
    return Quaternion(-x / n2, -y / n2, -z / n2, w / n2);
  }

  Quaternion operator *(Quaternion other) => Quaternion(
        (w * other.x) + (x * other.w) + (y * other.z) - (z * other.y),
        (w * other.y) - (x * other.z) + (y * other.w) + (z * other.x),
        (w * other.z) + (x * other.y) - (y * other.x) + (z * other.w),
        (w * other.w) - (x * other.x) - (y * other.y) - (z * other.z),
      );

  Vector3 rotate(Vector3 vector) {
    final q = normalized();
    final qv = Quaternion(vector.x, vector.y, vector.z, 0);
    final rotated = q * qv * q.inverse();
    return Vector3(rotated.x, rotated.y, rotated.z);
  }

  List<double> toList() => <double>[x, y, z, w];

  factory Quaternion.fromList(List<Object?> values) {
    if (values.length != 4) {
      throw const FormatException('Quaternion requires exactly 4 values.');
    }
    return Quaternion(
      (values[0] as num).toDouble(),
      (values[1] as num).toDouble(),
      (values[2] as num).toDouble(),
      (values[3] as num).toDouble(),
    ).normalized();
  }

  @override
  bool operator ==(Object other) =>
      other is Quaternion &&
      x == other.x &&
      y == other.y &&
      z == other.z &&
      w == other.w;

  @override
  int get hashCode => Object.hash(x, y, z, w);

  @override
  String toString() => 'Quaternion($x, $y, $z, $w)';
}
