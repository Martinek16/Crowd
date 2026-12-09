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
}
