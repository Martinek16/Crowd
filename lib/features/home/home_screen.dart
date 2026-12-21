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
import '../../common/crowd_confirm.dart';
import '../../common/crowd_tokens.dart';
import '../../common/platform_system_ui.dart';
import '../../common/models.dart';
import '../../core/analytics.dart';
import '../../core/app_health_diagnostics.dart';
import '../../core/local_notifications_service.dart';
import '../../core/app_info.dart';
import '../../core/consent_record.dart';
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
import '../group_mode/pre_join_sheet.dart';
import '../group_mode/qr_scanner_screen.dart';
import '../group_mode/recent_rooms.dart';
import '../settings/setup_screen.dart';
import '../startup/startup_screen.dart';
import 'home_nearby_controller.dart';
import 'widgets/hero_background.dart';
import 'widgets/home_hero.dart';
import 'widgets/home_icons.dart';
import 'widgets/home_pages.dart';
import 'widgets/home_palette.dart';
import 'widgets/home_tiles.dart';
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
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const _scrollCueKey = 'home_scroll_cue_done';
  final _nearby = HomeNearbyController();
  final _scrollController = ScrollController();
  late final AnimationController _cueController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );
  late final Animation<double> _cueOffset = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 0.0, end: -10.0)
          .chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 42,
    ),
    TweenSequenceItem(
      tween: Tween(begin: -10.0, end: 0.0)
          .chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 58,
    ),
  ]).animate(_cueController);
  late final GroupController _groupController;
  bool _discovering = false;
  bool _lastHasNetwork = true;

  /// Adaptive rescan cadence: bursts every 4 s for 32 s, then every 12 s
  /// (or 20 s when `net_fast_discovery_enabled` is 0). Only fires full NAN
  /// resubscribe every 16 s while keeping UDP/BLE polls responsive.
  final _rescanSchedule = DiscoveryRescanSchedule();

  Timer? _rescanTimer;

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

      // One-time subtle -10 px spring breath so the user subconsciously notices
      // the 3x3 grid below without any instructional text.
      if (!(prePrefs.getBool(_scrollCueKey) ?? false) &&
          !MediaQuery.disableAnimationsOf(context)) {
        await prePrefs.setBool(_scrollCueKey, true);
        unawaited(
          Future<void>.delayed(const Duration(milliseconds: 450), () {
            if (mounted &&
                _scrollController.hasClients &&
                _scrollController.offset <= 1.0) {
              unawaited(_cueController.forward(from: 0.0));
            }
          }),
        );
      }

      // Background profiling and remote config refresh (non-blocking)
      StartupCoordinator.runBackgroundTasks();

      // Schedule local daily 19:00 reminder in the active locale (zero-Firebase).
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        unawaited(
          LocalNotificationsService.instance.scheduleDailyReminders(
            ReminderCopy(
              title: l10n.notifReminderTitle,
              bodies: [
                l10n.notifReminderBody1,
                l10n.notifReminderBody2,
                l10n.notifReminderBody3,
              ],
              channelName: l10n.notifChannelName,
              channelDescription: l10n.notifChannelDesc,
            ),
            requestPermissionIfNeeded: true,
          ),
        );
      }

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
    _cueController.dispose();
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
        // Calm idle state: automatic discovery runs while Home is visible;
        // no manual refresh tap needed.
        return;
      case NearbyState.permissionNeeded:
      case NearbyState.rejoin:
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
      case NearbyState.rejoin:
        final room = _nearby.rejoinRoom;
        if (room == null) return;
        Analytics.capture('join_group_tapped');
        await _push(EventInfoScreen(room: room), from: 'nearby');
      case NearbyState.one when _nearby.canJoinDirectly(nowMs: now):
        Analytics.capture('join_group_tapped');
        final room = _nearby.rooms.single;
        if (!mounted) return;
        final confirmed = await PreJoinSheet.show(context, room: room);
        if (!confirmed || !mounted) return;
        await _push(EventInfoScreen(room: room), from: 'nearby');
      case NearbyState.many:
        Analytics.capture('join_group_tapped');
        await _push(NearbyPage(rooms: _nearby.rooms), from: 'nearby');
      case NearbyState.one:
      case NearbyState.searching:
      case NearbyState.noNetwork:
        return;
    }
  }

  Future<void> _joinByCode(String code, {DiscoveredRoom? matchedRoom}) async {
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.permissionCameraBody)));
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
    final confirmed = await PreJoinSheet.show(
      context,
      room: match,
      fallbackName: wanted,
    );
    if (!confirmed || !mounted) {
      if (mounted) await _resumeDiscoveryIfGranted();
      return;
    }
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
      await ConsentRecord.record(
        p,
        granted: true,
        appVersion: '${AppInfo.version}+${AppInfo.buildNumber}',
        nowUtc: DateTime.now().toUtc(),
      );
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

  ({String label, String meta}) _nearbyCopy(AppLocalizations l10n) {
    switch (_nearby.state) {
      case NearbyState.permissionNeeded:
        return (label: l10n.homeNearbyFind, meta: l10n.homeNearbyFindMeta);
      case NearbyState.noNetwork:
        final guide = AppHealthDiagnostics.instance.connGuidanceEnabled;
        return (
          label: guide ? l10n.homeNearbyNoPhones : l10n.homeNearbyOffline,
          meta: guide ? l10n.homeNearbyHowTo : l10n.homeNearbyOfflineMeta,
        );
      case NearbyState.searching:
        return (label: l10n.homeNearbyNone, meta: l10n.homeNearbyNoneCalm);
      case NearbyState.rejoin:
        final room = _nearby.rejoinRoom!;
        return (
          label: l10n.homeNearbyRejoin(room.name),
          meta: l10n.homeNearbyRejoinMeta,
        );
      case NearbyState.one:
        final room = _nearby.rooms.single;
        final phones = l10n.groupPhonesJoined(
          HomeNearbyController.phonesIn(room),
        );
        return (label: room.name, meta: phones);
      case NearbyState.many:
        return (
          label: l10n.homeNearbyManyCount(_nearby.rooms.length),
          meta: l10n.homeNearbyChoose,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final media = MediaQuery.of(context);

    final groupState = ref.watch(groupControllerProvider);
    _nearby.setLastJoinedRoomId(RecentRooms.lastJoinedCode);
    _nearby.updateRooms(
      groupState.discoveredRooms,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    final nearby = _nearbyCopy(l10n);
    final settings = ref.watch(appStateProvider.select((s) => s.settings));
    final palette = HomePalette.of(
      resolveUiColors(settings),
      accentOverride: curatedPaletteSpecs[settings.palette]?.uiAccentStart,
    );

    final grow = media.textScaler.scale(100) / 100;
    final m = homeMetrics(
      screen: media.size,
      topInset: media.padding.top,
      navBarInset: media.viewPadding.bottom,
      textGrow: grow,
      horizontalInset: media.padding.horizontal,
    );
    final band = media.padding.top + homeWordmarkBand(grow);

    /// 0 at rest, 1 with the sheet pulled up. Reduce motion gets the two
    /// states and nothing between.
    double progress() {
      if (!_scrollController.hasClients || m.hero <= 0) return 0;
      final p = (_scrollController.offset / m.hero).clamp(0.0, 1.0);
      return media.disableAnimations ? (p >= 0.5 ? 1.0 : 0.0) : p;
    }

    /// Home's one column: centred, capped, inset from the display cutouts.
    Widget column(Widget child) => Padding(
      padding: EdgeInsets.only(
        left: media.padding.left,
        right: media.padding.right,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: m.contentWidth),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: homeSidePad),
            child: child,
          ),
        ),
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: platformOverlayStyle(iconBrightness: Brightness.light),
      child: Scaffold(
        backgroundColor: palette.bg,
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _scrollController,
                  builder: (context, _) => HeroBackground(
                    color: palette.bg,
                    heroHeight: m.hero,
                    topInset: media.padding.top,
                    progress: progress(),
                    // As far as the Start card has travelled.
                    offset: progress() * (m.hero - band - m.expanded.topGap),
                  ),
                ),
              ),
            ),
            CustomScrollView(
              controller: _scrollController,
              // The outer bounds are rigid: dragging past the final cards must
              // not stretch the sheet.
              physics: HomeSnapPhysics(
                snap: m.hero,
                parent: const ClampingScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: m.hero,
                    child: AnimatedBuilder(
                      animation: _scrollController,
                      builder: (context, child) => Opacity(
                        opacity: (1 - progress() * 2.6).clamp(0.0, 1.0),
                        child: child,
                      ),
                      child: column(
                        Padding(
                          padding: EdgeInsets.only(
                            top: math.min(
                              band,
                              math.max(0.0, m.hero - CrowdTokens.s32),
                            ),
                            bottom: CrowdTokens.s16,
                          ),
                          child: HomeHero(headline: l10n.homeHeadline),
                        ),
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: AnimatedBuilder(
                    animation: _scrollController,
                    builder: (context, _) => column(
                      _cards(l10n, m, palette, nearby, band, progress()),
                    ),
                  ),
                ),
              ],
            ),
            // The sheet may only be opened from the cards: the scroll view
            // fills the screen, so without this guard a drag over the hero
            // also moves it. Shrinks away as the cards rise.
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
                  return Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      key: const ValueKey('home-hero-scroll-guard'),
                      width: double.infinity,
                      height: math.max(0.0, m.hero - offset),
                      child: const AbsorbPointer(),
                    ),
                  );
                },
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: media.padding.top + CrowdTokens.s4,
              child: IgnorePointer(
                child: column(
                  Align(
                    alignment: Alignment.topLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text.rich(
                        TextSpan(
                          style: CrowdTokens.wordmark.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -2.5,
                            color: HomePalette.ink,
                          ),
                          children: [
                            const TextSpan(text: 'Crowd'),
                            TextSpan(
                              text: '.',
                              style: TextStyle(color: palette.start),
                            ),
                          ],
                        ),
                        maxLines: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The cards at [p] between rest and expanded.
  Widget _cards(
    AppLocalizations l10n,
    HomeMetrics m,
    HomePalette palette,
    ({String label, String meta}) nearby,
    double band,
    double p,
  ) {
    final e = m.expanded;
    // One third of the column, so the 1-cell and 2-cell cards of every row
    // share their edges.
    final cell = (m.contentWidth - 2 * homeSidePad - 2 * homeGap) / 3;
    double to(double rest, double open) => rest + (open - rest) * p;
    final row = to(m.row, e.row);
    // Invisible for the first third of the drag, with no threshold to pop at.
    final reveal = p * p;
    final nearbyIdle =
        _nearby.state == NearbyState.searching ||
        _nearby.state == NearbyState.noNetwork;

    OptionTile option(
      HomeToolIconKind icon,
      String label,
      VoidCallback onTap, {
      HomePage? page,
    }) => OptionTile(
      key: page == null ? null : _cardKey(page),
      palette: palette,
      icon: icon,
      label: label,
      height: e.option,
      onTap: onTap,
    );
    OptionTile pageCard(HomeToolIconKind icon, String label, HomePage page) =>
        option(icon, label, () => _openOption(page), page: page);

    final groupState = ref.watch(groupControllerProvider);
    final activeHost =
        groupState.hostingStartedAt != null &&
        (groupState.session?.isHost ?? false);
    final activeHostJoined = activeHost
        ? (groupState.memberCount - 1).clamp(0, 999)
        : 0;

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: MediaQuery.sizeOf(context).height),
      child: Padding(
        padding: EdgeInsets.only(
          top: (band + e.topGap) * p,
          bottom: to(m.bottomReserve, e.bottomReserve),
        ),
        child: Column(
          children: [
            StartTile(
              key: _cardKey('start'),
              palette: palette,
              title: activeHost
                  ? l10n.homeReturnToShow
                  : l10n.homeStartTitle,
              meta: activeHost
                  ? l10n.groupPhonesJoined(activeHostJoined)
                  : l10n.homeStartSubtitle,
              height: to(m.start, e.start),
              onTap: _onStart,
            ),
            const SizedBox(height: homeGap),
            Row(
              children: [
                Expanded(
                  child: NearbyTile(
                    key: _cardKey('nearby'),
                    palette: palette,
                    label: nearby.label,
                    meta: nearby.meta,
                    height: row,
                    onTap: nearbyIdle &&
                            !(_nearby.state == NearbyState.noNetwork &&
                                AppHealthDiagnostics.instance.connGuidanceEnabled)
                        ? null
                        : _onNearby,
                  ),
                ),
                const SizedBox(width: homeGap),
                SizedBox(
                  width: cell,
                  child: QrTile(
                    key: _cardKey('qr'),
                    palette: palette,
                    label: l10n.qrScanTitle,
                    height: row,
                    onTap: _onScanQr,
                  ),
                ),
              ],
            ),
            // At rest this is the fold: whatever the screen has left, so no
            // secondary card peeks out under the primary row. A subtle 28×3 px
            // matte pill hints at the drawer below and vanishes on scroll.
            AnimatedBuilder(
              animation: _cueOffset,
              builder: (context, child) => Transform.translate(
                offset: Offset(0, _cueOffset.value),
                child: child,
              ),
              child: SizedBox(
                height: to(m.fold, e.sectionGap),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(top: CrowdTokens.s12),
                    child: Opacity(
                      opacity: (1.0 - reveal * 4.0).clamp(0.0, 1.0),
                      child: Container(
                        width: 28,
                        height: 3,
                        decoration: BoxDecoration(
                          color: HomePalette.ink.withValues(alpha: 0.24),
                          borderRadius: BorderRadius.circular(1.5),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IgnorePointer(
              ignoring: reveal < 0.05,
              child: Opacity(
                opacity: reveal,
                child: Column(
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: cell,
                          child: Column(
                            children: [
                              option(
                                HomeToolIconKind.follow,
                                l10n.homeTileFollow,
                                () => unawaited(
                                  _openExternal(
                                    'https://www.instagram.com/crowdapp.live/',
                                  ),
                                ),
                              ),
                              const SizedBox(height: homeGap),
                              option(
                                HomeToolIconKind.website,
                                l10n.homeTileWebsite,
                                () => unawaited(
                                  openWebPage(
                                    Uri.parse('https://crowdapp.live'),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: homeGap),
                        Expanded(
                          child: HomeEventCarousel(
                            palette: palette,
                            height: 2 * e.option + homeGap,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: homeGap),
                    Row(
                      children: [
                        Expanded(
                          child: pageCard(
                            HomeToolIconKind.audio,
                            l10n.homeTileAudio,
                            HomePage.audio,
                          ),
                        ),
                        const SizedBox(width: homeGap),
                        Expanded(
                          child: pageCard(
                            HomeToolIconKind.feedback,
                            l10n.homeTileFeedback,
                            HomePage.feedback,
                          ),
                        ),
                        const SizedBox(width: homeGap),
                        Expanded(
                          child: pageCard(
                            HomeToolIconKind.settings,
                            l10n.homeTileSettings,
                            HomePage.settings,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Home's vertical layout, derived purely from the window geometry.
///
/// One square unit `row`: a third of the column. At rest Start is two units and
/// a gap, the nearby/QR row one, and the hero takes whatever is left, so the
/// three primary cards are the last thing on screen. Expanded, every card fits
/// above [CrowdTokens.smartBottomPadding] with the wordmark still on top: Start
/// gives up the height that is missing, down to a 56 dp bar on short phones.
///
/// [navBarInset] is `viewPadding.bottom`, not `padding.bottom`: Home sets
/// `resizeToAvoidBottomInset: false`, so `padding` collapses to zero while a
/// keyboard is up.
typedef HomeMetrics = ({
  double hero,
  double start,
  double row,
  double option,
  double fold,
  double contentWidth,
  double bottomReserve,
  ({
    double start,
    double row,
    double option,
    double topGap,
    double sectionGap,
    double bottomReserve,
    bool fills,
    bool compactStart,
  })
  expanded,
});

/// Height of the pinned wordmark row under the status bar.
double homeWordmarkBand(double textGrow) => CrowdTokens.s4 + 52.0 * textGrow;

HomeMetrics homeMetrics({
  required Size screen,
  required double topInset,
  required double navBarInset,
  required double textGrow,
  double horizontalInset = 0,
}) {
  final usableWidth = math.max(240.0, screen.width - horizontalInset);
  final cappedWidth = math.min(usableWidth, CrowdTokens.maxContentWidth);
  final rowByWidth = (cappedWidth - 2 * homeSidePad - 2 * homeGap) / 3.0;
  final bottomReserve = CrowdTokens.smartBottomPadding(navBarInset);
  final isShort = screen.height < CrowdTokens.shortViewportHeight;
  final minHero = isShort ? 96.0 : 180.0;

  final row = usableWidth > CrowdTokens.maxContentWidth
      ? math.min(
          rowByWidth,
          math.max(
            92.0,
            (screen.height - minHero - 2 * homeGap - bottomReserve) / 3.0,
          ),
        )
      : rowByWidth;
  final contentWidth = 3 * row + 2 * homeGap + 2 * homeSidePad;

  // ── Expanded state (pulled up) ────────────────────────────────────────────
  const double expTopGap = homeGap;
  final window = screen.height - topInset - homeWordmarkBand(textGrow);
  final availForGrid = math.max(0.0, window - expTopGap - bottomReserve);

  // Everything under Start: nearby/QR, the 2x2 block, the bottom row.
  final naturalLower = 4 * row + 4 * homeGap;
  final maxStart = 2 * row + homeGap;
  double expRow = row;
  double expStart;
  double expSection = expSectionGap;
  bool compactStart = false;

  if (availForGrid - naturalLower >= 56.0) {
    final roomForStart = availForGrid - naturalLower;
    expStart = roomForStart.clamp(56.0, maxStart);
    compactStart = expStart <= homeStartBarMax;
    // If a very tall display still has leftover slack above `maxStart`, put it
    // cleanly into the section seam rather than creating a void under `Crowd.`.
    final leftover = roomForStart - expStart;
    if (leftover > 0) {
      expSection = expSectionGap + leftover;
    }
  } else {
    // Very short screen (e.g. 360x640 with 48 dp 3-button nav): use the 56 px
    // compact Start bar and slightly trim the square row height so ALL 4 rows
    // still fit 100% on screen with zero clipping.
    compactStart = true;
    expStart = 56.0;
    expRow = math.max(72.0, (availForGrid - expStart - 4 * homeGap) / 4.0);
  }

  final start = maxStart;

  // Resting primary block: Start + G + Nearby/QR.
  final primary = start + homeGap + row;
  final naturalHero = math.max(
    minHero,
    screen.height - (primary + bottomReserve),
  );
  final isTallDisplay = screen.height / math.max(1.0, screen.width) >= 2.25;
  final hero = isTallDisplay
      ? math.min(naturalHero, screen.height * 0.54)
      : naturalHero;
  // Below the primary row at rest: ensure nothing from the 3x3 grid peeks out.
  final fold = math.max(homeGap, screen.height - hero - primary);

  final totalExpanded =
      expTopGap +
      expStart +
      homeGap +
      expRow +
      expSection +
      (2 * expRow + homeGap) +
      homeGap +
      expRow +
      bottomReserve;
  final fills = window >= totalExpanded - 0.5;

  return (
    hero: hero,
    start: start,
    row: row,
    option: row,
    fold: fold,
    contentWidth: contentWidth,
    bottomReserve: bottomReserve,
    expanded: (
      start: expStart,
      row: expRow,
      option: expRow,
      topGap: expTopGap,
      sectionGap: expSection,
      bottomReserve: bottomReserve,
      fills: fills,
      compactStart: compactStart,
    ),
  );
}

/// Outer horizontal inset of Home's 3-column grid.
const double homeSidePad = CrowdTokens.gutter;

/// Distance between two cards on Home, tighter than [CrowdTokens.gap]: the
/// grid reads as one block.
const double homeGap = 6.0;

/// Gap between the primary row and the 3x3 expanded grid.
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
            _BetaPoint(icon: Icons.bug_report_rounded, text: l10n.betaPointFix),
            _BetaPoint(
              icon: Icons.graphic_eq_rounded,
              text: l10n.betaPointData,
            ),
            _BetaPoint(icon: Icons.lock_rounded, text: l10n.betaPointPrivate),
            _BetaPoint(icon: Icons.toggle_off_rounded, text: l10n.betaPointOff),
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
