import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/audio/adaptive_fire_lead.dart';

void main() {
  group('AdaptiveFireLead', () {
    test('returns base lead until minSamples goff samples arrive', () {
      final lead = AdaptiveFireLead();
      expect(lead.effectiveLead(40), 40);
      for (var i = 0; i < 7; i++) {
        lead.addSample(-44);
        expect(lead.effectiveLead(40), 40,
            reason: 'sample ${i + 1} of 7 — still warming up');
      }
      lead.addSample(-44);
      expect(lead.effectiveLead(40), isNot(40));
    });

    test('converges to target + emaGoff (validated anchor goff -44 -> ~41)',
        () {
      final lead = AdaptiveFireLead();
      for (var i = 0; i < 20; i++) {
        lead.addSample(-44);
      }
      // EMA seeded from the first sample, constant input -> ema == -44.
      expect(lead.emaGoff, closeTo(-44, 0.001));
      // 85 + (-44) = 41 ms — matches the on-device validated total ~85 ms
      // early with the fixed lead 40.
      expect(lead.effectiveLead(40), closeTo(41, 0.001));
    });

    test('clamps to [minLeadMs, maxLeadMs]', () {
      final high = AdaptiveFireLead();
      for (var i = 0; i < 10; i++) {
        high.addSample(100); // 85 + 100 = 185 -> clamp 120
      }
      expect(high.effectiveLead(40), 120);

      final low = AdaptiveFireLead();
      for (var i = 0; i < 10; i++) {
        low.addSample(-200); // 85 - 200 = -115 -> clamp -80
      }
      expect(low.effectiveLead(40), -80);
    });

    test('negative lead passes through un-clamped (ce25d0f3 early-grid case)',
        () {
      final lead = AdaptiveFireLead();
      for (var i = 0; i < 10; i++) {
        lead.addSample(-160); // 85 - 160 = -75 -> inside [-80, 120]
      }
      // The old [0..] clamp saturated here and left every fire ~160 ms early;
      // a negative lead fires AFTER the grid beat instead.
      expect(lead.effectiveLead(40), closeTo(-75, 0.001));
    });

    test('deadband holds the emitted lead against micro-jitter', () {
      final lead = AdaptiveFireLead();
      for (var i = 0; i < 10; i++) {
        lead.addSample(-44);
      }
      final first = lead.effectiveLead(40);
      // Nudge the EMA by a few ms — well inside the 12 ms deadband.
      for (var i = 0; i < 10; i++) {
        lead.addSample(-38);
      }
      expect(lead.effectiveLead(40), first,
          reason: 'raw target moved < deadband -> held');
      // Push far enough that the raw target moves past the deadband.
      for (var i = 0; i < 400; i++) {
        lead.addSample(30);
      }
      expect(lead.effectiveLead(40), isNot(first));
    });

    test('discards outliers and non-finite samples', () {
      final lead = AdaptiveFireLead();
      lead.addSample(500);
      lead.addSample(-401);
      lead.addSample(double.nan);
      lead.addSample(double.infinity);
      expect(lead.sampleCount, 0);
      expect(lead.emaGoff, isNull);
      lead.addSample(-44);
      expect(lead.sampleCount, 1);
    });

    test('reset returns to warm-up state', () {
      final lead = AdaptiveFireLead();
      for (var i = 0; i < 10; i++) {
        lead.addSample(-44);
      }
      expect(lead.effectiveLead(40), isNot(40));
      lead.reset();
      expect(lead.sampleCount, 0);
      expect(lead.emaGoff, isNull);
      expect(lead.effectiveLead(40), 40);
    });

    test('remote-tunable target shifts the emitted lead', () {
      final lead = AdaptiveFireLead()..targetTotalEarlyMs = 100;
      for (var i = 0; i < 10; i++) {
        lead.addSample(-44);
      }
      expect(lead.effectiveLead(40), closeTo(56, 0.001));
    });
  });
}
