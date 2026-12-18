import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/di.dart';
import '../../common/app_router.dart';
import '../../common/color_safety.dart';
import '../../common/crowd_confirm.dart';
import '../../common/crowd_grain.dart';
import '../../common/crowd_tokens.dart';
import '../../common/models.dart';
import '../../core/analytics.dart';
import '../../core/app_health_diagnostics.dart';
import '../../core/app_info.dart';
import '../../core/beta_telemetry_service.dart';
import '../../core/connectivity_checker.dart';
import '../../core/crash_reporter.dart';
import '../../core/device/device_checker.dart';
import '../../core/permissions_service.dart';
import '../../core/supabase_service.dart';
import '../../platform/network_lock_service.dart';
import '../group_mode/connection_plan.dart';
import '../group_mode/connection_prompts.dart';
import '../group_mode/discovered_room.dart';
import '../group_mode/event_info_screen.dart';
import '../group_mode/group_controller.dart';
import '../group_mode/invalid_qr_screen.dart';
import '../group_mode/join_code.dart';
import '../group_mode/qr_scanner_screen.dart';
import '../settings/setup_screen.dart';
import '../startup/startup_screen.dart';
import 'home_nearby_controller.dart';
import 'widgets/hero_background.dart';
import 'widgets/home_hero.dart';
import 'widgets/home_tiles.dart';
import 'widgets/home_pages.dart';
import 'widgets/nearby_page.dart';

