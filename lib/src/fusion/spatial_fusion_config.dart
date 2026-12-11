final class SpatialFusionConfig {
  const SpatialFusionConfig({
    this.maxTimestampSkewUs = 80 * 1000,
    this.goodTimestampSkewUs = 30 * 1000,
    this.maxGeometryAgeUs = 750 * 1000,
    this.lostGeometryAgeUs = 2500 * 1000,
    this.maxPoseBufferSamples = 180,
  })  : assert(maxTimestampSkewUs > 0),
        assert(goodTimestampSkewUs >= 0),
        assert(goodTimestampSkewUs <= maxTimestampSkewUs),
        assert(maxGeometryAgeUs > 0),
        assert(lostGeometryAgeUs >= maxGeometryAgeUs),
        assert(maxPoseBufferSamples >= 2);

  final int maxTimestampSkewUs;
  final int goodTimestampSkewUs;
  final int maxGeometryAgeUs;
  final int lostGeometryAgeUs;
  final int maxPoseBufferSamples;
}
