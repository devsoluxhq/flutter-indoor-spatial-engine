/// Identifier of a coordinate frame, such as a localization map frame.
final class CoordinateFrameId {
  /// Creates a frame identifier; [value] must not be empty.
  const CoordinateFrameId(this.value) : assert(value.length > 0);

  /// The identifier string.
  final String value;

  @override
  bool operator ==(Object other) =>
      other is CoordinateFrameId && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}
