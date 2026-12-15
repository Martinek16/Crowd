// test/core/alt_split_test.dart — in-session A/B (issue-92).
import 'package:crowd/core/alt_split.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row([Map<String, dynamic> extra = const {}]) => {
      'tjh_enabled': 0,
      'brt_max_step': 0,
      'alt_period_min': 5,
      'alt_b': {'tjh_enabled': 1, 'brt_max_step': 0.05},
      ...extra,
    };

void main() {
  test('off without a period or without alt_b', () {
    expect(AltSplit.apply({'alt_b': {'x': 1}, 'x': 0}, 0).$2, AltSplit.stateOff);
    expect(AltSplit.apply({'alt_period_min': 5, 'x': 0}, 0).$2, AltSplit.stateOff);
    expect(AltSplit.apply({'alt_period_min': 0.5, 'alt_b': {'x': 1}, 'x': 0}, 0).$2,
        AltSplit.stateOff);
  });

  test('first block is A and leaves the row untouched', () {
    final cfg = _row();
    final (arm, state, next) = AltSplit.apply(cfg, 60000);
    expect((arm, state), (0, AltSplit.stateActive));
    expect(cfg['tjh_enabled'], 0);
    expect(next, 240000);
  });

  test('second block is B: overlay applied; third is A again', () {
    final b = _row();
    expect(AltSplit.apply(b, 300000).$1, 1);
    expect(b['tjh_enabled'], 1);
    expect(b['brt_max_step'], 0.05);
    final a = _row();
    expect(AltSplit.apply(a, 600001).$1, 0);
    expect(a['tjh_enabled'], 0);
  });

  test('a B key the row does not carry refuses the whole split', () {
    final cfg = _row({'alt_b': {'tjh_enabled': 1, 'not_in_row': 1}});
    final (arm, state, next) = AltSplit.apply(cfg, 300000);
    expect((arm, state, next), (0, AltSplit.stateRefused, null));
    expect(cfg['tjh_enabled'], 0);
  });

  test('a non-numeric B value refuses', () {
    final cfg = _row({'alt_b': {'tjh_enabled': 'on'}});
    expect(AltSplit.apply(cfg, 300000).$2, AltSplit.stateRefused);
  });

  test('alt_ and cfg_ keys in alt_b are ignored, never applied', () {
    final cfg = _row({
      'cfg_refresh_min': 0,
      'alt_b': {'alt_period_min': 1, 'cfg_refresh_min': 1, 'tjh_enabled': 1},
    });
    AltSplit.apply(cfg, 300000);
    expect(cfg['alt_period_min'], 5);
    expect(cfg['cfg_refresh_min'], 0);
    expect(cfg['tjh_enabled'], 1);
  });

  test('period is clamped to 30 min; negative elapsed is block 0', () {
    final cfg = _row({'alt_period_min': 999});
    expect(AltSplit.apply(cfg, 29 * 60000).$1, 0);
    expect(AltSplit.apply(_row({'alt_period_min': 999}), 31 * 60000).$1, 1);
    expect(AltSplit.apply(_row(), -5).$1, 0);
  });

  test('alt_per_session: A,B,B,A across sessions with no mid-session switch', () {
    Map<String, dynamic> row() => {
      'alt_per_session': 1,
      'alt_period_min': 0,
      'alt_b': {'fe_kick_anchor': 1, 'pe_adapt': 1},
      'fe_kick_anchor': 0,
      'pe_adapt': 0,
    };
    // Session 1 -> A (arm 0), nextMs null even after 2 hours
    final c1 = row();
    final r1 = AltSplit.apply(c1, 7200000, sessionN: 1);
    expect(r1, (0, AltSplit.stateActive, null));
    expect(c1['fe_kick_anchor'], 0);

    // Session 2 -> B (arm 1), overlay applied, nextMs null
    final c2 = row();
    final r2 = AltSplit.apply(c2, 0, sessionN: 2);
    expect(r2, (1, AltSplit.stateActive, null));
    expect(c2['fe_kick_anchor'], 1);
    expect(c2['pe_adapt'], 1);

    // Session 3 -> B (arm 1), Session 4 -> A (arm 0), Session 5 -> A (arm 0)
    expect(AltSplit.apply(row(), 0, sessionN: 3).$1, 1);
    expect(AltSplit.apply(row(), 0, sessionN: 4).$1, 0);
    expect(AltSplit.apply(row(), 0, sessionN: 5).$1, 0);

    // sessionN <= 0 falls back safely to arm 0; NaN overlay refused; NaN flag stays OFF.
    expect(AltSplit.apply(row(), 0, sessionN: 0).$1, 0);
    final bad = row()..['alt_b'] = {'fe_kick_anchor': double.nan};
    expect(AltSplit.apply(bad, 0, sessionN: 2).$2, AltSplit.stateRefused);
    final nanFlag = row()..['alt_per_session'] = double.nan;
    expect(AltSplit.apply(nanFlag, 0, sessionN: 2).$2, AltSplit.stateOff);
  });
}
