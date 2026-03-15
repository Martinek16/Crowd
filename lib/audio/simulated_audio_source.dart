import 'dart:async';
import 'dart:math';
import 'audio_features.dart';

/// Simulated audio source for fallback mode (when native audio unavailable).
/// Generates fake AudioFeatures with a simple sine wave pattern at ~30fps.
/// Updated to generate 6-band data matching new native DSP output.
class SimulatedAudioFeaturesSource {
  Timer? _timer;
  final _controller = StreamController<AudioFeatures>.broadcast();

  final Random _random = Random();
  double _phase = 0.0;
  int _frameCount = 0;

  // Simulation parameters
  static const double _bpm = 120.0;
  static const double _fps = 30.0;
  static const double _beatsPerSecond = _bpm / 60.0;

  Stream<AudioFeatures> get stream => _controller.stream;
  bool get isRunning => _timer != null && _timer!.isActive;

  /// Start generating simulated audio features.
  void start() {
    if (isRunning) return;

    _frameCount = 0;
    _phase = 0.0;

    _timer = Timer.periodic(
      Duration(milliseconds: (1000 / _fps).round()),
      _generateFrame,
    );
  }

  /// Stop generating simulated audio features.
  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _generateFrame(Timer timer) {
    _frameCount++;

    final timeSeconds = _frameCount / _fps;
    _phase = (timeSeconds * _beatsPerSecond * 2 * pi) % (2 * pi);

    // Base amplitude from sine wave (0.0 to 1.0)
    final baseAmplitude = (sin(_phase) + 1.0) / 2.0;

    // Add some randomness for realism
    final noise = _random.nextDouble() * 0.15;
    final env = (baseAmplitude * 0.7 + noise).clamp(0.0, 1.0);

    // Onset trigger on beat peaks
    final onset = (baseAmplitude > 0.85) ? 1.0 : 0.0;

    // Simulate 6 frequency bands: [sub_bass, bass, low_mid, mid, high_mid, treble]
    final subBass = env * (0.9 + _random.nextDouble() * 0.1);   // kick drums
    final bass = env * (0.7 + _random.nextDouble() * 0.3);
    final lowMid = env * (0.5 + _random.nextDouble() * 0.4);
    final mid = env * (0.4 + _random.nextDouble() * 0.5);
    final highMid = env * (0.3 + _random.nextDouble() * 0.5);
    final treble = env * (0.2 + _random.nextDouble() * 0.4);

    // Simulated spectral centroid — oscillates based on which bands dominate
    final centroid = (0.3 + sin(timeSeconds * 0.5) * 0.2 + _random.nextDouble() * 0.1)
        .clamp(0.0, 1.0);

    final features = AudioFeatures(
      env: env,
      onset: onset,
      bands: [subBass, bass, lowMid, mid, highMid, treble],
      rms: env * 0.7,
      peak: env,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      spectralCentroid: centroid,
      spectralFlux: onset * 0.5, // rough simulation
    );

    if (!_controller.isClosed) {
      _controller.add(features);
    }
  }

  /// Dispose resources.
  void dispose() {
    stop();
    _controller.close();
  }
}
