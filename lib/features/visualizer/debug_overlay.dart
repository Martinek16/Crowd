import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import '../../audio/audio_analyzer.dart';

/// Whether a long press during a show may open [DebugOverlay].
///
/// A store user holds the phone up for minutes; a long press there is an
/// accident, and a black monospace panel over the light show is the result.
/// Defaults to [kDebugMode] so the panel never ships in a store build, and is
/// forced on for a field-test APK with
/// `bash scripts/build_apk.sh --dart-define=crowd_debug_overlay=true` — the
/// A/B block label the owner reads before each block lives in this panel.
/// The long-press `mark` telemetry event is logged either way.
const bool kDebugOverlayAllowed = bool.fromEnvironment(
  'crowd_debug_overlay',
  defaultValue: kDebugMode,
);

/// Debug overlay widget for the visualizer screen.
/// Shows live audio analysis values in a compact, semi-transparent panel.
/// Zero cost when not visible (returns SizedBox.shrink).
class DebugOverlay extends StatelessWidget {
  final AnalyzedAudio? analyzed;
  final double frameTimeMs;
  final bool isSimulated;
  final String groupMode;

  /// Optional beat phase override for client-side interpolation.
  /// When non-null, this value is displayed instead of [analyzed.beatPhase].
  final double? beatPhaseOverride;

  /// Cumulative packet loss count (gaps in sync sequence numbers, client mode).
  final int packetLoss;

  /// A/B block index (and, once an arm is selected locally, its letter).
  ///
  /// Rendered FIRST and rendered even before the first analyzed frame, because
  /// the moment it has to be readable is before the block starts, not during
  /// it. The index advances on every visualizer entry, so an accidental exit
  /// and re-entry silently moves the pattern: the owner would then play what he
  /// believes is block 4 while the app is on index 5, and A,B,B,A would become
  /// A,B,B,A,A. The data stays attributable, but the evening's BALANCE breaks
  /// and nothing would say so until the analysis.
  ///
  /// That is the same class of failure that cost the 2026-09-18 evening: a
  /// protocol step nobody could verify while it was happening. The owner reads
  /// this before each block; if it says 5, he plays one more.
  final String? blockLabel;

  const DebugOverlay({
    super.key,
    required this.analyzed,
    required this.frameTimeMs,
    required this.isSimulated,
    required this.groupMode,
    this.beatPhaseOverride,
    this.packetLoss = 0,
    this.blockLabel,
  });

  @override
  Widget build(BuildContext context) {
    final a = analyzed;
    if (a == null && blockLabel == null) {
      return const SizedBox.shrink();
    }

    final topPadding = MediaQuery.of(context).padding.top;

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Container(
          padding: EdgeInsets.fromLTRB(10, topPadding + 6, 10, 8),
          color: const Color(0xB3000000), // black 70% opacity
          child: DefaultTextStyle(
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 10,
              color: Colors.white70,
              height: 1.35,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (blockLabel != null)
                  Text(
                    blockLabel!,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                      height: 1.35,
                    ),
                  ),
                if (a != null) ...[
                  if (blockLabel != null) const SizedBox(height: 3),
                  _buildAudioSection(a),
                  const SizedBox(height: 3),
                  _buildBandsSection(a),
                  const SizedBox(height: 3),
                  _buildBeatSection(a),
                  const SizedBox(height: 3),
                  _buildAnalysisSection(a),
                  const SizedBox(height: 3),
                  _buildPerformanceSection(a),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAudioSection(AnalyzedAudio a) {
    final gainColor = a.gainFactor < 2.0
        ? const Color(0xFF4CAF50)
        : a.gainFactor < 5.0
            ? const Color(0xFFFFEB3B)
            : const Color(0xFFF44336);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('AUDIO', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w700)),
        Row(
          children: [
            Text('RMS:${_f3(a.normalizedRms)} PEAK:${_f3(a.raw.peak)} ENV:${_f3(a.normalizedEnv)}'),
          ],
        ),
        Row(
          children: [
            const Text('GAIN:'),
            Text(
              '${a.gainFactor.toStringAsFixed(2)}x',
              style: TextStyle(color: gainColor),
            ),
            Text('  ONSET:${_f3(a.normalizedOnset)} FLUX:${a.raw.spectralFlux != null ? _f3(a.raw.spectralFlux!) : "---"}'),
          ],
        ),
      ],
    );
  }

