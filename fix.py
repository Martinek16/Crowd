import os

with open('lib/audio/beat_clock.dart', 'r', encoding='utf-8') as f:
    text = f.read()

target = """        if (_confidence == BeatConfidence.locked) {
          var pllAgrees = nativeIsBeat;
          // Transient guard: if the native PLL fired but the flywheel is far
          // from a beat boundary, this is likely a sudden loud transient (clap,
          // applause) rather than a real beat.  Require the same transient to
          // recur at a similar phase at least [_transientGuard._required] prior
          // times before letting it apply full phase correction.
          // This implements the "2 before, switch on 3rd" user requirement.
          var suspicious = false;
          if (pllAgrees) {
            final onExpectedBeat = _phase < 0.15 || _phase > 0.85;
            if (!onExpectedBeat) {
              suspicious = true;
              pllAgrees = _transientGuard.confirmAndRecord(nowMs, _phase);
              if (!pllAgrees) onTransientGuardReject?.call();
            }
          }
          // Original promotion path (skip when we already flagged as suspicious
          // to prevent the phase-hint from re-enabling a demoted transient).
          if (!pllAgrees && !suspicious && nativePhaseHint != null) {
            var hintErr = nativePhaseHint - _phase;
            if (hintErr > 0.5) hintErr -= 1.0;
            if (hintErr < -0.5) hintErr += 1.0;
            pllAgrees = hintErr.abs() < 0.14;
          }
          if (!pllAgrees) {
            corrStrength *= _lockedCorrDisagreeScale;
          }
        }"""

replacement = """        if (_confidence == BeatConfidence.locked) {
          var pllAgrees = nativeIsBeat;
          var suspicious = false;
          final onExpectedBeat = _phase < 0.15 || _phase > 0.85;

          if (_phaseAnchor >= 0.5) {
            if (!onExpectedBeat) {
              suspicious = true;
              pllAgrees = _transientGuard.confirmAndRecord(nowMs, _phase);
              if (!pllAgrees) {
                onTransientGuardReject?.call();
                corrStrength = 0.0;
              }
            }
          } else {
            // Transient guard: if the native PLL fired but the flywheel is far
            // from a beat boundary, this is likely a sudden loud transient (clap,
            // applause) rather than a real beat.  Require the same transient to
            // recur at a similar phase at least [_transientGuard._required] prior
            // times before letting it apply full phase correction.
            // This implements the "2 before, switch on 3rd" user requirement.
            if (pllAgrees) {
              if (!onExpectedBeat) {
                suspicious = true;
                pllAgrees = _transientGuard.confirmAndRecord(nowMs, _phase);
                if (!pllAgrees) onTransientGuardReject?.call();
              }
            }
          }

          // Original promotion path (skip when we already flagged as suspicious
          // to prevent the phase-hint from re-enabling a demoted transient).
          if (!pllAgrees && !suspicious && nativePhaseHint != null) {
            var hintErr = nativePhaseHint - _phase;
            if (hintErr > 0.5) hintErr -= 1.0;
            if (hintErr < -0.5) hintErr += 1.0;
            pllAgrees = hintErr.abs() < 0.14;
          }
          if (!pllAgrees && corrStrength > 0.0) {
            corrStrength *= _lockedCorrDisagreeScale;
          }
        }"""

text = text.replace(target, replacement)
# Handle potential \r\n vs \n issues
text = text.replace(target.replace('\n', '\r\n'), replacement.replace('\n', '\r\n'))

with open('lib/audio/beat_clock.dart', 'w', encoding='utf-8') as f:
    f.write(text)
print("Done!")
