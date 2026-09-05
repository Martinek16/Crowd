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

  group('AdaptiveFireLead commit lag', () {
    AdaptiveFireLead warmed({bool lag = true, double maxLag = 60}) {
      final l = AdaptiveFireLead()
        ..lagEnabled = lag
        ..maxLagMs = maxLag;
      for (var i = 0; i < 200; i++) {
        l.addSample(-30);
      }
      return l;
    }

    test('disabled leg leaves the emitted lead unchanged', () {
      final off = warmed(lag: false);
      final on = warmed();
      for (var i = 0; i < 200; i++) {
        off.addLagSample(28);
        on.addLagSample(28);
      }
      expect(off.emaLagMs, isNull);
      expect(off.effectiveLead(40), closeTo(55, 0.5));
      expect(on.effectiveLead(40), greaterThan(off.effectiveLead(40)));
    });

    test('measured lag is added back to the lead', () {
      final lead = warmed();
      for (var i = 0; i < 300; i++) {
        lead.addLagSample(28);
      }
      // target 85 + goff -30 + lag ~28.
      expect(lead.effectiveLead(40), closeTo(83, 2));
    });

    test('lag below minSamples does not move the lead yet', () {
      final lead = warmed();
      lead.addLagSample(28);
      lead.addLagSample(28);
      expect(lead.effectiveLead(40), closeTo(55, 0.5));
    });

    test('negative lag can never shorten the lead', () {
      final lead = warmed();
      for (var i = 0; i < 300; i++) {
        lead.addLagSample(-40);
      }
      expect(lead.effectiveLead(40), closeTo(55, 0.5));
    });

    test('a runaway lag is capped by maxLagMs', () {
      final lead = warmed(maxLag: 20);
      for (var i = 0; i < 500; i++) {
        lead.addLagSample(140);
      }
      expect(lead.effectiveLead(40), closeTo(75, 0.5));
    });

    test('missed schedules beyond ±150 ms are discarded', () {
      final lead = warmed();
      lead.addLagSample(151);
      lead.addLagSample(-400);
      lead.addLagSample(double.nan);
      lead.addLagSample(double.infinity);
      expect(lead.emaLagMs, isNull);
    });

    test('closed loop converges: lag is invariant to the lead it corrects', () {
      // The commit always lands `pipelineLagMs` after its schedule, so raising
      // the lead moves the commit earlier by the same amount. Feeding the loop
      // its own output must therefore settle instead of running away.
      const pipelineLagMs = 30.0;
      final lead = warmed();
      var emitted = 0.0;
      for (var i = 0; i < 500; i++) {
        emitted = lead.effectiveLead(40);
        final swapOffsetMs = -emitted + pipelineLagMs; // where the swap landed
        lead.addLagSample(swapOffsetMs + emitted);
      }
      expect(lead.emaLagMs, closeTo(pipelineLagMs, 0.5));
      expect(emitted, closeTo(85, 2));
    });

    test('reset clears the lag leg too', () {
      final lead = warmed();
      for (var i = 0; i < 200; i++) {
        lead.addLagSample(28);
      }
      lead.reset();
      expect(lead.emaLagMs, isNull);
      expect(lead.effectiveLead(40), 40);
    });
  });

  group('AdaptiveFireLead beat-relative sample window', () {
    // Session 653d8e0c: 645 ms beat, onsets in two humps — the dominant one at
    // the grid beat, a second one roughly half a beat away. Both pass the fixed
    // ±400 ms filter, so the EMA settles in the valley between them.
    const beatMs = 645.0;
    const onBeat = -40.0;
    const offBeat = 280.0;

    void feedBimodal(AdaptiveFireLead lead, {int cycles = 500}) {
      for (var i = 0; i < cycles; i++) {
        // 3 of every 5 samples belong to the grid beat.
        lead.addSample(i % 5 < 3 ? onBeat : offBeat, beatMs: beatMs);
      }
    }

    test('legacy default lets the off-beat hump drag the EMA into the valley',
        () {
      final lead = AdaptiveFireLead();
      feedBimodal(lead);
      // Settles near the 3:2 weighted mean (~88 ms), i.e. more than 100 ms
      // away from BOTH humps — a lead that is wrong for every onset.
      expect(lead.emaGoff, greaterThan(onBeat + 100));
      expect(lead.emaGoff, lessThan(offBeat - 100));
    });

    test('quarter-beat window keeps the EMA on the dominant hump', () {
      final lead = AdaptiveFireLead()..sampleWindowFrac = 0.25;
      feedBimodal(lead);
      expect(lead.emaGoff, closeTo(onBeat, 1));
      expect(lead.effectiveLead(40), closeTo(45, 1));
    });

    test('the window rejects, it does not count', () {
      final lead = AdaptiveFireLead()..sampleWindowFrac = 0.25;
      for (var i = 0; i < 10; i++) {
        lead.addSample(offBeat, beatMs: beatMs);
      }
      expect(lead.sampleCount, 0);
      expect(lead.emaGoff, isNull);
      expect(lead.effectiveLead(40), 40, reason: 'still warming up');
    });

    test('unknown beat length falls back to the fixed ±400 ms filter', () {
      final lead = AdaptiveFireLead()..sampleWindowFrac = 0.25;
      lead.addSample(offBeat);
      expect(lead.sampleCount, 1);
    });

    test('the boundary is inclusive', () {
      final lead = AdaptiveFireLead()..sampleWindowFrac = 0.25;
      lead.addSample(beatMs * 0.25, beatMs: beatMs);
      expect(lead.sampleCount, 1);
      lead.addSample(beatMs * 0.25 + 0.1, beatMs: beatMs);
      expect(lead.sampleCount, 1);
    });

    test('the fixed ±400 ms filter still applies inside a long beat', () {
      // 40 BPM: a quarter beat is 375 ms, so the window alone would accept
      // ±375 — but 401 ms of offset is an octave glitch at any tempo.
      final lead = AdaptiveFireLead()..sampleWindowFrac = 0.5;
      lead.addSample(401, beatMs: 1500);
      expect(lead.sampleCount, 0);
    });
  });

  group('slowAlpha', () {
    // A converged loop fed a threshold artefact: goff alternates between two
    // levels 80 ms apart, the way avg_thresh drags it in the field.
    void feedArtefact(AdaptiveFireLead lead) {
      for (var i = 0; i < 400; i++) {
        lead.addSample(i % 100 < 50 ? -20.0 : -100.0);
      }
    }

    // Steady-state swing only — the initial convergence is not the defect.
    double swing(AdaptiveFireLead lead) {
      var lo = double.infinity;
      var hi = -double.infinity;
      for (var i = 0; i < 500; i++) {
        lead.addSample(i % 100 < 50 ? -20.0 : -100.0);
        if (i < 100) continue;
        final l = lead.effectiveLead(65);
        if (l < lo) lo = l;
        if (l > hi) hi = l;
      }
      return hi - lo;
    }

    test('the legacy loop passes the artefact through to the lead', () {
      expect(swing(AdaptiveFireLead()), greaterThan(40));
    });

    test('slow alpha collapses the swing', () {
      expect(swing(AdaptiveFireLead()..slowAlpha = 0.005), lessThan(20));
    });

    test('it still converges on the mean, it does not freeze at the first', () {
      final lead = AdaptiveFireLead()..slowAlpha = 0.005;
      feedArtefact(lead);
      expect(lead.emaGoff, closeTo(-60, 20));
    });

    test('the fast alpha still runs while warming up', () {
      final fast = AdaptiveFireLead();
      final slow = AdaptiveFireLead()..slowAlpha = 0.005;
      for (var i = 0; i < 32; i++) {
        fast.addSample(-60);
        slow.addSample(-60);
      }
      expect(slow.emaGoff, closeTo(fast.emaGoff!, 0.001));
    });

    test('reset returns to the fast alpha', () {
      final lead = AdaptiveFireLead()..slowAlpha = 0.005;
      feedArtefact(lead);
      lead.reset();
      lead.addSample(-10);
      lead.addSample(-90);
      expect(lead.emaGoff, closeTo(-10 + (-90 + 10) * 0.04, 0.001));
    });
  });
}
