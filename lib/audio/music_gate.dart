import 'dart:typed_data';

/// Classifies whether the current audio is music or speech/chatter.
///
/// Uses the observation that music (especially DJ sets, electronic, pop, rock)
/// has sustained energy in the sub-bass + bass bands (20–250 Hz), while speech
/// and crowd chatter are dominated by low-mid + mid bands (250–2000 Hz).
///
/// Output is a smoothed confidence 0–1:
///   1.0 = strong music — apply full onset sensitivity
///   0.0 = speech/chatter only — damp onset triggers to avoid false beats
///   0.5 = ambiguous (default when idle)
///
/// Uses an O(1) ring buffer over the bass-ratio history — no per-frame
/// allocations, no O(n) shifts. Runs in ~10 FLOPs per frame.
class MusicGate {
  // ~1.5 s window at 30 Hz feature rate.
  static const int _windowSize = 45;

  final Float64List _bassRatioRing = Float64List(_windowSize);
  int _ringHead = 0;
  int _ringCount = 0;
  double _ringSum = 0.0;

  // Smoothed output; start neutral so first decisions aren't extreme.
  double _confidence = 0.5;

  // Below this RMS the signal is treated as silence and confidence is held.
  static const double _silenceRms = 0.003;

  /// Current smoothed music confidence (0–1).
  double get confidence => _confidence;

  /// Process a new audio frame. Returns the updated confidence.
  double process(List<double> bands, double rms) {
    // During silence, hold last confidence — avoids oscillating toward 0.5
    // when the room briefly goes quiet between songs.
    if (rms < _silenceRms || bands.length < 4) {
      return _confidence;
    }

    double total = 0.0;
    for (int i = 0; i < bands.length; i++) {
      total += bands[i];
    }
    if (total < 0.001) return _confidence;

    // Low-band ratio: sub-bass + bass over total.
    // Music threshold: > 0.25 is clearly music; < 0.10 is clearly not.
    final bassRatio = (bands[0] + bands[1]) / total;

    // O(1) ring update with running sum.
    if (_ringCount < _windowSize) {
      _ringSum += bassRatio;
      _ringCount++;
    } else {
      _ringSum += bassRatio - _bassRatioRing[_ringHead];
    }
    _bassRatioRing[_ringHead] = bassRatio;
    _ringHead = (_ringHead + 1) % _windowSize;

    final avgBassRatio = _ringSum / _ringCount;

    // Map [0.08 … 0.30] → [0 … 1]. Below 0.08 = speech-like; above 0.30 = music.
    final target = ((avgBassRatio - 0.08) / 0.22).clamp(0.0, 1.0);

    // Smooth toward target (~6 s time constant at 30 Hz) so transient bass hits
    // during chatter don't immediately flip the gate open.
    _confidence = _confidence * 0.95 + target * 0.05;
    return _confidence;
  }

  void reset() {
    _bassRatioRing.fillRange(0, _windowSize, 0.0);
    _ringHead = 0;
    _ringCount = 0;
    _ringSum = 0.0;
    _confidence = 0.5;
  }
}
