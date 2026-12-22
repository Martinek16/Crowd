import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/app/di.dart';
import 'package:crowd/features/home/widgets/home_pages.dart';
import 'package:crowd/features/home/widgets/home_tiles.dart';
import 'package:crowd/l10n/app_localizations.dart';

/// A sub-page as [CrowdSubpage] lays it out, on a small phone.
///
/// The point of the test is the promise the shell makes: the content scrolls,
/// the pinned action does not, and neither overflows at text scale 1.0 or at
/// the 1.6 the tokens clamp to.
Widget _harness({
  required double scale,
  Size size = const Size(360, 640),
  List<Widget> children = const [],
  String? intro,
  Widget? bottomAction,
  Widget? bottomActions,
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(scale),
        viewInsets: viewInsets,
      ),
      child: CrowdSubpage(
        title: 'Audio',
        intro: intro,
        bottomAction: bottomAction,
        bottomActions: bottomActions,
        children: children,
      ),
    ),
  );
}

/// Roughly what the Audio page carries: two blocks of content and an action.
List<Widget> _audioLike() => [
  const SubpageSection('Learning'),
  const Text('Status: No tuning yet'),
  const SubpageDivider(),
  const SubpageExpandable(
    label: 'Reset audio data',
    body: ['Clears learned audio calibration for this phone.'],
  ),
  const SubpageSection('Speaker timing'),
  const Text('Status: Not measured'),
  const SubpageDivider(),
  SubpageButton(label: 'Measure timing', filled: false, onTap: () {}),
];

double _scrollExtent(WidgetTester tester) {
  return tester
      .state<ScrollableState>(find.byType(Scrollable))
      .position
      .maxScrollExtent;
}

Widget _audioPageHarness({bool showDevTools = false}) {
  return MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: AudioPage(showDevTools: showDevTools, supportsCalibration: true),
  );
}

