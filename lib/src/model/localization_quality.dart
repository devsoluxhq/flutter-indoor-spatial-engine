/// Quality grade of a usable `Tracking` pose.
enum LocalizationQuality {
  /// AR tracking is normal and the anchoring geometry was matched within
  /// `SpatialFusionConfig.goodTimestampSkewUs`.
  good,

  /// The pose is usable, but the anchoring timestamp skew exceeded the "good"
  /// threshold while staying within `SpatialFusionConfig.maxTimestampSkewUs`.
  limited,

  /// Not produced by the current fusion engine: evidence that is not usable is
  /// reported as `Degraded`, `Lost`, or `Unavailable` instead.
  unusable,
}
