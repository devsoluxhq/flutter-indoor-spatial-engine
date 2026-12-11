/// Thresholds for deterministic spatial fusion. All durations are in
/// microseconds.
final class SpatialFusionConfig {
  /// Creates a fusion configuration.
  const SpatialFusionConfig({
    this.maxTimestampSkewUs = 80 * 1000,
    this.goodTimestampSkewUs = 30 * 1000,
    this.maxGeometryAgeUs = 750 * 1000,
    this.lostGeometryAgeUs = 2500 * 1000,
    this.maxPoseBufferSamples = 180,
  }) : assert(maxTimestampSkewUs > 0),
       assert(goodTimestampSkewUs >= 0),
       assert(goodTimestampSkewUs <= maxTimestampSkewUs),
       assert(maxGeometryAgeUs > 0),
       assert(lostGeometryAgeUs >= maxGeometryAgeUs),
       assert(maxPoseBufferSamples >= 2);

  /// Largest accepted time between a geometry observation and the tracked
  /// AR pose it is anchored to. Defaults to 80 ms.
  final int maxTimestampSkewUs;

  /// Largest skew still graded `LocalizationQuality.good`. Defaults to 30 ms.
  final int goodTimestampSkewUs;

  /// Anchoring geometry older than this yields `Degraded`. Defaults to
  /// 750 ms.
  final int maxGeometryAgeUs;

  /// Anchoring geometry older than this yields `Lost` with
  /// `LocalizationLossReason.observationsStale`. Defaults to 2.5 s.
  final int lostGeometryAgeUs;

  /// Number of AR poses kept for temporal matching. Defaults to 180.
  final int maxPoseBufferSamples;
}
