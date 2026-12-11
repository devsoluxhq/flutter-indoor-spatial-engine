import '../ar/ar_sample.dart';
import '../ar/ar_tracking_state.dart';

final class TemporalPoseBuffer {
  TemporalPoseBuffer({required this.capacity});

  final int capacity;
  final List<ArSample> _samples = <ArSample>[];

  int? get currentEpoch =>
      _samples.isEmpty ? null : _samples.last.pose.sessionEpoch;
  ArSample? get latest => _samples.isEmpty ? null : _samples.last;

  void clear() => _samples.clear();

  bool add(ArSample sample) {
    final epoch = currentEpoch;
    if (epoch != null && epoch != sample.pose.sessionEpoch) {
      clear();
    }
    if (_samples.isNotEmpty &&
        sample.pose.timestampUs < _samples.last.pose.timestampUs) {
      return false;
    }
    _samples.add(sample);
    if (_samples.length > capacity) {
      _samples.removeRange(0, _samples.length - capacity);
    }
    return true;
  }

  /// The sample of [sessionEpoch] closest to [timestampUs] whose AR tracking
  /// was normal. Limited, relocalizing, and stopped poses are not trustworthy,
  /// so they never anchor geometry evidence.
  ArSample? nearestTracking({
    required int timestampUs,
    required int sessionEpoch,
  }) {
    ArSample? best;
    var bestDelta = 1 << 62;
    for (final sample in _samples) {
      if (sample.pose.sessionEpoch != sessionEpoch ||
          sample.trackingState != ArTrackingState.tracking) {
        continue;
      }
      final delta = (sample.pose.timestampUs - timestampUs).abs();
      if (delta < bestDelta) {
        best = sample;
        bestDelta = delta;
      }
    }
    return best;
  }
}