void main() {
  group('CrowdSubpage', () {
    testWidgets('lays out header, intro and content without overflowing', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          scale: 1.0,
          intro: 'Nothing is recorded.',
          children: _audioLike(),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Audio'), findsOneWidget);
      expect(find.text('Nothing is recorded.'), findsOneWidget);
    });

    testWidgets('and it still does not overflow at the clamped text scale', (
      tester,
    ) async {
      // 2.0 asked for, 1.6 delivered: the page clamps the system scale.
      await tester.pumpWidget(_harness(scale: 2.0, children: _audioLike()));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a document too long to fit scrolls', (tester) async {
      await tester.pumpWidget(
        _harness(
          scale: 1.0,
          children: List.generate(
            20,
            (i) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text('Block $i\nx'),
            ),
          ),
        ),
      );
      expect(_scrollExtent(tester), greaterThan(0));
    });

    testWidgets('the pinned action stays out of the scroll view', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          scale: 1.0,
          bottomAction: SubpageButton(label: 'Send', onTap: () {}),
          children: List.generate(
            20,
            (i) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text('Block $i\nx'),
            ),
          ),
        ),
      );
      final before = tester.getTopLeft(find.text('Send')).dy;
      await tester.drag(find.byType(Scrollable), const Offset(0, -300));
      await tester.pump();
      expect(_scrollExtent(tester), greaterThan(0));
      expect(
        tester.getTopLeft(find.text('Send')).dy,
        before,
        reason: 'The pinned action must not move when the content scrolls',
      );
    });

    testWidgets('pinned actions stay at the bottom while content scrolls', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          scale: 1.0,
          bottomActions: Row(
            children: [
              Expanded(
                child: SubpageButton(label: 'Measure', onTap: () {}),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SubpageButton(label: 'Reset', onTap: () {}),
              ),
            ],
          ),
          children: List.generate(
            20,
            (i) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text('Block $i\nx'),
            ),
          ),
        ),
      );
      final before = tester.getTopLeft(find.text('Measure')).dy;
      await tester.drag(find.byType(Scrollable), const Offset(0, -300));
      await tester.pump();
      expect(_scrollExtent(tester), greaterThan(0));
      expect(tester.getTopLeft(find.text('Measure')).dy, before);
      expect(tester.getTopLeft(find.text('Reset')).dy, before);
    });

    testWidgets('switching fields does not move the page above the keyboard', (
      tester,
    ) async {
      await tester.pumpWidget(
        _harness(
          scale: 1.0,
          viewInsets: const EdgeInsets.only(bottom: 300),
          bottomAction: SubpageButton(label: 'Send', onTap: () {}),
          children: const [
            TextField(
              autofocus: true,
              minLines: 6,
              maxLines: null,
              scrollPadding: EdgeInsets.zero,
            ),
            SizedBox(height: 12),
            TextField(scrollPadding: EdgeInsets.zero),
          ],
        ),
      );
      await tester.pump();

      final titleTop = tester.getTopLeft(find.text('Audio')).dy;
      final scrollable = Scrollable.of(tester.element(find.text('Audio')));
      expect(scrollable.position.pixels, 0);

      await tester.showKeyboard(find.byType(TextField).last);
      await tester.pump();

      expect(tester.getTopLeft(find.text('Audio')).dy, titleTop);
      expect(
        scrollable.position.pixels,
        0,
        reason: 'Changing focus must not lift an already-visible form',
      );
    });
  });

  group('AudioPage', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    // The §17.1 sweep takes minutes and dumps a report into the log. It exists
    // for the developer holding the phone, and `showDevTools` defaults to
    // kDebugMode so it is gone from release and profile builds — this is the
    // assertion that keeps it that way.
    testWidgets('hides the dev sweep button when kDebugMode is false', (
      tester,
    ) async {
      await tester.pumpWidget(_audioPageHarness(showDevTools: false));
      await tester.pumpAndSettle();
      expect(find.textContaining('full audio check'), findsNothing);
    });

    testWidgets('and shows it when it is on', (tester) async {
      await tester.pumpWidget(_audioPageHarness(showDevTools: true));
      await tester.pumpAndSettle();
      expect(find.textContaining('full audio check'), findsNothing);
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
      expect(find.textContaining('full audio check'), findsOneWidget);
    });

    // The table is the page's only place for a user-facing verdict. Before
    // anything is measured it must still have all three rows, saying so in
    // words — an empty or half-height table reads as a page that failed to load.
    testWidgets('the facts table names every missing fact', (tester) async {
      await tester.pumpWidget(_audioPageHarness());
      await tester.pumpAndSettle();
      expect(find.text('No show yet'), findsOneWidget);
      expect(find.text('Not measured'), findsOneWidget);
      expect(find.text('Not yet'), findsOneWidget);
      // Three rows, three subjects — and the delay figure appears under
      // Advanced, not on the summary.
      expect(find.byType(SubpageDivider), findsNWidgets(3));
      expect(find.textContaining('Measured delay'), findsNothing);
    });

    testWidgets(
      'reports all three statuses before anything has been measured',
      (tester) async {
        await tester.pumpWidget(_audioPageHarness());
        await tester.pumpAndSettle();
        expect(find.text('No show yet'), findsOneWidget);
        expect(find.text('Not yet'), findsOneWidget);
        expect(find.text('Not measured'), findsOneWidget);
      },
    );

    testWidgets('keeps the audio summary, explanation and reset on one page', (
      tester,
    ) async {
      await tester.pumpWidget(_audioPageHarness());
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('audio-summary')), findsOneWidget);
      expect(find.text('Advanced'), findsOneWidget);
      expect(find.textContaining('plays a few test tones'), findsNothing);
      // Both actions are pinned at the very bottom, outside Advanced.
      expect(find.text('Measure'), findsOneWidget);
      expect(find.text('Reset audio data'), findsOneWidget);
      expect(find.text('Save'), findsNothing);
      expect(find.text('Clear'), findsNothing);
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
      expect(find.text('Measure'), findsOneWidget);
      expect(find.text('Reset audio data'), findsOneWidget);
      expect(find.textContaining('plays a few test tones'), findsNothing);
      // Each action explains itself in a short sheet before it does anything.
      await tester.tap(find.text('Measure'));
      await tester.pumpAndSettle();
      expect(find.text('Measure speaker delay'), findsOneWidget);
      expect(find.textContaining('quiet room'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset audio data'));
      await tester.pumpAndSettle();
      expect(find.textContaining('delete it in Settings'), findsOneWidget);
      expect(
        find.textContaining('clears what this phone learned'),
        findsNothing,
      );
    });

    // One scroll for the whole app: with realistic data, Advanced open, the
    // page still fits a small iPhone without scrolling.
    for (final size in [const Size(375, 667), const Size(390, 844)]) {
      testWidgets('fits ${size.width.toInt()}x${size.height.toInt()} '
          'with Advanced open and real values', (tester) async {
        SharedPreferences.setMockInitialValues({
          'dsp_device_stats_v1': '{"session_count":6,"learn_score":82}',
          'latency_cal_v1':
              '{"offsetMs":38,"medianMs":96,"halMs":58,"spreadMs":4,'
              '"kept":11,"played":12,"noiseDbfs":-52}',
        });
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        tester.view.padding = const FakeViewPadding(top: 20);
        tester.view.viewPadding = const FakeViewPadding(top: 20);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AudioPage(showDevTools: false, supportsCalibration: true),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Advanced'));
        await tester.pumpAndSettle();
        expect(find.text('Delay correction'), findsOneWidget);
        expect(_scrollExtent(tester), 0);
        expect(tester.takeException(), isNull);
      });
    }

    for (final (locale, advLabel) in [('en', 'Advanced'), ('sl', 'Napredno')]) {
      testWidgets(
        'fits without scrolling closed, and without overflow open, in $advLabel ($locale)',
        (tester) async {
          tester.view.physicalSize = const Size(360, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(locale),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const AudioPage(
                showDevTools: false,
                supportsCalibration: true,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(_scrollExtent(tester), 0);

          // Open, the page may scroll on a small phone; it must not overflow.
          await tester.tap(find.text(advLabel));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets(
      'opens Full audio check confirmation sheet when Run full audio check is tapped',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: AudioPage(showDevTools: true),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Advanced'));
        await tester.pumpAndSettle();

        expect(find.text('Run full audio check'), findsOneWidget);
        expect(find.textContaining('about 6 minutes'), findsNothing);

        await tester.tap(find.text('Run full audio check'));
        await tester.pumpAndSettle();

        expect(find.text('Full audio check'), findsOneWidget);
        expect(
          find.textContaining('1. Baseline speaker and microphone delay'),
          findsOneWidget,
        );
        expect(find.text('Start'), findsOneWidget);
        expect(find.text('Cancel'), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Full audio check'), findsNothing);
      },
    );
  });

  group('AboutPage', () {
    Widget about(double scale) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(360, 640),
          textScaler: TextScaler.linear(scale),
        ),
        child: const AboutPage(),
      ),
    );

    for (final scale in [1.0, 1.6]) {
      testWidgets('carries name, legal pages, licences and contact at $scale', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(about(scale));
        await tester.pumpAndSettle();

        expect(find.text('Crowd.'), findsOneWidget);
        expect(find.text('Privacy policy'), findsOneWidget);
        expect(find.text('Terms of use'), findsOneWidget);
        expect(find.text('Open-source licences'), findsOneWidget);
        expect(find.text('E-mail'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('SafetyPage', () {
    Future<SharedPreferences> pump(
      WidgetTester tester, {
      required bool preview,
      Size size = const Size(390, 844),
    }) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SafetyPage(showPreview: preview),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return prefs;
    }

    testWidgets('a normal build has the one working switch and nothing else', (
      tester,
    ) async {
      final prefs = await pump(tester, preview: false);
      expect(find.byType(CrowdToggle), findsOneWidget);
      expect(prefs.getBool(carefulModeKey), isNull);
      await tester.tap(find.text('Turn on comfort mode'));
      await tester.pumpAndSettle();
      expect(prefs.getBool(carefulModeKey), isTrue);
      expect(find.byType(CrowdToggle), findsOneWidget);
    });

    testWidgets('a test build opens three options once the mode is on', (
      tester,
    ) async {
      final prefs = await pump(tester, preview: true);
      expect(find.byType(CrowdToggle), findsOneWidget);
      await tester.tap(find.text('Turn on comfort mode'));
      await tester.pumpAndSettle();
      final toggles = tester.widgetList<CrowdToggle>(find.byType(CrowdToggle));
      expect(toggles.map((t) => t.value), [true, true, true, false]);
      await tester.tap(find.text('No moving patterns'));
      await tester.pumpAndSettle();
      expect(prefs.getBool(comfortLessMotionKey), isFalse);
    });

    for (final size in const [Size(375, 667), Size(360, 640)]) {
      testWidgets('fits $size without scrolling, options open', (tester) async {
        await pump(tester, preview: true, size: size);
        await tester.tap(find.text('Turn on comfort mode'));
        await tester.pumpAndSettle();
        final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
        expect(scroll.position.maxScrollExtent, 0);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('SettingsPage', () {
    for (final scale in [1.0, 1.6]) {
      testWidgets(
        'renders basic settings groups, About link and BetaTile card at $scale',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          final prefs = await SharedPreferences.getInstance();

          tester.view.physicalSize = const Size(360, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
              child: MaterialApp(
                locale: const Locale('en'),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: MediaQuery(
                  data: MediaQueryData(
                    size: const Size(360, 640),
                    textScaler: TextScaler.linear(scale),
                  ),
                  child: const SettingsPage(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Brightness follows the music'), findsOneWidget);
          expect(find.text('Allow flashlight'), findsNothing);
          expect(find.text('Comfort mode'), findsOneWidget);
          expect(find.text('Delete my data'), findsOneWidget);
          expect(find.text('Language'), findsOneWidget);
          expect(find.text('Dark mode'), findsNothing);
          expect(find.text('About'), findsOneWidget);
          expect(find.text('Permissions'), findsNothing);
          expect(find.byType(BetaTile), findsOneWidget);
          expect(find.text('Help make Crowd better'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('the brightness switch is kept; tapping again undoes it', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.text('Brightness follows the music');
      bool value() => ProviderScope.containerOf(
        tester.element(row),
      ).read(musicBrightnessProvider);
      // One node, one name, and it says it is a switch.
      expect(
        tester.getSemantics(row),
        isSemantics(
          label: 'Brightness follows the music',
          isButton: true,
          hasToggledState: true,
          isToggled: value(),
        ),
      );
      final before = value();
      for (final expected in [!before, before]) {
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(value(), expected);
        expect(prefs.getBool(musicBrightnessKey), expected);
      }
    });

    testWidgets(
      'BetaTile only opens Stop sharing confirmation when tapping the switch, not the card body',
      (tester) async {
        SharedPreferences.setMockInitialValues({'analytics_opt_in': true});
        final prefs = await SharedPreferences.getInstance();

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              analyticsOptInProvider.overrideWith((ref) => true),
            ],
            child: const MaterialApp(
              locale: Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: SettingsPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tapping the card title or body text must NOT open the confirmation sheet.
        await tester.tap(find.text('Help make Crowd better'));
        await tester.pumpAndSettle();
        expect(find.text('Stop sharing?'), findsNothing);

        // Tapping specifically on the BetaTile switch opens the confirmation sheet.
        final turnOff = find.descendant(
          of: find.byType(BetaTile),
          matching: find.byType(CrowdToggle),
        );
        await tester.ensureVisible(turnOff);
        await tester.pumpAndSettle();
        await tester.tap(turnOff);
        await tester.pumpAndSettle();
        expect(find.text('Stop sharing?'), findsOneWidget);
      },
    );
  });

  // issue-107: on a 320 dp phone at 1.3x text a word wider than its room was
  // broken mid-word ("Pertunjukanm / u", "Bahas / a").
  group('no mid-word breaks', () {
    test(
      'fitLongestWord shrinks only when one word is wider than the line',
      () {
        const style = TextStyle(fontSize: 30);
        const scaler = TextScaler.linear(1.3);
        final word = longestWordWidth('Pertunjukanmu', style, scaler);
        expect(fitLongestWord('Pertunjukanmu', style, scaler, word + 1), 1.0);
        final f = fitLongestWord('Pertunjukanmu', style, scaler, word / 2);
        expect(f, lessThan(0.5));
        expect(f, greaterThan(0.45));
        // Two short words wrap; they are not shrunk.
        expect(fitLongestWord('Tu show', style, scaler, word / 2), 1.0);
        expect(fitLongestWord('x', style, scaler, double.infinity), 1.0);
      },
    );

    test('fitWidest still fits under a non-linear (Android 14+) scaler', () {
      const style = TextStyle(fontSize: 30);
      final scaler = _NonLinearScaler();
      final full = widestLine(['Pertunjukanmu'], style, scaler);
      final f = fitWidest(['Pertunjukanmu'], style, scaler, full * 0.6);
      final shrunk = widestLine(
        ['Pertunjukanmu'],
        style.copyWith(fontSize: 30 * f),
        scaler,
      );
      expect(shrunk, lessThanOrEqualTo(full * 0.6));
    });

    for (final locale in const ['id', 'sl', 'de']) {
      testWidgets('Settings labels stay on one line in $locale at 1.3x', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
            child: MaterialApp(
              locale: Locale(locale),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const MediaQuery(
                data: MediaQueryData(
                  size: Size(320, 568),
                  textScaler: TextScaler.linear(1.3),
                ),
                child: SettingsPage(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(SettingsPage)),
        );
        // A one-word label laid out on more than one line was split mid-word.
        for (final label in [l10n.settingsLanguage]) {
          if (label.trim().contains(' ')) continue;
          final p = tester.renderObject<RenderParagraph>(find.text(label));
          final lines = p.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: label.length),
          );
          final tops = lines.map((b) => b.top.round()).toSet();
          expect(tops, hasLength(1), reason: '"$label" broke mid-word');
        }
        expect(tester.takeException(), isNull);
      });
    }
  });
}

/// Scales small text up more than large text, like Android 14+ font scaling.
class _NonLinearScaler extends TextScaler {
  @override
  double scale(double fontSize) => fontSize + 12 * (1 - fontSize / 60);

  @override
  double get textScaleFactor => 1.3;

  @override
  TextScaler clamp({double minScaleFactor = 0, double maxScaleFactor = 99}) =>
      this;
}
