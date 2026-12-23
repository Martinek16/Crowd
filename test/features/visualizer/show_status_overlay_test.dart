import 'package:crowd/features/group_mode/connection_plan.dart';
import 'package:crowd/features/visualizer/show_status_overlay.dart';
import 'package:crowd/features/visualizer/sound_quality.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late int exits;
  late int dismissals;
  late int reads;

  const host = ShowStatus(mic: 1, guests: 12, link: LinkTier.excellent);

  Future<void> pump(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    double textScale = 1.0,
    ShowStatus Function()? read,
  }) async {
    exits = 0;
    dismissals = 0;
    reads = 0;
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: ShowStatusOverlay(
              read: () {
                reads++;
                return read?.call() ?? host;
              },
              edgeWidth: 24,
              onExit: () => exits++,
              onDismiss: () => dismissals++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  const middle = Offset(400, 300);

  testWidgets('one tap leaves, also straight after it opened', (tester) async {
    await pump(tester);
    await tester.tapAt(middle);
    expect(exits, 1);
  });

  testWidgets('a thumb resting on the edge does not block leaving', (
    tester,
  ) async {
    await pump(tester);
    final thumb = await tester.startGesture(const Offset(5, 300));
    await tester.tapAt(middle);
    expect(exits, 1);
    await thumb.up();
  });

  testWidgets('doing nothing closes it, and the values are no longer read', (
    tester,
  ) async {
    await pump(tester);
    await tester.pump(ShowStatusOverlay.timeout);
    expect(dismissals, 1);
    expect(exits, 0);
    await tester.pumpWidget(const SizedBox.shrink());
    final before = reads;
    await tester.pump(const Duration(seconds: 5));
    expect(reads, before);
  });

  testWidgets('a finger resting through the timeout does not count', (
    tester,
  ) async {
    await pump(tester);
    await tester.pump(const Duration(milliseconds: 4900));
    final finger = await tester.startGesture(middle);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpWidget(const SizedBox.shrink());
    await finger.up();
    expect(exits, 0);
  });

  testWidgets('long press, swipe, second finger and edge do not count', (
    tester,
  ) async {
    await pump(tester);

    final held = await tester.startGesture(middle);
    await tester.pump(const Duration(milliseconds: 360));
    await held.up();
    await tester.dragFrom(middle, const Offset(80, 0));
    final resting = await tester.startGesture(const Offset(200, 200));
    await tester.tapAt(middle);
    await resting.up();
    await tester.tapAt(const Offset(10, 300));

    expect(exits, 0);
  });

  testWidgets('shows only the rows that apply and follows the values', (
    tester,
  ) async {
    var status = const ShowStatus(mic: 3);
    await pump(tester, read: () => status);
    expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
    expect(find.byIcon(Icons.wifi_rounded), findsNothing);
    expect(find.byIcon(Icons.smartphone_rounded), findsNothing);
    expect(
      find.text('Move closer to the speaker or turn the music up.'),
      findsNothing,
    );

    status = const ShowStatus(link: LinkTier.poor); // guest
    await tester.pump(ShowStatusOverlay.refresh);
    expect(find.byIcon(Icons.mic_rounded), findsNothing);
    expect(find.byIcon(Icons.wifi_rounded), findsOneWidget);
    expect(find.text('Weak'), findsNothing); // bars, no words

    status = host; // weak mic
    await tester.pump(ShowStatusOverlay.refresh);
    expect(find.text('12'), findsOneWidget);
    expect(
      find.text('Move closer to the speaker or turn the music up.'),
      findsOneWidget,
    );
  });

  testWidgets('status is one row on top, exit line in the screen centre', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in AppLocalizations.supportedLocales) {
      await pump(tester, locale: locale);
      final l10n = lookupAppLocalizations(locale);
      final ys = [
        Icons.mic_rounded,
        Icons.smartphone_rounded,
        Icons.wifi_rounded,
      ].map((i) => tester.getCenter(find.byIcon(i)).dy).toList();
      expect((ys.first - ys.last).abs(), lessThan(1), reason: '$locale');
      expect((ys.first - ys[1]).abs(), lessThan(1), reason: '$locale');
      expect(ys.first, lessThan(60), reason: '$locale');
      final text = tester.getRect(find.text(l10n.visTapToExit));
      final icon = tester.getRect(find.byIcon(Icons.touch_app_rounded));
      final line = icon.expandToInclude(text);
      expect((line.center.dx - 160).abs(), lessThan(1), reason: '$locale');
      expect((line.center.dy - 284).abs(), lessThan(1), reason: '$locale');
      expect(icon.right, lessThan(text.left), reason: '$locale');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('fits a small screen with huge text in every locale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final locale in AppLocalizations.supportedLocales) {
      await pump(tester, locale: locale, textScale: 3);
      expect(tester.takeException(), isNull, reason: '$locale');
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('says why the light cannot come on, only then', (tester) async {
    var status = host;
    await pump(tester, read: () => status);
    expect(find.byIcon(Icons.flashlight_off_rounded), findsNothing);
    for (final (why, text) in [
      (NoLight.tooWarm, 'Phone too warm. The light comes back by itself.'),
      (NoLight.noFlashlight, 'No flashlight on this device'),
    ]) {
      status = ShowStatus(mic: 3, noLight: why);
      await tester.pump(ShowStatusOverlay.refresh);
      expect(find.byIcon(Icons.flashlight_off_rounded), findsOneWidget);
      expect(find.text(text), findsOneWidget);
    }
  });

  test('mic bars follow the RMS thresholds', () {
    expect(micBars(0), 0);
    expect(micBars(0.010), 1);
    expect(micBars(0.015), 2);
    expect(micBars(0.05), 3);
  });
}
