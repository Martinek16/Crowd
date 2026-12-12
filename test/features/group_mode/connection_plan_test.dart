// issue-110: the connection plan must never promise a route the phone
// cannot use, and must give exactly one useful step when nothing works.

import 'package:crowd/features/group_mode/connection_plan.dart';
import 'package:flutter_test/flutter_test.dart';

ConnectionPlan plan({
  bool ios = false,
  bool lan = false,
  bool? radio,
  bool nan = false,
  bool dp = false,
  bool bcast = true,
  bool direct = false,
}) => planConnection(
  ConnectionProbe(
    isIos: ios,
    onLan: lan,
    wifiRadioOn: radio,
    nanAvailable: nan,
    nanDataPath: dp,
    canBroadcast: bcast,
    lanDirect: direct,
  ),
);

void main() {
  group('iPhone', () {
    test(
      'free account on a shared network, flag on: LAN direct, Excellent',
      () {
        final p = plan(ios: true, lan: true, bcast: false, direct: true);
        expect(p.routes, [ConnRoute.lanDirect]);
        expect(p.tier, LinkTier.excellent);
        expect(p.fix, ConnFix.none);
      },
    );

    test('free account, flag off: no route, and no false "Excellent"', () {
      final p = plan(ios: true, lan: true, bcast: false);
      expect(p.routes, isEmpty);
      expect(p.tier, LinkTier.offline);
      // On a network already: nothing the person can do.
      expect(p.fix, ConnFix.none);
    });

    test('paid build on a network: broadcast first, Bonjour as fallback', () {
      final p = plan(ios: true, lan: true, direct: true);
      expect(p.routes, [ConnRoute.lanBroadcast, ConnRoute.lanDirect]);
      expect(p.best, ConnRoute.lanBroadcast);
    });

    test('Wi-Fi on but no network (the owner report): one clear step', () {
      final p = plan(ios: true, lan: false, direct: true);
      expect(p.routes, isEmpty);
      expect(p.tier, LinkTier.offline);
      expect(p.fix, ConnFix.joinSameNetwork);
    });

    test('never offers Wi-Fi Aware or a hotspot route', () {
      final p = plan(ios: true, nan: true, dp: true, radio: true);
      expect(p.routes, isNot(contains(ConnRoute.nanData)));
      expect(p.routes, isNot(contains(ConnRoute.nanMessage)));
      expect(p.routes, isNot(contains(ConnRoute.hotspot)));
      expect(p.fix, isNot(ConnFix.turnOnWifi));
    });
  });

  group('Android', () {
    test('on a network: LAN first, hotspot always last', () {
      final p = plan(lan: true, nan: true, dp: true);
      expect(p.routes.first, ConnRoute.lanBroadcast);
      expect(p.routes.last, ConnRoute.hotspot);
      expect(p.tier, LinkTier.excellent);
      expect(p.fix, ConnFix.none);
    });

    test('no network, Wi-Fi Aware with data path: Good, nothing to do', () {
      final p = plan(nan: true, dp: true, radio: true);
      expect(p.best, ConnRoute.nanData);
      expect(p.tier, LinkTier.good);
      expect(p.fix, ConnFix.none);
    });

    test('no network, Wi-Fi Aware messages only: Poor, nothing forced', () {
      final p = plan(nan: true, radio: true);
      expect(p.best, ConnRoute.nanMessage);
      expect(p.tier, LinkTier.poor);
      expect(p.fix, ConnFix.none);
    });

    test('radio off: the step is the one-tap switch, not "join a network"', () {
      final p = plan(radio: false);
      expect(p.tier, LinkTier.offline);
      expect(p.fix, ConnFix.turnOnWifi);
    });

    test('radio on, no Wi-Fi Aware hardware, no network: join one', () {
      final p = plan(radio: true);
      expect(p.routes, [ConnRoute.hotspot]);
      expect(p.tier, LinkTier.offline);
      expect(p.fix, ConnFix.joinSameNetwork);
    });

    test('radio state unknown is not read as "off"', () {
      expect(plan(radio: null).fix, ConnFix.joinSameNetwork);
    });
  });

  test('the tier matches the old linkTier rules where nothing new applies', () {
    // onWifi -> excellent; nan+dp -> good; nan -> poor; none -> offline.
    expect(plan(lan: true).tier, LinkTier.excellent);
    expect(plan(nan: true, dp: true).tier, LinkTier.good);
    expect(plan(nan: true).tier, LinkTier.poor);
    expect(plan().tier, LinkTier.offline);
  });

  test('every probe combination yields a consistent plan', () {
    for (final ios in [false, true]) {
      for (final lan in [false, true]) {
        for (final radio in [null, false, true]) {
          for (final nan in [false, true]) {
            for (final dp in [false, true]) {
              for (final bcast in [false, true]) {
                for (final direct in [false, true]) {
                  final p = plan(
                    ios: ios,
                    lan: lan,
                    radio: radio,
                    nan: nan,
                    dp: dp,
                    bcast: bcast,
                    direct: direct,
                  );
                  final hasLan =
                      p.routes.contains(ConnRoute.lanBroadcast) ||
                      p.routes.contains(ConnRoute.lanDirect);
                  // Excellent exactly when a LAN route exists.
                  expect(p.tier == LinkTier.excellent, hasLan);
                  // A LAN route only on a LAN.
                  if (!lan) expect(hasLan, isFalse);
                  // Never a step when the room is already good.
                  if (p.tier == LinkTier.excellent || p.tier == LinkTier.good) {
                    expect(p.fix, ConnFix.none);
                  }
                  // The radio switch is Android-only and only when off.
                  if (p.fix == ConnFix.turnOnWifi) {
                    expect(ios, isFalse);
                    expect(radio, isFalse);
                  }
                  // No duplicates.
                  expect(p.routes.toSet().length, p.routes.length);
                  expect(p.tier, isNot(LinkTier.checking));
                }
              }
            }
          }
        }
      }
    }
  });
}
