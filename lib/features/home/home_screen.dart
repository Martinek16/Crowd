import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/di.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../common/crowd_tokens.dart';
import '../../common/models.dart';
import '../../core/analytics.dart';
import '../../core/app_info.dart';
import '../../core/beta_telemetry_service.dart';
import '../../core/connectivity_checker.dart';
import '../../core/device/device_checker.dart';
import '../../core/permissions_service.dart';
import '../../core/supabase_service.dart';
import '../../platform/network_lock_service.dart';
import '../group_mode/discovered_room.dart';
import '../group_mode/event_info_screen.dart';
import '../group_mode/group_mode_screen.dart';
import '../group_mode/qr_scanner_screen.dart';
import '../settings/setup_screen.dart';
import 'home_nearby_controller.dart';
import 'widgets/hero_background.dart';
import 'widgets/home_hero.dart';
import 'widgets/home_tiles.dart';
import 'widgets/home_pages.dart';
import 'widgets/nearby_sheet.dart';

/// Home: a dark hero that collapses to a wordmark bar, over a sheet of tiles.
///
/// Home runs discovery itself so the nearby tile can be honest before the user
/// taps anything. Discovery is expensive (multicast lock + BLE), so it runs only
/// while Home is the visible route and the app is in the foreground — every push
/// awaits and then resumes it, because `GroupModeScreen.dispose()` stops
/// discovery globally.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  final _nearby = HomeNearbyController();
  final _scrollController = ScrollController();
  bool _discovering = false;

  /// How often Home restarts discovery while it has found nothing. A beacon
  /// missed at launch — the host started after us, the radio was still coming
  /// up — otherwise leaves the card saying "no shows nearby" until the user
  /// taps it, which is the one thing an auto-utility must not need.
  ///
  /// The card never asks for a tap to search: discovery runs from the moment
  /// Home is on screen and this timer keeps it running. A tap only opens the
  /// browse screen.
  static const _rescanEvery = Duration(seconds: 20);

  Timer? _rescanTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _maybeShowBetaPrompt();
      if (mounted) await _startDiscovery();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopDiscovery();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (ModalRoute.of(context)?.isCurrent ?? false) _startDiscovery();
    } else if (state == AppLifecycleState.paused) {
      _stopDiscovery();
    }
  }

  // ── Discovery lifecycle ───────────────────────────────────────────────────

  Future<void> _startDiscovery() async {
    _rescanTimer ??= Timer.periodic(_rescanEvery, (_) => _autoRescan());

    final granted = await PermissionsService.hasNanBle;
    if (!mounted) return;
    _nearby.setPermissionGranted(granted);

    final hasNetwork = await ConnectivityChecker.hasLocalNetwork();
    if (!mounted) return;
    setState(() => _nearby.setHasNetwork(hasNetwork));

    // The host's UDP beacons are broadcast frames, which Android drops without
    // a MulticastLock. The lock is ref-counted, so holding it here is safe even
    // while the visualizer holds its own reference.
    if (!_discovering) {
      _discovering = true;
      NetworkLockService.acquire();
    }
    await ref.read(groupControllerProvider.notifier).startDiscovery();
  }

  /// The periodic retry. It runs only while Home is the visible route and only
  /// while nothing has been found: restarting discovery on top of a live room
  /// list would tear down the subscription the card is reading from.
  void _autoRescan() {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    if (_nearby.rooms.isNotEmpty) return;
    _startDiscovery();
  }

  void _stopDiscovery() {
    _rescanTimer?.cancel();
    _rescanTimer = null;
    if (!_discovering) return;
    _discovering = false;
    ref.read(groupControllerProvider.notifier).stop();
    NetworkLockService.release();
    _nearby.reset();
  }

  /// Push a screen, then resume discovery — several of the destinations stop it.
  ///
  /// [route] is the transition: the default for everything reached from a card,
  /// and [appRouteZoom] for the one card that starts a show.
  Future<void> _push(
    Widget screen, [
    PageRoute<void> Function(Widget) route = appRoute,
  ]) async {
    await Navigator.push(context, route(screen));
    if (mounted) await _startDiscovery();
  }

  // ── Taps ──────────────────────────────────────────────────────────────────

  void _onStart() {
    Analytics.capture('start_tapped');
    _push(const SetupScreen(), appRouteZoom);
  }

  Future<void> _onNearby() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!_nearby.acceptTap(nowMs: now)) return;
    Analytics.capture('join_group_tapped');

    switch (_nearby.state) {
      case NearbyState.permissionNeeded:
        final granted = await PermissionsService.ensureNanBle();
        if (!mounted) return;
        _nearby.setPermissionGranted(granted);
        await _startDiscovery();
      case NearbyState.one when _nearby.canJoinDirectly(nowMs: now):
        await _push(EventInfoScreen(room: _nearby.rooms.single));
      case NearbyState.many:
        await NearbySheet.show(
          context,
          rooms: _nearby.rooms,
          onJoin: (room) {
            Navigator.pop(context);
            _push(EventInfoScreen(room: room));
          },
        );
      // A single room that has not held still yet, nothing found, or no local
      // network: open the full browse screen instead of joining blind. It also
      // carries the manual code field and the "no Wi-Fi" explanation.
      case NearbyState.one:
      case NearbyState.searching:
      case NearbyState.noNetwork:
        await _push(const GroupModeScreen());
    }
  }

  Future<void> _onScanQr() async {
    if (!_nearby.acceptTap(nowMs: DateTime.now().millisecondsSinceEpoch)) {
      return;
    }
    final granted = await PermissionsService.ensureCamera();
    if (!granted || !mounted) return;

    final code = await Navigator.push<String>(
      context,
      appRoute(const QRScannerScreen()),
    );
    if (code == null || code.trim().isEmpty || !mounted) {
      if (mounted) await _startDiscovery();
      return;
    }

    // A scanned code is always a full code — but the room may not have been
    // discovered yet, so fall back to the direct code rather than failing.
    final wanted = code.trim().toUpperCase();
    DiscoveredRoom? match;
    for (final r in _nearby.rooms) {
      final id = r.roomId.toUpperCase();
      if (id == wanted || id == 'ROOM_$wanted') {
        match = r;
        break;
      }
    }
    await _push(
      match != null
          ? EventInfoScreen(room: match, isQrScan: true)
          : EventInfoScreen(directCode: wanted, isQrScan: true),
    );
  }

  Future<void> _openOption(HomePage page) async {
    await openHomePage(context, page);
    if (mounted) await _startDiscovery();
  }

  Future<void> _openExternal(String url) async {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  void _selectEffect(EffectStyle style) {
    final from = ref.read(appStateProvider).settings.style;
    if (from == style) return;
    ref.read(appStateProvider.notifier).setStyle(style);
    Analytics.effectChanged(from: from.name, to: style.name);
  }

  // ── Beta opt-in ───────────────────────────────────────────────────────────

  Future<void> _maybeShowBetaPrompt() async {
    if (!mounted) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('demo_prompt_done') ?? false) return;
    await prefs.setBool('demo_prompt_done', true);

    if (!mounted) return;
    final accepted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (_) => const _DemoPromptSheet(),
    );

    if (accepted == true && mounted) {
      final p = ref.read(sharedPreferencesProvider);
      await p.setBool('analytics_opt_in', true);
      ref.read(analyticsOptInProvider.notifier).state = true;
      Analytics.setOptIn(true);
      Analytics.betaPromptAccepted();
      BetaTelemetryService.setOptIn(true);
      unawaited(SupabaseService.upsertBetaTester(appVersion: AppInfo.version));
      if (!(p.getBool('analytics_first_open_done') ?? false)) {
        await p.setBool('analytics_first_open_done', true);
        final identity = await DeviceChecker.loadDeviceIdentity();
        Analytics.appFirstOpen(
          osVersion: identity['os_version'] ?? Platform.operatingSystemVersion,
          deviceModel:
              identity['model'] ?? (Platform.isAndroid ? 'android' : 'ios'),
          appVersion: AppInfo.version,
        );
      }
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  ({String label, String meta, bool found}) _nearbyCopy(AppLocalizations l10n) {
    switch (_nearby.state) {
      case NearbyState.permissionNeeded:
        return (
          label: l10n.homeNearbyFind,
          meta: l10n.homeNearbyFindMeta,
          found: false,
        );
      case NearbyState.noNetwork:
        return (
          label: l10n.homeNearbyOffline,
          meta: l10n.homeNearbyOfflineMeta,
          found: false,
        );
      case NearbyState.searching:
        // Always "searching", never "tap to search again": discovery runs the
        // whole time Home is on screen and restarts itself every
        // [_rescanEvery], so a tap would not start anything the card is not
        // already doing.
        return (
          label: l10n.homeNearbyNone,
          meta: l10n.homeNearbySearching,
          found: false,
        );
      case NearbyState.one:
        final room = _nearby.rooms.single;
        // Name and phone count on one line: the subtitle is the action, and a
        // card that says "3 phones" where the other states say "tap to …"
        // was the only one on Home that did not name its own tap.
        final phones = l10n.homeNearbyPhones(
          HomeNearbyController.phonesIn(room),
        );
        return (
          label: '${room.name} · $phones',
          meta: l10n.homeNearbyJoin,
          found: true,
        );
      case NearbyState.many:
        return (
          label: l10n.homeNearbyMany,
          meta: l10n.homeNearbyChoose,
          found: true,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    final media = MediaQuery.of(context);

    _nearby.updateRooms(
      ref.watch(groupControllerProvider).discoveredRooms,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    final nearby = _nearbyCopy(l10n);

    // Past ~1.6 the fixed tile heights cannot hold two lines without clipping.
    final scaler = media.textScaler.clamp(
      maxScaleFactor: CrowdTokens.maxTextScale,
    );
    final grow = scaler.scale(100) / 100;
    final sheetHeaderHeight = media.padding.top + CrowdTokens.wordmarkBand;
    final m = homeMetrics(
      screen: media.size,
      topInset: media.padding.top,
      navBarInset: media.viewPadding.bottom,
      textGrow: grow,
    );

    /// How far the sheet has covered the wordmark row: 0 while the row still
    /// sits over the hero, 1 once the sheet is behind all of it.
    double headerProgress() {
      if (!_scrollController.hasClients) return 0;
      final transitionStart = m.hero - sheetHeaderHeight;
      return ((_scrollController.offset - transitionStart) / sheetHeaderHeight)
          .clamp(0.0, 1.0);
    }

    /// The sheet's hand-off from a card lying over the hero to the page itself,
    /// as a fraction of the hero's own height.
    ///
    /// Measured against the hero rather than the whole scroll: what the eye reads
    /// is the hero leaving, while the scroll's length depends on how much copy
    /// the cards happen to hold.
    double handoff() {
      if (!_scrollController.hasClients) return 0;
      return (_scrollController.offset / m.hero).clamp(0.0, 1.0);
    }

    return MediaQuery(
      data: media.copyWith(textScaler: scaler),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarContrastEnforced: false,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        child: Scaffold(
          backgroundColor: t.heroBg,
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: m.hero,
                child: HomeHero(
                  headline: l10n.homeHeadline,
                  background: const HeroBackground(),
                ),
              ),
              CustomScrollView(
                controller: _scrollController,
                // Home owns a snap inside the scroll range, but its outer
                // bounds are rigid: dragging past the final cards must not
                // stretch the whole sheet. Keep this explicit instead of
                // relying on whichever platform physics happens to be above
                // the route.
                physics: HomeSnapPhysics(
                  snap: m.hero,
                  parent: const ClampingScrollPhysics(),
                ),
                slivers: [
                  SliverToBoxAdapter(child: SizedBox(height: m.hero)),
                  SliverToBoxAdapter(
                    child: AnimatedBuilder(
                      animation: _scrollController,
                      // The rounded top belongs to a sheet lying over the hero.
                      // Once it has risen to the top of the screen there is
                      // nothing left for it to lie over, so the corner unwinds on
                      // the way up and lands flat.
                      builder: (context, child) {
                        final p = handoff();
                        // Squared, not staged: the edge is still visibly round
                        // where the movement begins and lands flat at the top,
                        // with no offset at which the corner suddenly starts
                        // moving. A threshold ramp gave the drag a kink the
                        // finger could feel.
                        final corner = p * p;
                        // The band above the cards opens in step with the sheet
                        // rising, not on a ramp of its own. The sheet's top edge
                        // is then at `hero - p * (hero - sheetHeaderHeight)` —
                        // one straight line from where the card rests to where
                        // it lands, and since the band is always the shorter of
                        // the two the card can only ever travel upward. Staged
                        // ramps were what made it overshoot the wordmark row and
                        // get pushed back down, which read as a bounce.
                        final band = sheetHeaderHeight * p;
                        return DecoratedBox(
                          decoration: BoxDecoration(
                            color: t.bg,
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(
                                CrowdTokens.r24 * (1 - corner * corner),
                              ),
                            ),
                          ),
                          // The room the wordmark needs is opened only at the very
                          // end, once the corner is flat: at rest there is no
                          // empty band above the first card, and by the time the
                          // row has landed on the pale surface the copy has
                          // stepped out from under it.
                          //
                          // Padding, not a transform: a transform slides the
                          // column down without telling the scroll view it got
                          // taller, so the last band of it — the build stamp —
                          // ends up under the navigation bar the moment the copy
                          // needs one pixel more than the division assumed.
                          child: Padding(
                            padding: EdgeInsets.only(top: band),
                            // One screen minus the band the padding above just
                            // took: the sheet is still exactly one screen tall,
                            // so the scroll ends with its top edge at the top of
                            // the screen and no empty canvas under the stamp —
                            // but copy that outgrows the division now lengthens
                            // the scroll instead of hanging off the bottom.
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: math.max(
                                  0,
                                  media.size.height - band,
                                ),
                              ),
                              child: child,
                            ),
                          ),
                        );
                      },
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          CrowdTokens.gutter,
                          CrowdTokens.gutter,
                          CrowdTokens.gutter,
                          CrowdTokens.gestureBottomReserve(
                            media.viewPadding.bottom,
                          ),
                        ),
                        // Two things on the sheet are read off the hand-off,
                        // and only two: the primary card's height and the fold
                        // under the primary row. Every other card keeps its
                        // resting height the whole way up — see `m.expanded` for
                        // why one card resizing reads better than four.
                        child: AnimatedBuilder(
                          animation: _scrollController,
                          builder: (context, _) {
                            // Reduce motion: the two states, nothing between.
                            final p = media.disableAnimations
                                ? (handoff() >= 0.5 ? 1.0 : 0.0)
                                : handoff();
                            final e = m.expanded;
                            double to(double rest, double open) =>
                                rest + (open - rest) * p;
                            // The secondary half of the sheet is under the
                            // fold at rest and has no business fading in with
                            // the first millimetre of the drag. Squared rather
                            // than a ramp with a start: it is invisible for the
                            // first third of the hand-off either way, and a
                            // fade with no threshold has nothing to pop at.
                            final reveal = p * p;
                            return Column(
                              children: [
                                if (!SupabaseService.isInitialized)
                                  _MisbuildBanner(
                                    text: l10n.homeMisbuildNoBackend,
                                  ),
                                StartTile(
                                  title: l10n.homeStartTitle,
                                  meta: l10n.homeStartSubtitle,
                                  height: to(m.start, e.start),
                                  onTap: _onStart,
                                ),
                                const SizedBox(height: homeGap),
                                Row(
                                  children: [
                                    Expanded(
                                      // Two thirds of the row to the copy, one
                                      // to the glyph: the QR card holds one
                                      // icon, the nearby card a room name and
                                      // its phone count.
                                      flex: 2,
                                      child: NearbyTile(
                                        label: nearby.label,
                                        meta: nearby.meta,
                                        found: nearby.found,
                                        height: m.row,
                                        // Tappable while discovery is still
                                        // running: the tap opens the browse
                                        // screen, which is where waiting for a
                                        // room belongs. Dimming the card made
                                        // the first seconds on Home look broken.
                                        onTap: _onNearby,
                                      ),
                                    ),
                                    const SizedBox(width: homeGap),
                                    Expanded(
                                      child: QrTile(
                                        label: l10n.qrScanTitle,
                                        height: m.row,
                                        onTap: _onScanQr,
                                      ),
                                    ),
                                  ],
                                ),
                                // At rest this is the fold — whatever the screen
                                // has left below the primary row, so those two
                                // cards are the last thing visible and nothing
                                // peeks out under them. On the way up it closes
                                // into the one wide gap on the sheet.
                                SizedBox(height: to(m.fold, e.sectionGap)),
                                Opacity(
                                  opacity: reveal,
                                  child: Column(
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              children: [
                                                HomeLinkTile(
                                                  leading: InstagramMark(
                                                    color: t.text,
                                                  ),
                                                  label: l10n.homeTileFollow,
                                                  height: m.option,
                                                  color: homeTerracottaLight,
                                                  foreground: t.text,
                                                  onTap: () => unawaited(
                                                    _openExternal(
                                                      'https://www.instagram.com/crowdapp.live/',
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(height: homeGap),
                                                HomeLinkTile(
                                                  icon: Icons.language_outlined,
                                                  label: l10n.homeTileWebsite,
                                                  height: m.option,
                                                  color: homeStone,
                                                  foreground: t.text,
                                                  onTap: () => unawaited(
                                                    _openExternal(
                                                      'https://crowdapp.live',
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: homeGap),
                                          Expanded(
                                            flex: 2,
                                            child: HomeEffectCarousel(
                                              height: 2 * m.option + homeGap,
                                              onSelected: _selectEffect,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: homeGap),
                                      Row(
                                        children: [
                                          for (final (
                                                i,
                                                (icon, label, page, fill),
                                              )
                                              in [
                                                (
                                                  Icons.graphic_eq_outlined,
                                                  l10n.homeTileAudio,
                                                  HomePage.audio,
                                                  homeGreige,
                                                ),
                                                (
                                                  Icons.flag_outlined,
                                                  l10n.homeTileFeedback,
                                                  HomePage.feedback,
                                                  homeOchre,
                                                ),
                                                (
                                                  Icons.settings_outlined,
                                                  l10n.homeTileSettings,
                                                  HomePage.settings,
                                                  homeOlive,
                                                ),
                                              ].indexed) ...[
                                            if (i > 0)
                                              const SizedBox(width: homeGap),
                                            Expanded(
                                              child: OptionTile(
                                                icon: icon,
                                                label: label,
                                                height: e.option,
                                                color: fill,
                                                foreground: t.text,
                                                onTap: () => _openOption(page),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              // The sheet may only be opened from the sheet itself. The scroll
              // view fills the screen, so without this guard a drag over the
              // dark hero also moves it. Keep the guard exactly as tall as the
              // hero that is still visible; once the sheet covers the hero it
              // shrinks away and cannot block the expanded content.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: m.hero,
                child: AnimatedBuilder(
                  animation: _scrollController,
                  builder: (context, _) {
                    final offset = _scrollController.hasClients
                        ? _scrollController.offset
                        : 0.0;
                    final visibleHero = math.max(0.0, m.hero - offset);
                    return Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        key: const ValueKey('home-hero-scroll-guard'),
                        width: double.infinity,
                        height: visibleHero,
                        child: const AbsorbPointer(),
                      ),
                    );
                  },
                ),
              ),
              // The wordmark row carries no fill of its own: only the glyph
              // colour crosses over, so whatever ends up behind it — the dark
              // hero today, a video later — shows through unchanged.
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: sheetHeaderHeight,
                child: AnimatedBuilder(
                  animation: _scrollController,
                  builder: (context, child) {
                    final progress = headerProgress();
                    final style = SystemUiOverlayStyle(
                      statusBarColor: Colors.transparent,
                      statusBarIconBrightness: progress > 0.55
                          ? Brightness.dark
                          : Brightness.light,
                      statusBarBrightness: progress > 0.55
                          ? Brightness.light
                          : Brightness.dark,
                    );
                    return AnnotatedRegion<SystemUiOverlayStyle>(
                      value: style,
                      child: IgnorePointer(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            CrowdTokens.gutter,
                            media.padding.top + CrowdTokens.s8,
                            CrowdTokens.gutter,
                            0,
                          ),
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: Text(
                              'Crowd.',
                              style: CrowdTokens.wordmark.copyWith(
                                color: Color.lerp(t.onHero, t.text, progress)!,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Home's vertical layout, derived from the window alone.
///
/// Pure and public because the two rules that make the screen read correctly are
/// invisible in `build` and trivially broken by editing one gap: at rest the
/// three primary cards are the *last* thing on screen — no secondary card may
/// peek under them — and they clear the navigation bar by one
/// [CrowdTokens.gutter]. Both live in `test/features/home/home_metrics_test.dart`.
///
/// [navBarInset] is `viewPadding.bottom`, not `padding.bottom`: Home sets
/// `resizeToAvoidBottomInset: false`, so `padding` collapses to zero while a
/// keyboard is up and would briefly drop the cards onto the navigation bar.
///
({
  double hero,
  double start,
  double row,
  double option,
  double fold,
  ({
    double start,
    double row,
    double option,
    double beta,
    double sectionGap,
    bool fills,
  })
  expanded,
})
homeMetrics({
  required Size screen,
  required double topInset,
  required double navBarInset,
  required double textGrow,
}) {
  // Width, gutters and the two gaps define one square grid unit.
  final row = (screen.width - 2 * CrowdTokens.gutter - 2 * homeGap) / 3;
  // Keep the same visible gap under the primary row as the gap between cards.
  // Android's gesture pill starts one 4 pt step inside the reported navigation
  // inset, so reserving the rest produces an 8 pt optical gap. A phone that
  // reports no inset keeps that same gap to the screen edge.
  final reserve = CrowdTokens.gestureBottomReserve(navBarInset);
  // Two secondary rows and the gap between them: the primary card is the largest
  // thing on the sheet without being a block of empty fill, and its height is a
  // multiple of the row under it rather than an arbitrary number. The floor is
  // two lines of title plus its subtitle at the largest text scale Home allows;
  // below that the tile would clip rather than merely look cramped.
  //
  // This is the card at rest; `expanded.start` is the same card at the top of
  // the scroll.
  final start = 2 * row + homeGap;
  // The sheet at rest: its top inset down to the bottom of the primary row.
  final primary = CrowdTokens.gutter + start + homeGap + row;
  // Whatever the cards do not take goes to the hero, never to the fold: slack in
  // the fold is a band of empty canvas between the primary row and the bottom
  // edge, and at rest that reads as a clipped screen rather than as a folded one.
  final hero = (screen.height - (primary + reserve)).clamp(
    220.0,
    screen.height * 0.55,
  );
  final fold = math.max(CrowdTokens.s4, screen.height - hero - primary);

  // ── The sheet once it has risen to the top ──────────────────────────────
  //
  // Up there the sheet is the whole screen under the wordmark row, and the
  // slack the hero used to hold has to go somewhere. It goes into the seam
  // between the two primary cards and the three secondary ones — and into
  // nothing else. No card resizes at all.
  //
  // Both of the other two places it has been are worse, and each was tried:
  //  - above the first card, as a band under the wordmark — a hole at the top
  //    of the sheet;
  //  - into the primary card, so it grows on the way up — the card then
  //    inflates downward while the finger drags upward, and everything under
  //    it rises at about half the speed of the gesture. That lag is what reads
  //    as "the cards move down a bit".
  // In the seam it is invisible at rest (it is under the fold) and every card
  // travels at exactly the speed of the finger, less the small share the
  // wordmark's band takes.
  //
  // What is left for the seam is the window minus everything else in the
  // column: the top inset, the cards, their gaps and the system inset. The
  // build stamp lives on the Settings page, so the lower row ends the sheet.
  final window = screen.height - topInset - CrowdTokens.wordmarkBand;
  final showcase = 2 * row + homeGap;
  final slack =
      window -
      (CrowdTokens.gutter +
          start +
          homeGap +
          row +
          expSectionGap +
          showcase +
          homeGap +
          row +
          reserve);
  // On a short or large-text phone the column is already taller than the
  // window: there is no seam to open and the sheet scrolls instead. The scroll
  // view is already there, it simply gets something to do.
  final fills = slack >= 0;

  return (
    hero: hero,
    start: start,
    row: row,
    // The square QR card's height exactly: the secondary row then reads as the
    // same module as the primary one, and an icon over a label is all it has to
    // hold anyway.
    option: row,
    // Everything the screen has left under the primary row. Measured rather
    // than fixed so it still reaches the bottom edge when `hero` clamped, which
    // is what keeps the secondary cards out of sight on a short or large-text
    // phone. The floor is the same small step: on a screen too short for a fold,
    // cards touching would be worse than cards showing.
    fold: fold,
    expanded: (
      start: start,
      row: row,
      // The lower row is three grid units, like every row above it: the sheet
      // reads as one 3-wide grid with the showcase as its 2x2 block.
      option: row,
      beta: row,
      // The seam carries the slack on top of its own width, so the two blocks
      // it separates stay as far apart as they were designed to be even on a
      // window with nothing to give.
      sectionGap: expSectionGap + math.max(0.0, slack),
      fills: fills,
    ),
  );
}

/// Distance between two cards on Home. Tighter than [CrowdTokens.gap], which
/// the setup and group screens keep: Home's grid reads as one block.
const double homeGap = 6;

/// The one gap on the expanded sheet that is not [homeGap]: it splits
/// the three cards that start or join a show from the ones that only configure.
/// Twice [homeGap] and narrower than a card, so it reads as a seam rather than
/// as a hole.
const double expSectionGap = CrowdTokens.s12;

/// Lines of disclosure on the beta card. Each one names something the app does
/// or does not do with what leaves the phone.
const int betaCardLines = 3;

/// The beta card's height, the same at rest and at the top of the scroll.
///
/// The card is the one block on Home that is measured from its own copy rather
/// than given a share of the screen: its padding, the title's line box and one
/// line per disclosure. [BetaTile] takes this as a floor, so a text scale that
/// needs more than this grows the card and scrolls the sheet — it never clips
/// a line of it.
double betaCardHeight(double textGrow) =>
    2 * CrowdTokens.s12 +
    // The title row is as tall as the toggle beside it until the text scale
    // overtakes it — 28 dp of switch, measured, not guessed.
    math.max(28.0, 22 * textGrow) +
    betaCardLines * (CrowdTokens.s4 + 18 * textGrow);

/// Physics that refuse to park inside the hero's collapse.
///
/// The collapse is a hand-off between two states, and half of it is neither: the
/// wordmark sits mid-colour over a half-rounded sheet. So a flick that would come
/// to rest inside it carries on to whichever end it was already heading for, at
/// the speed it was thrown with — a spring seeded with the gesture's own
/// velocity, not a fixed-duration animation that would ignore it.
///
/// Flings that already clear the collapse are left alone: overriding them would
/// stop a deliberate swipe down to the cards dead at the top of the sheet.
class HomeSnapPhysics extends ScrollPhysics {
  const HomeSnapPhysics({required this.snap, super.parent});

  /// The offset at which the hero is fully collapsed.
  final double snap;

  @override
  HomeSnapPhysics applyTo(ScrollPhysics? ancestor) =>
      HomeSnapPhysics(snap: snap, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    final natural = super.createBallisticSimulation(position, velocity);
    if (snap <= 0) return natural;

    final end = natural?.x(double.infinity) ?? position.pixels;
    // Already leaving the collapse under its own steam, or not in it at all.
    if (end <= 0 || end >= snap) return natural;

    final tolerance = toleranceFor(position);
    final target = velocity.abs() > tolerance.velocity
        ? (velocity > 0 ? snap : 0.0)
        : (end < snap / 2 ? 0.0 : snap);
    if ((target - position.pixels).abs() < tolerance.distance) return null;

    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }
}

class _MisbuildBanner extends StatelessWidget {
  const _MisbuildBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: CrowdTokens.s12),
      padding: const EdgeInsets.symmetric(
        horizontal: CrowdTokens.s12,
        vertical: CrowdTokens.s8,
      ),
      decoration: BoxDecoration(
        color: t.error,
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: CrowdTokens.tileMeta.copyWith(color: Colors.white),
      ),
    );
  }
}

// ── Beta opt-in prompt ────────────────────────────────────────────────────────

class _DemoPromptSheet extends StatelessWidget {
  const _DemoPromptSheet();

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final l10n = AppLocalizations.of(context);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(24, 20, 24, 28 + bottomPad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            l10n.betaTitle,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              height: 1.2,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Text(
            l10n.betaBody,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textSecondary,
              height: 1.5,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                _InfoRow(
                  icon: Icons.devices_rounded,
                  text: l10n.betaInfoDevice,
                ),
                _InfoRow(
                  icon: Icons.network_wifi_rounded,
                  text: l10n.betaInfoNetwork,
                ),
                _InfoRow(
                  icon: Icons.bar_chart_rounded,
                  text: l10n.betaInfoPerformance,
                ),
                _InfoRow(
                  icon: Icons.block_rounded,
                  text: l10n.betaInfoNoPersonal,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
              child: Text(
                l10n.betaJoin,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(
                l10n.betaSkip,
                style: const TextStyle(
                  fontSize: 15,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String text;
  const _InfoRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(icon, size: 15, color: AppColors.brand),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 13, color: AppColors.textBody),
            ),
          ),
        ],
      ),
    );
  }
}
