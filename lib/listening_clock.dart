import 'dart:math' as math;

/// Counts wall time backed by continuous audio advancement. Repositioning
/// resets the sample, so scrubbing cannot turn into a recommendation signal.
class ListeningClock {
  static const threshold = Duration(seconds: 30);
  String? _episodeId;
  Duration? _wall;
  Duration? _position;
  int _elapsedMs = 0;
  bool _reported = false;

  void interrupt() {
    _wall = null;
    _position = null;
  }

  bool observe({
    required String episodeId,
    required Duration wall,
    required Duration position,
    required double speed,
  }) {
    if (_episodeId != episodeId) {
      _episodeId = episodeId;
      _elapsedMs = 0;
      _reported = false;
      interrupt();
    }
    if (_reported || speed <= 0 || !speed.isFinite) return false;

    final elapsed = _wall == null ? 0 : (wall - _wall!).inMilliseconds;
    final advanced = _position == null
        ? 0
        : (position - _position!).inMilliseconds;
    _wall = wall;
    _position = position;
    if (elapsed <= 0 ||
        elapsed > 5000 ||
        advanced <= 0 ||
        advanced > elapsed * speed + 250) {
      return false;
    }

    _elapsedMs += math.min(elapsed, (advanced / speed).round());
    _reported = _elapsedMs >= threshold.inMilliseconds;
    return _reported;
  }
}
