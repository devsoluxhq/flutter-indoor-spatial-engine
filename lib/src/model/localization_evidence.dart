import '../ar/ar_tracking_state.dart';

/// Evidence behind a `Tracking` or `Degraded` state, for diagnostics.
///
/// Timestamps are native monotonic capture times in microseconds.
final class LocalizationEvidence {
  /// Creates localization evidence.
  const LocalizationEvidence({
    required this.arTimestampUs,
    required this.geometryTimestampUs,
    required this.timestampSkewUs,
    required this.arSessionEpoch,
    required this.modelEpoch,
    required this.arTrackingState,
    required this.geometryConsistent,
    required this.scaleValid,
    required this.anchorValid,
  });

  /// Capture timestamp of the latest AR pose.
  final int arTimestampUs;

  /// Source timestamp of the geometry observation that set the anchor.
  final int geometryTimestampUs;

  /// Absolute time between the geometry observation and the AR pose it was
  /// matched with.
  final int timestampSkewUs;

  /// AR session epoch; it increases when the AR session resets.
  final int arSessionEpoch;

  /// Model session epoch of the anchoring geometry.
  final int modelEpoch;

  /// Tracking state of the latest AR pose.
  final ArTrackingState arTrackingState;

  /// Whether the anchoring geometry was reported as consistent.
  final bool geometryConsistent;

  /// Whether the anchoring geometry had a valid metric scale.
  final bool scaleValid;

  /// Whether the anchor between the AR and model frames is valid.
  final bool anchorValid;
}
