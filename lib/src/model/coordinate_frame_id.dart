final class CoordinateFrameId {
  const CoordinateFrameId(this.value) : assert(value.length > 0);

  final String value;

  @override
  bool operator ==(Object other) =>
      other is CoordinateFrameId && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}
