import '../ar/ar_tracking_state.dart';

final class LocalizationEvidence {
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

  final int arTimestampUs;
  final int geometryTimestampUs;
  final int timestampSkewUs;
  final int arSessionEpoch;
  final int modelEpoch;
  final ArTrackingState arTrackingState;
  final bool geometryConsistent;
  final bool scaleValid;
  final bool anchorValid;
}