/// Home: a dark hero that collapses to a wordmark bar, over a sheet of tiles.
///
/// Home runs discovery only once Nearby/BLE permissions are already granted so
/// cold launch never bombards the user with unprompted nearby-device dialogs.
/// Discovery is expensive (multicast lock + BLE), so it runs only while Home is
/// the visible route and the app is in the foreground — pushes await and resume
/// discovery on return when permissions remain granted.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({
    super.key,
    this.initialJoinCode,
    this.initialInvalidJoin = false,
  });

  final String? initialJoinCode;
  final bool initialInvalidJoin;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  final _nearby = HomeNearbyController();
  final _scrollController = ScrollController();
  late final GroupController _groupController;
  bool _discovering = false;
  bool _lastHasNetwork = true;

  /// Adaptive rescan cadence: bursts every 4 s for 32 s, then every 12 s
  /// (or 20 s when `net_fast_discovery_enabled` is 0). Only fires full NAN
  /// resubscribe every 16 s while keeping UDP/BLE polls responsive.
  final _rescanSchedule = DiscoveryRescanSchedule();

  Timer? _rescanTimer;
  int _lastManualRefreshMs = -10000;

  /// One key per card that opens a page, so the page can grow out of it.
  final _cardKeys = <Object, GlobalKey>{};
  GlobalKey _cardKey(Object id) => _cardKeys.putIfAbsent(id, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    _groupController = ref.read(groupControllerProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      FlutterNativeSplash.remove();
      if (!mounted) return;

      // Force-update check first (from cached config, zero-wait)
      final cachedConfig = await StartupCoordinator.readCachedConfig();
      if (!mounted) return;
      if (StartupCoordinator.isUpdateRequired(cachedConfig)) {
        await StartupCoordinator.showForceUpdateDialog(
          context,
          StartupCoordinator.updateMessage(context, cachedConfig),
          config: cachedConfig,
        );
        return;
      }

      // Zero-screen cold start (issue-96): open Home immediately on launch #1
      // without an onboarding carousel, while deferring the beta opt-in prompt
      // until launch #2+.
      final prePrefs = ref.read(sharedPreferencesProvider);
      final wasOnboarded = prePrefs.getBool('onboarding_done') ?? false;
      if (!wasOnboarded) {
        await prePrefs.setBool('onboarding_done', true);
      } else {
        await _maybeShowBetaPrompt();
      }
      if (!mounted) return;

      // Background profiling and remote config refresh (non-blocking)
      StartupCoordinator.runBackgroundTasks();

      // Pending deep-link join code (after force-update gate)
      final initialCode = widget.initialJoinCode;
      if (mounted && initialCode != null && isValidJoinCode(initialCode)) {
        await _joinByCode(initialCode);
      } else if (mounted && widget.initialInvalidJoin) {
        await _push(const InvalidQrScreen(), from: 'qr');
      }

      // Just-In-Time permissions: probe without prompting on cold start. Only
      // start discovery automatically if the user already granted Nearby/BLE.
      if (mounted) {
        final granted = await PermissionsService.hasNanBle;
        if (!mounted) return;
        if (granted) {
          await _startDiscovery();
        } else {
          setState(() => _nearby.setPermissionGranted(false));
        }
      }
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
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        unawaited(_resumeDiscoveryIfGranted());
      }
    } else if (state == AppLifecycleState.paused) {
      _stopDiscovery();
    }
  }

  Future<void> _resumeDiscoveryIfGranted() async {
    final granted = await PermissionsService.hasNanBle;
    if (!mounted) return;
    if (granted) {
      await _startDiscovery();
    } else {
      setState(() => _nearby.setPermissionGranted(false));
    }
  }

  // ── Discovery lifecycle ───────────────────────────────────────────────────

  void _scheduleRescan() {
    _rescanTimer?.cancel();
    final diag = AppHealthDiagnostics.instance;
    _rescanSchedule.enabled = diag.fastDiscoveryEnabled;
    final delay = _rescanSchedule.nextDelay(diag.nowMs);
    _rescanTimer = Timer(delay, _autoRescan);
  }

  Future<void> _startDiscovery() async {
    final diag = AppHealthDiagnostics.instance;
    _rescanSchedule.enabled = diag.fastDiscoveryEnabled;
    _rescanSchedule.start(diag.nowMs);
    _scheduleRescan();

    final granted = await PermissionsService.hasNanBle;
    if (!mounted) return;
    _nearby.setPermissionGranted(granted);

    final hasNetwork = await _hasUsableNetwork();
    if (!mounted) return;
    setState(() {
      _lastHasNetwork = hasNetwork;
      _nearby.setHasNetwork(hasNetwork);
    });

    // The host's UDP beacons are broadcast frames, which Android drops without
    // a MulticastLock. The lock is ref-counted, so holding it here is safe even
    // while the visualizer holds its own reference.
    if (!_discovering) {
      _discovering = true;
      NetworkLockService.acquire();
    }
    await _groupController.startDiscovery();
  }

  /// Whether nearby shows can be found from here. Any IPv4 used to count,
  /// cellular included, so an iPhone with Wi-Fi on but no network sat on
  /// "searching" forever with no hint (owner report, 2026-12-12). An iPhone
  /// has no Wi-Fi Aware: without a shared network it finds nothing, so with
  /// `app_conn_guidance_enabled` it needs a real Wi-Fi/LAN (issue-110).
  Future<bool> _hasUsableNetwork() async {
    if (Platform.isIOS && AppHealthDiagnostics.instance.connGuidanceEnabled) {
      return ConnectivityChecker.hasWifiNetwork();
    }
    return ConnectivityChecker.hasLocalNetwork();
  }

  /// issue-110: with guidance on, tapping "can't see other phones" says the
  /// one thing to do — on Android one tap turns the radio on.
  Future<void> _showNoNetworkHelp() async {
    final radio = await ConnectivityChecker.wifiRadioOn();
    if (!mounted) return;
    final fix = planConnection(
      ConnectionProbe(
        isIos: Platform.isIOS,
        onLan: false,
        wifiRadioOn: radio,
        // Discovery is already running every channel; if Wi-Fi Aware could
        // see anyone the card would not be in this state.
      ),
    ).fix;
    await showConnectionFixDialog(context, fix);
  }

  Future<void> _refreshDiscovery({required bool fullNan}) async {
    if (!mounted) return;
    final granted = await PermissionsService.hasNanBle;
    if (!mounted) return;
    _nearby.setPermissionGranted(granted);

    final hasNetwork = await _hasUsableNetwork();
    if (!mounted) return;
    setState(() {
      _lastHasNetwork = hasNetwork;
      _nearby.setHasNetwork(hasNetwork);
    });

    if (fullNan) {
      _rescanSchedule.markNanResubscribed(AppHealthDiagnostics.instance.nowMs);
    }
    await _groupController.refreshDiscovery(resubscribeNan: fullNan);
  }

  /// Adaptive retry loop: runs while Home is the visible route and pauses
  /// active polling once at least one room is visible, rescheduling itself so
  /// discovery resumes automatically if the room later disappears.
  void _autoRescan() {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    if (_nearby.rooms.isNotEmpty) {
      _scheduleRescan();
      return;
    }
    final diag = AppHealthDiagnostics.instance;
    final nowMs = diag.nowMs;
    if (!_lastHasNetwork &&
        diag.radioBreaker.isOpen('nan', nowMs) &&
        diag.radioBreaker.isOpen('ble', nowMs)) {
      _scheduleRescan();
      return;
    }
    final fullNan = _rescanSchedule.shouldFullNanResubscribe(nowMs);
    unawaited(_refreshDiscovery(fullNan: fullNan));
    _scheduleRescan();
  }

  void _stopDiscovery() {
    _rescanTimer?.cancel();
    _rescanTimer = null;
    _rescanSchedule.reset();
    if (!_discovering) return;
    _discovering = false;
    unawaited(_groupController.stop());
    NetworkLockService.release();
    _nearby.reset();
  }

  /// Push a screen out of the card keyed [from], then resume discovery —
  /// several of the destinations stop it.
  Future<void> _push(Widget screen, {required Object from}) async {
    await Navigator.push(
      context,
      appRoute(screen, from: _cardKeys[from]?.currentContext),
    );
    if (mounted) await _resumeDiscoveryIfGranted();
  }

  // ── Taps ──────────────────────────────────────────────────────────────────

  void _onStart() {
    Analytics.capture('start_tapped');
    _push(const SetupScreen(), from: 'start');
  }

  Future<void> _onNearby() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    switch (_nearby.state) {
      case NearbyState.noNetwork
          when AppHealthDiagnostics.instance.connGuidanceEnabled:
        await _showNoNetworkHelp();
        return;
      case NearbyState.searching:
      case NearbyState.noNetwork:
        if (!AppHealthDiagnostics.instance.fastDiscoveryEnabled) return;
        final diagNow = AppHealthDiagnostics.instance.nowMs;
        if (diagNow - _lastManualRefreshMs < 1000) return;
        _lastManualRefreshMs = diagNow;
        _rescanSchedule.start(diagNow);
        unawaited(_refreshDiscovery(fullNan: true));
        _scheduleRescan();
        return;
      case NearbyState.permissionNeeded:
      case NearbyState.one:
      case NearbyState.many:
        break;
    }

    if (!_nearby.acceptTap(nowMs: now)) return;

    switch (_nearby.state) {
      case NearbyState.permissionNeeded:
        Analytics.capture('join_group_tapped');
        final granted = await PermissionsService.ensureNanBle();
        if (!mounted) return;
        _nearby.setPermissionGranted(granted);
        if (granted) {
          await _startDiscovery();
        } else if (await PermissionsService.isNanBlePermanentlyDenied &&
            mounted) {
          final l10n = AppLocalizations.of(context);
          final open = await CrowdConfirm.show(
            context,
            title: l10n.permissionNearbyTitle,
            body: l10n.permissionNearbyBody,
            confirmLabel: l10n.actionOpenSettings,
            cancelLabel: l10n.actionCancel,
          );
          if (open) await PermissionsService.openSettings();
        }
      case NearbyState.one when _nearby.canJoinDirectly(nowMs: now):
        Analytics.capture('join_group_tapped');
        await _push(
          EventInfoScreen(room: _nearby.rooms.single),
          from: 'nearby',
        );
      case NearbyState.many:
        Analytics.capture('join_group_tapped');
        await _push(NearbyPage(rooms: _nearby.rooms), from: 'nearby');
      case NearbyState.one:
      case NearbyState.searching:
      case NearbyState.noNetwork:
        return;
    }
  }

  Future<void> _joinByCode(
    String code, {
    DiscoveredRoom? matchedRoom,
  }) async {
    final wanted = normalizeJoinCode(code);
    if (!isValidJoinCode(wanted)) return;
    if (!await PermissionsService.hasNanBle) {
      await PermissionsService.ensureNanBle();
    }
    if (!mounted) return;

    var match = matchedRoom;
    if (match == null) {
      for (final r in _nearby.rooms) {
        final id = r.roomId.toUpperCase();
        if (id == wanted || id == 'ROOM_$wanted') {
          match = r;
          break;
        }
      }
    }
    await _push(
      match != null
          ? EventInfoScreen(room: match)
          : EventInfoScreen(directCode: wanted),
      from: 'code',
    );
  }

  Future<void> _onScanQr() async {
    if (!_nearby.acceptTap(nowMs: DateTime.now().millisecondsSinceEpoch)) {
      return;
    }
    final granted = await PermissionsService.ensureCamera();
    if (!mounted) return;
    if (!granted) {
      final l10n = AppLocalizations.of(context);
      if (await PermissionsService.isCameraPermanentlyDenied && mounted) {
        final open = await CrowdConfirm.show(
          context,
          title: l10n.permissionCameraTitle,
          body: l10n.permissionCameraBody,
          confirmLabel: l10n.actionOpenSettings,
          cancelLabel: l10n.actionCancel,
        );
        if (open) await PermissionsService.openSettings();
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.permissionCameraBody)),
        );
      }
      return;
    }

    final result = await Navigator.push<QrScanResult>(
      context,
      appRoute(const QRScannerScreen(), from: _cardKeys['qr']?.currentContext),
    );
    final code = result?.code.trim();
    if (code == null || code.isEmpty || !mounted) {
      if (mounted) await _resumeDiscoveryIfGranted();
      return;
    }

    if (!await PermissionsService.hasNanBle) {
      await PermissionsService.ensureNanBle();
    }
    if (!mounted) return;

    // A scanned/entered code is always a full code — fall back to the direct
    // code when discovery has not surfaced the room yet.
    final wanted = code.toUpperCase();
    DiscoveredRoom? match;
    for (final r in _nearby.rooms) {
      final id = r.roomId.toUpperCase();
      if (id == wanted || id == 'ROOM_$wanted') {
        match = r;
        break;
      }
    }
    final bleCreds = result!.hotspotSsid == null
        ? ref.read(groupRepositoryProvider).bleHotspotForRoom(wanted)
        : null;
    final hotspotSsid = result.hotspotSsid ?? bleCreds?.ssid;
    final hotspotPassphrase = result.hotspotPassphrase ?? bleCreds?.passphrase;
    await _push(
      match != null
          ? EventInfoScreen(
              room: match,
              isQrScan: result.isQrScan,
              hotspotSsid: hotspotSsid,
              hotspotPassphrase: hotspotPassphrase,
            )
          : EventInfoScreen(
              directCode: wanted,
              isQrScan: result.isQrScan,
              hotspotSsid: hotspotSsid,
              hotspotPassphrase: hotspotPassphrase,
            ),
      from: 'qr',
    );
  }

  Future<void> _openOption(HomePage page) async {
    await openHomePage(context, page, from: _cardKeys[page]?.currentContext);
    if (mounted) await _resumeDiscoveryIfGranted();
  }

  /// Instagram only: an external app launch opens the Instagram app when it
  /// is installed. Our own pages go through [openWebPage] instead.
  Future<void> _openExternal(String url) async {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  void _openEffectSetup(EffectStyle style) {
    Analytics.capture('effect_showcase_tapped');
    _push(SetupScreen(initialEffect: style), from: 'effects');
  }

  // ── Beta opt-in ───────────────────────────────────────────────────────────

  Future<void> _maybeShowBetaPrompt() async {
    if (!mounted) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('demo_prompt_done') ?? false) return;

    if (!mounted) return;
    final t = CrowdTokens.of(context);
    final accepted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: CrowdTokens.maxSheetWidth),
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r16),
        ),
      ),
      builder: (_) => const _DemoPromptSheet(),
    );
    await prefs.setBool('demo_prompt_done', true);

    if (accepted == true && mounted) {
      final p = ref.read(sharedPreferencesProvider);
      await p.setBool('analytics_opt_in', true);
      ref.read(analyticsOptInProvider.notifier).state = true;
      Analytics.setOptIn(true);
      Analytics.betaPromptAccepted();
      BetaTelemetryService.setOptIn(true);
      SupabaseService.setTelemetryOptIn(true);
      unawaited(CrashReporter.setOptIn(true));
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
        final guide = AppHealthDiagnostics.instance.connGuidanceEnabled;
        return (
          label: guide ? l10n.homeNearbyNoPhones : l10n.homeNearbyOffline,
          meta: guide ? l10n.homeNearbyHowTo : l10n.homeNearbyOfflineMeta,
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
    final lit = heroLitColor(
      resolveColors(ref.watch(appStateProvider).settings),
      t.heroBg,
    );

    final isIOS = Theme.of(context).platform == TargetPlatform.iOS;
    final scaler = media.textScaler;
    final grow = scaler.scale(100) / 100;
    final wordmarkBand = CrowdTokens.wordmarkBandFor(scaler);
    final sheetHeaderHeight = media.padding.top + wordmarkBand;
    final m = homeMetrics(
      screen: media.size,
      topInset: media.padding.top,
      navBarInset: media.viewPadding.bottom,
      textGrow: grow,
      horizontalInset: media.padding.horizontal,
      isIOS: isIOS,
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

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
          systemNavigationBarContrastEnforced: false,
          systemNavigationBarIconBrightness: t.isDark
              ? Brightness.light
              : Brightness.dark,
        ),
        child: Scaffold(
          backgroundColor: t.heroBg,
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: [
              // The backdrop (gradient now, looping video later) is one
              // full-screen layer behind everything: status bar, wordmark,
              // headline, and whatever the sheet uncovers as it moves.
              Positioned.fill(
                child: RepaintBoundary(child: HeroBackground(color: lit)),
              ),
              const Positioned.fill(child: CrowdGrain()),
              Positioned(
                left: media.padding.left,
                right: media.padding.right,
                top: 0,
                height: m.hero,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: m.contentWidth),
                    child: SizedBox.expand(
                      child: MediaQuery.removePadding(
                        context: context,
                        removeLeft: true,
                        removeRight: true,
                        removeTop: true,
                        child: Padding(
                          padding: EdgeInsets.only(
                            top: math.min(
                              media.padding.top + wordmarkBand,
                              math.max(0.0, m.hero - CrowdTokens.s32),
                            ),
                          ),
                          child: HomeHero(
                            headline: l10n.homeHeadline,
                            // The slogan's second line takes the phones' colour, unless
                            // it would drop under the 3:1 large text needs (Opulence:
                            // both colours are deep) — then it stays cream.
                            accent: contrastRatio(lit, t.heroBg) >= 3
                                ? lit
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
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
                                CrowdTokens.r16 * (1 - corner * corner),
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
                          final topPadding = to(CrowdTokens.gutter, e.topGap);
                          final bottomPadding = to(
                            CrowdTokens.gestureBottomReserve(
                              media.viewPadding.bottom,
                              isIOS: isIOS,
                            ),
                            e.bottomReserve,
                          );
                          // The secondary half of the sheet is under the
                          // fold at rest and has no business fading in with
                          // the first millimetre of the drag. Squared rather
                          // than a ramp with a start: it is invisible for the
                          // first third of the hand-off either way, and a
                          // fade with no threshold has nothing to pop at.
                          final reveal = p * p;
                          return Padding(
                            padding: EdgeInsets.only(
                              left: media.padding.left,
                              right: media.padding.right,
                            ),
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: m.contentWidth,
                                ),
                                child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  CrowdTokens.gutter,
                                  topPadding,
                                  CrowdTokens.gutter,
                                  bottomPadding,
                                ),
                                child: Column(
                              children: [
                                if (!SupabaseService.isInitialized)
                                  _MisbuildBanner(
                                    text: l10n.homeMisbuildNoBackend,
                                  ),
                                StartTile(
                                  key: _cardKey('start'),
                                  title: l10n.homeStartTitle,
                                  meta: l10n.homeStartSubtitle,
                                  height: to(m.start, e.start),
                                  onTap: _onStart,
                                ),
                                const SizedBox(height: homeGap),
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 2,
                                      child: NearbyTile(
                                        key: _cardKey('nearby'),
                                        label: nearby.label,
                                        meta: nearby.meta,
                                        found: nearby.found,
                                        height: m.row,
                                        // Tap either opens/joins discovered shows or
                                        // triggers an active rescan when searching
                                        // (disabled when kill switch is 0).
                                        // Not dimmed — see [CrowdTile].
                                        onTap:
                                            !AppHealthDiagnostics
                                                    .instance
                                                    .fastDiscoveryEnabled &&
                                                (_nearby.state ==
                                                        NearbyState.searching ||
                                                    _nearby.state ==
                                                        NearbyState.noNetwork)
                                            ? null
                                            : _onNearby,
                                      ),
                                    ),
                                    const SizedBox(width: homeGap),
                                    Expanded(
                                      flex: 1,
                                      child: QrTile(
                                        key: _cardKey('qr'),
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
                                IgnorePointer(
                                  ignoring: reveal < 0.05,
                                  child: Opacity(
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
                                                    color: t.tileFollow,
                                                    foreground: t.text,
                                                    onTap: () => unawaited(
                                                      _openExternal(
                                                        'https://www.instagram.com/crowdapp.live/',
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(
                                                    height: homeGap,
                                                  ),
                                                  HomeLinkTile(
                                                    icon: Icons.language_rounded,
                                                    label: l10n.homeTileWebsite,
                                                    height: m.option,
                                                    color: t.tileWebsite,
                                                    foreground: t.text,
                                                    onTap: () => unawaited(
                                                      openWebPage(
                                                        Uri.parse(
                                                          'https://crowdapp.live',
                                                        ),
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
                                                colors:
                                                    ColorSafety.toSafeGamutList(
                                                  resolveColors(
                                                    ref
                                                        .watch(appStateProvider)
                                                        .settings,
                                                  ),
                                                ),
                                                onSelected: _openEffectSetup,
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
                                                    Icons.graphic_eq_rounded,
                                                    l10n.homeTileAudio,
                                                    HomePage.audio,
                                                    t.tileAudio,
                                                  ),
                                                  (
                                                    Icons.flag_rounded,
                                                    l10n.homeTileFeedback,
                                                    HomePage.feedback,
                                                    t.tileFeedback,
                                                  ),
                                                  (
                                                    Icons.settings_rounded,
                                                    l10n.homeTileSettings,
                                                    HomePage.settings,
                                                    t.tileSettings,
                                                  ),
                                                ].indexed) ...[
                                              if (i > 0)
                                                const SizedBox(width: homeGap),
                                              Expanded(
                                                child: OptionTile(
                                                  key: _cardKey(page),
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
                                ),
                              ],
                            ),
                              ),
                            ),
                            ),
                          );
                        },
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
                    // Over a dark sheet the icons stay light all the way up.
                    final pale = progress > 0.55 && !t.isDark;
                    final style = SystemUiOverlayStyle(
                      statusBarColor: Colors.transparent,
                      statusBarIconBrightness: pale
                          ? Brightness.dark
                          : Brightness.light,
                      statusBarBrightness: pale
                          ? Brightness.light
                          : Brightness.dark,
                    );
                    return AnnotatedRegion<SystemUiOverlayStyle>(
                      value: style,
                      child: IgnorePointer(
                        child: Padding(
                          padding: EdgeInsets.only(
                            left: media.padding.left,
                            right: media.padding.right,
                          ),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: m.contentWidth,
                              ),
                              child: SizedBox.expand(
                                child: Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    CrowdTokens.gutter,
                                    media.padding.top + CrowdTokens.s8,
                                    CrowdTokens.gutter,
                                    0,
                                  ),
                                  child: Align(
                                    alignment: Alignment.topLeft,
                                    child: Text.rich(
                                      TextSpan(
                                        style: CrowdTokens.wordmark.copyWith(
                                          color: Color.lerp(
                                            t.onHero,
                                            t.text,
                                            progress,
                                          )!,
                                        ),
                                        children: [
                                          const TextSpan(text: 'Crowd'),
                                          TextSpan(
                                            text: '.',
                                            style: TextStyle(
                                              color: t.accentStart,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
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
  double contentWidth,
  ({
    double start,
    double row,
    double option,
    double beta,
    double topGap,
    double sectionGap,
    double bottomReserve,
    bool fills,
  })
  expanded,
})
homeMetrics({
  required Size screen,
  required double topInset,
  required double navBarInset,
  required double textGrow,
  double horizontalInset = 0,
  bool isIOS = false,
}) {
  // Width, gutters and the two gaps define one square grid unit.
  // Cap width at [CrowdTokens.maxContentWidth] so unfolded foldables and
  // tablets keep balanced phone proportions, and also bound row by window
  // height so wide/short windows (tablet landscape, split-screen) never push
  // the primary cards off the bottom edge.
  final usableWidth = math.max(240.0, screen.width - horizontalInset);
  final cappedWidth = math.min(usableWidth, CrowdTokens.maxContentWidth);
  final rowByWidth = (cappedWidth - 2 * CrowdTokens.gutter - 2 * homeGap) / 3;
  // Keep the same visible gap under the primary row as the gap between cards.
  // Android's gesture pill starts one 4 pt step inside the reported navigation
  // inset, so reserving the rest produces an 8 pt optical gap. A phone that
  // reports no inset keeps that same gap to the screen edge.
  final reserve = CrowdTokens.gestureBottomReserve(navBarInset, isIOS: isIOS);
  final isShort = screen.height < CrowdTokens.shortViewportHeight;
  final minHero = isShort ? 96.0 : 220.0;
  final row = usableWidth > CrowdTokens.maxContentWidth
      ? math.min(
          rowByWidth,
          math.max(
            92.0,
            (screen.height -
                    minHero -
                    CrowdTokens.gutter -
                    2 * homeGap -
                    reserve) /
                3,
          ),
        )
      : rowByWidth;
  final contentWidth = 3 * row + 2 * homeGap + 2 * CrowdTokens.gutter;
  // Two secondary rows and the gap between them: the primary card is the largest
  // thing on the sheet without being a block of empty fill, and its height is a
  // multiple of the row under it rather than an arbitrary number.
  //
  // This is the card at rest; `expanded.start` is the same card at the top of
  // the scroll.
  final start = 2 * row + homeGap;
  // The sheet at rest: its top inset down to the bottom of the primary row.
  final primary = CrowdTokens.gutter + start + homeGap + row;
  // Whatever the cards do not take goes to the hero, never to the fold.
  // On 21:9 tall displays cap hero at 42% of viewport height so primary cards
  // remain in comfortable thumb reach.
  final naturalHero = math.max(minHero, screen.height - (primary + reserve));
  final isTallDisplay = screen.height / math.max(1.0, screen.width) >= 2.25;
  final hero = isTallDisplay
      ? math.min(naturalHero, screen.height * 0.42)
      : naturalHero;
  final fold = math.max(CrowdTokens.s4, screen.height - hero - primary);

  // ── The sheet once it has risen to the top ──────────────────────────────
  //
  // Up there the sheet is the whole screen under the wordmark row, and the
  // slack goes into the breathing room under the wordmark row so CROWD. never
  // overlaps the top card.
  final wordmarkBand = CrowdTokens.s8 + 52.0 * textGrow;
  final window = screen.height - topInset - wordmarkBand;
  final showcase = 2 * row + homeGap;
  final rawSlack =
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

  double expTopGap = CrowdTokens.gutter;
  double expSection = expSectionGap;
  double expReserve = reserve;

  if (rawSlack >= 0) {
    // When there is surplus space under the wordmark, top gap gets subtle
    // breathing room (capped so it never creates an oversized void), while the
    // remaining slack distributes into the section seam above the showcase.
    final extraTop = math.min(CrowdTokens.s8, rawSlack * 0.25);
    expTopGap = CrowdTokens.gutter + extraTop;
    expSection = expSectionGap + (rawSlack - extraTop);
  } else {
    final deficit = -rawSlack;
    // Absorb first from topGap down to homeGap (6 pt, matching card gaps)
    final topTake = math.min(deficit, CrowdTokens.gutter - homeGap);
    expTopGap = CrowdTokens.gutter - topTake;
    // Absorb remaining deficit from bottom reserve down to homeGap (6 pt)
    final remaining = deficit - topTake;
    final reserveTake = math.min(remaining, math.max(0.0, reserve - homeGap));
    expReserve = reserve - reserveTake;
  }

  // On standard modern phones, absorption brings the column to exactly the
  // window height so maxScrollExtent == snap and the expanded sheet locks
  // without loose floating scroll. On very short screens or large text scales,
  // copy outgrows the window and the sheet scrolls past it.
  final fills =
      (rawSlack >= 0) ||
      (window >=
          (expTopGap +
              start +
              homeGap +
              row +
              expSection +
              showcase +
              homeGap +
              row +
              expReserve -
              0.01));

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
    contentWidth: contentWidth,
    expanded: (
      start: start,
      row: row,
      // The lower row is three grid units, like every row above it: the sheet
      // reads as one 3-wide grid with the showcase as its 2x2 block.
      option: row,
      beta: row,
      topGap: expTopGap,
      sectionGap: expSection,
      bottomReserve: expReserve,
      fills: fills,
    ),
  );
}

/// Distance between two cards on Home. Tighter than [CrowdTokens.gap], which
/// the setup and group screens keep: Home's grid reads as one block.
const double homeGap = 6;

/// The gap between the primary row and the carousel matches all other gaps on Home.
const double expSectionGap = homeGap;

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
    final onErrorInk = t.isDark ? t.bg : t.onAccentStart;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: CrowdTokens.s12),
      padding: const EdgeInsets.symmetric(
        horizontal: CrowdTokens.s12,
        vertical: CrowdTokens.s8,
      ),
      decoration: BoxDecoration(
        color: t.error,
        borderRadius: BorderRadius.circular(CrowdTokens.r8),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: CrowdTokens.tileMeta.copyWith(color: onErrorInk),
      ),
    );
  }
}

// ── Beta opt-in prompt ────────────────────────────────────────────────────────

/// The one-time beta ask on first launch, in the app's own sheet.
///
/// Same surface and buttons as [CrowdConfirm], and the same plain-words copy
/// the Settings page's beta switch uses (2026-09-29) — it used to be the old
/// "Join the Beta Programme" box on a fixed white fill, which in dark mode was
/// the one light slab on a dark screen, and it spoke a different language from
/// the switch it turns on. Pops `true` only on the confirm button.
class _DemoPromptSheet extends StatelessWidget {
  const _DemoPromptSheet();

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(CrowdTokens.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.betaConfirmEnableTitle,
              style: CrowdTokens.tileTitle.copyWith(color: t.text),
            ),
            const SizedBox(height: CrowdTokens.s12),
            Text(
              l10n.betaConfirmEnableBody,
              style: CrowdTokens.body.copyWith(color: t.textMuted),
            ),
            const SizedBox(height: CrowdTokens.s16),
            _BetaPoint(
              icon: Icons.bug_report_rounded,
              text: l10n.betaPointFix,
            ),
            _BetaPoint(
              icon: Icons.graphic_eq_rounded,
              text: l10n.betaPointData,
            ),
            _BetaPoint(
              icon: Icons.lock_rounded,
              text: l10n.betaPointPrivate,
            ),
            _BetaPoint(
              icon: Icons.toggle_off_rounded,
              text: l10n.betaPointOff,
            ),
            const SizedBox(height: CrowdTokens.s24),
            Row(
              children: [
                Expanded(
                  child: SubpageButton(
                    label: l10n.betaSkip,
                    fillColor: t.optionCard,
                    onFillColor: t.text,
                    onTap: () => Navigator.pop(context, false),
                  ),
                ),
                const SizedBox(width: CrowdTokens.s12),
                // Equal halves: at 1:2 the skip label ("Omitir por ahora",
                // "Preskoči za zdaj") wrapped into a clipped "Omitir por ah…".
                Expanded(
                  child: SubpageButton(
                    label: l10n.betaConfirmEnableCta,
                    fillColor: t.accentStart,
                    onFillColor: t.onAccentStart,
                    onTap: () => Navigator.pop(context, true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BetaPoint extends StatelessWidget {
  const _BetaPoint({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: CrowdTokens.s4),
      child: Row(
        children: [
          Icon(icon, size: 20, color: t.text),
          const SizedBox(width: CrowdTokens.s12),
          Expanded(
            child: Text(text, style: CrowdTokens.body.copyWith(color: t.text)),
          ),
        ],
      ),
    );
  }
}
