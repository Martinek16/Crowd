import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/core/consent_record.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('records state, policy version, UTC time and app version', () async {
    final p = await SharedPreferences.getInstance();
    await ConsentRecord.record(p,
        granted: true,
        appVersion: '1.0.0+168',
        nowUtc: DateTime.utc(2026, 12, 20, 10, 30));
    final r = ConsentRecord.read(p);
    expect(r['consent_state'], true);
    expect(r['policy_version'], ConsentRecord.policyVersion);
    expect(r['consent_timestamp_utc'], '2026-12-20T10:30:00.000Z');
    expect(r['app_version'], '1.0.0+168');
  });

  test('withdrawal is recorded as false and non-UTC input is normalised',
      () async {
    final p = await SharedPreferences.getInstance();
    await ConsentRecord.record(p,
        granted: false,
        appVersion: 'x',
        nowUtc: DateTime.parse('2026-12-20T12:00:00+02:00'));
    final r = ConsentRecord.read(p);
    expect(r['consent_state'], false);
    expect(r['consent_timestamp_utc'], '2026-12-20T10:00:00.000Z');
  });

  test('clear removes every key (Delete my data)', () async {
    final p = await SharedPreferences.getInstance();
    await ConsentRecord.record(p,
        granted: true, appVersion: 'x', nowUtc: DateTime.utc(2026));
    await ConsentRecord.clear(p);
    for (final k in ConsentRecord.keys) {
      expect(p.containsKey(k), isFalse);
    }
  });
}