  Widget _buildBandsSection(AnalyzedAudio a) {
    final bands = a.raw.bands;
    final labels = bands.length >= 6
        ? ['SUB', 'BAS', 'LMD', 'MID', 'HMD', 'TRB']
        : ['LOW', 'MID', 'HIG'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('BANDS', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w700)),
        for (int i = 0; i < bands.length && i < labels.length; i++)
          _bandRow(labels[i], bands[i]),
      ],
    );
  }

  Widget _bandRow(String label, double value) {
    final clamped = value.clamp(0.0, 1.0);
    const totalBlocks = 8;
    final filled = (clamped * totalBlocks).round();
    final bar = '\u2588' * filled + '\u2591' * (totalBlocks - filled);
    return Text('$label:${_f3(value)} $bar');
  }

  Widget _buildBeatSection(AnalyzedAudio a) {
    final confColor = a.bpmConfidence < 0.3
        ? const Color(0xFFF44336)
        : a.bpmConfidence < 0.6
            ? const Color(0xFFFFEB3B)
            : const Color(0xFF4CAF50);

    final displayPhase = beatPhaseOverride ?? a.beatPhase;

    // Phase bar: 20 chars wide
    const phaseWidth = 20;
    final phasePos = (displayPhase.clamp(0.0, 1.0) * phaseWidth).round().clamp(0, phaseWidth - 1);
    final phaseBar = '${'\u2591' * phasePos}\u2588${'\u2591' * (phaseWidth - 1 - phasePos)}';

    final beatDot = a.isBeat ? '\u25CF' : '\u25CB';
    final beatColor = a.isBeat ? Colors.white : Colors.white24;

    final ioiLabel = '${a.onsetBufferCount}/${BeatDetectorConstants.maxOnsets}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('BEAT', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w700)),
        Row(
          children: [
            Text('BPM:${a.bpm > 0 ? a.bpm.toStringAsFixed(1).padLeft(5) : "  ---"} CONF:'),
            Text(a.bpmConfidence.toStringAsFixed(2), style: TextStyle(color: confColor)),
          ],
        ),
        Row(
          children: [
            Text('PHASE:${displayPhase.toStringAsFixed(3)} '),
            Text(phaseBar, style: const TextStyle(fontSize: 8, letterSpacing: -1)),
          ],
        ),
        Row(
          children: [
            const Text('BEAT: '),
            Text(beatDot, style: TextStyle(color: beatColor, fontSize: 12)),
            Text('  IOI: $ioiLabel'),
          ],
        ),
      ],
    );
  }

  Widget _buildAnalysisSection(AnalyzedAudio a) {
    final profileName = switch (a.energyProfile) {
      EnergyProfile.calm => 'calm',
      EnergyProfile.moderate => 'moderate',
      EnergyProfile.intense => 'intense',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('ANALYSIS', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w700)),
        Text('CENTROID:${_f3(a.spectralCentroid)}  ENERGY:$profileName'),
      ],
    );
  }

  Widget _buildPerformanceSection(AnalyzedAudio a) {
    final frameColor = frameTimeMs < 12
        ? const Color(0xFF4CAF50)
        : frameTimeMs < 16
            ? const Color(0xFFFFEB3B)
            : const Color(0xFFF44336);

    final modeColor = isSimulated ? const Color(0xFFF44336) : Colors.white70;
    final modeLabel = isSimulated ? 'simulated' : 'live';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('PERF', style: TextStyle(color: Colors.white70, fontSize: 9, fontWeight: FontWeight.w700)),
        Row(
          children: [
            const Text('FRAME:'),
            Text('${frameTimeMs.toStringAsFixed(1)}ms', style: TextStyle(color: frameColor)),
            const Text('  MODE:'),
            Text(modeLabel, style: TextStyle(color: modeColor)),
            Text('  GROUP:$groupMode'),
            if (packetLoss > 0)
              Text('  LOSS:$packetLoss', style: const TextStyle(color: Color(0xFFF44336))),
          ],
        ),
      ],
    );
  }

  static String _f3(double v) => v.toStringAsFixed(3);
}

/// Constants mirrored from BeatDetector for use in the debug overlay.
class BeatDetectorConstants {
  static const int maxOnsets = 24;
}
