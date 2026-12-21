import 'dart:async';
import 'dart:math';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../../app/di.dart';
import '../../common/app_router.dart';
import '../../common/custom_palette_guardrails.dart';
import '../../common/crowd_avatar.dart';
import '../../common/crowd_button.dart';
import '../../common/crowd_confirm.dart';
import '../../common/crowd_sheet.dart';
import '../../common/crowd_tokens.dart';
import '../../common/show_card.dart';
import '../../common/models.dart';
import '../../core/analytics.dart';
import '../../core/app_health_diagnostics.dart';
import '../../core/connectivity_checker.dart';
import '../../core/crash_reporter.dart';
import '../../core/device/device_avatar.dart';
import '../../core/permissions_service.dart';
import '../group_mode/connection_plan.dart';
import '../group_mode/connection_prompts.dart';
import '../group_mode/group_controller.dart';
import '../group_mode/group_repository.dart';
import '../group_mode/group_session.dart';
import '../group_mode/group_state.dart';
import '../group_mode/join_code.dart';
export '../group_mode/join_code.dart' show joinCodeAlphabet;
import '../home/widgets/home_pages.dart';
import '../home/widgets/home_tiles.dart';
import '../visualizer/visualizer_screen.dart';
import 'setup_cards.dart';

export '../group_mode/connection_plan.dart' show LinkTier;

/// Everything the host decides before the show starts, on one page.
///
/// This used to be two screens — Setup (effect, palette, a group toggle) and
/// Group Setup behind a "Configure" row (name, capacity, PIN). Splitting them
/// meant the second screen had its own Done button that restarted hosting and
/// wrote a *different* session object than the one Setup then handed to the
/// visualizer, so an edited name or PIN could be lost on the way into the show.
/// One page, one session object, one button: the config is built from the live
/// fields at the moment Start is pressed.
///
/// Hosting starts the moment the group toggle goes on, so guests can find the
/// room while the host is still choosing colours. Later edits do not restart the
/// beacon per keystroke — [_configDirty] remembers that they happened and Start
/// re-hosts once with the final config.
String? resolveHostErrorText({
  required String? controllerError,
  required String? networkWarningKey,
  required AppLocalizations l10n,
}) {
  if (controllerError != null && controllerError.isNotEmpty) {
    return controllerError;
  }
  return switch (networkWarningKey) {
    'eventErrNanWifiOff' => l10n.eventErrNanWifiOff,
    'eventErrHotspotUnavailable' => l10n.eventErrHotspotUnavailable,
    _ => null,
  };
}

class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key, this.initialEffect});

  /// Optional effect pre-selected when opened from Home's effect showcase.
  /// Kept pending locally until tapped or Start is pressed so backing out never
  /// silently mutates persisted settings.
  final EffectStyle? initialEffect;

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

/// The most phones one host can carry.
///
/// A technical ceiling, not a setting: Wi-Fi Aware and the UDP fan-out both
/// stop being reliable past this, and the host UI no longer offers a stepper —
/// a number the host could lower only made their own show smaller. A guest who
/// arrives at the ceiling is rejected with `eventErrFull`; `GroupRepository`
/// enforces it, this only declares it.
const int hostMaxGuests = 25;

/// The ceiling the Celebration easter egg unlocks. The egg has no UI of its
/// own any more — this is the one thing it still changes.
const int celebrationMaxGuests = 50;

/// How well this host can carry a room, from what it can see before any guest
/// arrives (owner, 2026-10-02: three honest tiers, each with its own ceiling).
///
/// - [excellent]: the phone is on Wi-Fi. Guests on the same network sync over
///   UDP broadcast, whose load does not grow with the room.
/// - [good]: no Wi-Fi, but Wi-Fi Aware is up and the NAN data path is enabled
///   (`nan_data_path_enabled`): a real link to the first few guests, messages
///   for the rest.
/// - [poor]: no Wi-Fi, Wi-Fi Aware messages only — 255-byte payloads at 5 Hz,
///   Android to Android, short range.
/// - [offline]: no Wi-Fi and no Wi-Fi Aware (radio off, or iOS without Wi-Fi):
///   no Android phone can reach this one.
///
/// `hasWifiNetwork` cannot tell a router from a phone hotspot, nor see AP
/// client isolation, so [excellent] is what the phone can know, not a promise.
// [LinkTier] lives in connection_plan.dart (issue-110) and is re-exported.

LinkTier linkTier({
  required bool onWifi,
  required bool nanAvailable,
  required bool nanDataPath,
}) {
  if (onWifi) return LinkTier.excellent;
  if (!nanAvailable) return LinkTier.offline;
  return nanDataPath ? LinkTier.good : LinkTier.poor;
}

/// The guest ceiling a tier can carry, which `GroupRepository` enforces per
/// join (reject 0x03).
///
/// Kill switch `link_tier_caps` (remote config, default ON — owner asked for
/// it, 2026-10-02): 0 puts every tier back on [hostMaxGuests] while the card
/// and the Connection sheet keep showing the tier.
///
/// ponytail: [good] and [poor] are reasoned, not measured. Messages keep 5 Hz
/// up to 12 peers and slow to N·25 ms past that (`group_repository`), so poor
/// stops at 8 with margin; the data path's per-chip limit is unmeasured
/// (~4–8), with messages carrying the rest up to 12. Re-measure on a field
/// test with 8+ phones and move these two numbers.
int tierMaxGuests(LinkTier tier, {bool capsOn = true}) => !capsOn
    ? hostMaxGuests
    : switch (tier) {
        LinkTier.checking || LinkTier.excellent => hostMaxGuests,
        LinkTier.good => 12,
        LinkTier.poor => 8,
        LinkTier.offline => 0,
      };

/// `link_tier_caps` as cached: absent means ON (the owner asked for the caps),
/// a JSON bool is itself, anything else reads like every other remote flag.
bool linkTierCapsOn(Object? value) =>
    value == null || (value is bool ? value : GroupRepository.parseFlag(value));

/// A 6-character room code, from [joinCodeAlphabet] with no 0/O, 1/I or L in
/// it: the code is read off one phone's screen and typed into another's, and
/// those are the pairs that get read wrong.
String generateJoinCode([Random? random]) {
  const chars = joinCodeAlphabet;
  final rnd = random ?? Random();
  return String.fromCharCodes(
    Iterable.generate(6, (_) => chars.codeUnitAt(rnd.nextInt(chars.length))),
  );
}

class _SetupScreenState extends ConsumerState<SetupScreen>
    with WidgetsBindingObserver {
  // ── Session identity ──────────────────────────────────────────────────────
  // Code and name are persisted for four hours so backing out of Setup and
  // reopening it does not hand out a new code to guests who already have one.
  static const _codeKey = 'session_event_code';
  static const _codeAgeKey = 'session_event_code_age';
  static const _nameKey = 'session_event_name';
  static const Duration _codeTtl = Duration(hours: 4);

  late String _eventCode;
  EffectStyle? _pendingInitialEffect;
  late final GroupController _groupController;

  /// The show's name. A plain field rather than a controller: the page has no
  /// text input on it — the name and the icon are edited in a sheet.
  late String _showName;

  /// This phone's avatar seed, for the card the host sees and the beacon the
  /// guests read. Loaded once; null for the frame before it arrives.
  String? _avatarSeed = DeviceAvatar.cachedSeed;

  /// How good the room is for a show right now ([LinkTier]). Probed on open
  /// and on resume — never mid-edit, so the badge cannot change under a
  /// finger that is doing something else.
  LinkTier _tier = LinkTier.checking;

  /// The one step the connection plan asks of the person (issue-110).
  ConnFix _fix = ConnFix.none;

  /// The Wi-Fi the phone is on, when the system will say. Null is the normal
  /// answer on iOS and on any Android without location on — the status line
  /// then says "On Wi-Fi" and nothing else changes.
  String? _ssid;

  // ── Show config ───────────────────────────────────────────────────────────
  // A name and a few switches. The guest-count stepper and the join PIN were
  // removed on 2026-09-28: the cap is technical (see [hostMaxGuests]) and a PIN
  // on a show a guest has to be standing in the room of was protecting
  // nothing. The "visible nearby" switch went on 2026-09-30: beside "let
  // others join" it read as the same switch twice, so the show is now either
  // public — found nearby, joinable — or it is only this phone.

  /// A group field changed after hosting had already started, so Start has to
  /// re-host with the new config before it navigates.
  bool _configDirty = false;

  bool _isStarting = false;

  /// Latest host transport warning code from `GroupRepository.networkWarnings`
  /// (`eventErrNanWifiOff` / `eventErrHotspotUnavailable`).
  StreamSubscription<String>? _networkWarningSub;
  String? _networkWarningKey;

  /// The invite sheet is open, so the screen is at full brightness and must
  /// be handed back if the page goes away under it.
  bool _qrOpen = false;

  // ── Celebration easter egg ────────────────────────────────────────────────
  // Sixteen deliberate taps on the event dot. It raises the guest ceiling and
  // is never persisted globally: it lives in the session, so starting over
  // means earning it again.
  static const Color _gold = Color(0xFFD4A017);

  static final List<Color> _eventColors = [
    CrowdTokens.dark.brandTeal, // teal
    const Color(0xFF4C875A), // sage
    const Color(0xFFC06F1E), // amber
    CrowdTokens.dark.accentStart, // terracotta
    const Color(0xFF2C7A9E), // slate blue
    _gold, // gold
    const Color(0xFF9E4B6C), // muted berry
    const Color(0xFF355E3F), // forest
  ];
  static const int _tapCooldownMs = 240;
  Color _eventColor = _eventColors.first;
  bool _goldUnlocked = false;
  int _colorTaps = 0;
  int _lastTapMs = 0;
  bool _showConfetti = false;
  int _confettiRun = 0;
  bool _isPublic = false;
  bool _invertHalf = false;
  String? _hostGroupSessionId;
  bool _iosDndTipDismissed = true;
  int? _customMaxGuests;
  bool _keepAliveOnExit = false;
  bool _stoppedOnExit = false;

  @override
  void initState() {
    super.initState();
    _pendingInitialEffect = widget.initialEffect;
    WidgetsBinding.instance.addObserver(this);

    // A session already in progress wins over anything cached: reopening Setup
    // while hosting must show the room the guests are actually in. Only the
    // fields the screen still offers are read back — a session saved by an
    // older build may carry a PIN or a guest cap, and both are ignored rather
    // than migrated, which is what keeps that build's users from crashing into
    // controls that no longer exist.
    final ctrlSession = ref.read(groupControllerProvider).session;
    _groupController = ref.read(groupControllerProvider.notifier);
    final existing = ctrlSession ?? ref.read(pendingGroupSessionProvider);
    _hostGroupSessionId = existing?.groupSessionId;
    _eventCode = existing?.eventCode ?? generateJoinCode();
    _showName = existing?.eventName ?? GroupSession.generateEventName();
    _isPublic = existing?.isPublic ?? false;
    _invertHalf = existing?.invertHalf ?? false;
    if (existing?.eventName == 'CELEBRATION') {
      _goldUnlocked = true;
      _eventColor = _gold;
    } else {
      _eventColor = _eventColors[Random().nextInt(_eventColors.length)];
    }

    _loadOrCreateCode();
    if (Platform.isIOS) {
      _iosDndTipDismissed =
          ref.read(sharedPreferencesProvider).getBool(iosShowDndTipDismissedKey) ??
          false;
    }
    _checkSignal();
    _networkWarningSub = ref.read(groupRepositoryProvider).networkWarnings.listen((
      warning,
    ) {
      if (!mounted) return;
      if (_networkWarningKey != warning) {
        setState(() => _networkWarningKey = warning);
      }
      unawaited(_checkSignal());
    });
    if (_avatarSeed == null) {
      DeviceAvatar.seed().then((seed) {
        if (mounted) setState(() => _avatarSeed = seed);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Analytics.setupViewed();
      unawaited(_startHosting());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkSignal();
      if (_qrOpen) {
        unawaited(
          ScreenBrightness().setApplicationScreenBrightness(1.0).catchError((_) {}),
        );
      }
    } else if (_qrOpen &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.inactive)) {
      unawaited(
        ScreenBrightness().resetApplicationScreenBrightness().catchError((_) {}),
      );
    }
  }

  Future<void> _checkSignal() async {
    // Real Wi-Fi/LAN (a private IPv4 on wlan/en), not cellular: UDP broadcast
    // only reaches peers on a shared LAN, so a cellular-only phone is not the
    // strong case however many bars the system shows. issue-110: the probe
    // also asks whether this build may broadcast at all (a free-Apple-ID
    // iPhone may not) and, on Android, whether the radio is on; the plan
    // turns that into the tier and the one step to show.
    try {
      final isIos = Platform.isIOS;
      final hasWifi = await ConnectivityChecker.hasWifiNetwork();
      final ssid = hasWifi ? await ConnectivityChecker.currentSsid() : null;
      final radio = isIos ? null : await ConnectivityChecker.wifiRadioOn();
      // Wi-Fi Aware only matters without Wi-Fi; iOS has none to offer.
      final nan =
          !hasWifi &&
          !isIos &&
          await ref.read(wifiAwareChannelProvider).isAvailable();
      // Only an iPhone can lack broadcast; probing costs one datagram.
      final broadcast = !(isIos && hasWifi) ||
          await ConnectivityChecker.maySendBroadcast();
      if (!mounted) return;
      final plan = planConnection(
        ConnectionProbe(
          isIos: isIos,
          onLan: hasWifi,
          wifiRadioOn: radio,
          nanAvailable: nan,
          nanDataPath: ref.read(groupRepositoryProvider).nanDataPathEnabled,
          canBroadcast: broadcast,
          lanDirect: AppHealthDiagnostics.instance.lanDirectEnabled,
        ),
      );
      setState(() {
        _tier = plan.tier;
        _fix = plan.fix;
        _ssid = ssid;
        if (_tier != LinkTier.offline && _tier != LinkTier.checking) {
          _networkWarningKey = null;
        }
      });
      // The link changed under a running room (Wi-Fi joined, radio off):
      // its ceiling is fixed at hosting start, so Start re-hosts at the new
      // one — the same path every other edit takes.
      final running = ref.read(groupControllerProvider).session;
      if (running != null && running.maxGuests != _tierCap) {
        _configDirty = true;
      }
      _maybePromptFix();
    } catch (_) {
      if (mounted) setState(() => _tier = LinkTier.offline);
    }
  }

  /// issue-110 (`app_conn_guidance_enabled`): when the room is public and the
  /// plan has a step, ask once per screen visit with a plain dialog. Android
  /// radio off -> one tap opens the system switch.
  bool _fixPrompted = false;
  void _maybePromptFix() {
    if (_fixPrompted || !_isPublic) return;
    if (!AppHealthDiagnostics.instance.connGuidanceEnabled) return;
    if (_fix == ConnFix.none) return;
    _fixPrompted = true;
    unawaited(showConnectionFixDialog(context, _fix));
  }

  @override
  void dispose() {
    _networkWarningSub?.cancel();
    _networkWarningSub = null;
    WidgetsBinding.instance.removeObserver(this);
    // The invite panel boosts the screen; leaving the page with it open must
    // not leave the phone at full brightness for the rest of the night.
    if (_qrOpen) {
      unawaited(ScreenBrightness().resetApplicationScreenBrightness());
    }
    if (!_isStarting && !_keepAliveOnExit && !_stoppedOnExit) {
      final ctrl = _groupController;
      unawaited(Future.microtask(() async {
        if (ctrl.mounted) await ctrl.stop();
      }));
    }
    super.dispose();
  }

  // ── Session code ──────────────────────────────────────────────────────────

  Future<void> _loadOrCreateCode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_codeKey);
      final savedName = prefs.getString(_nameKey);
      final stampedAt = prefs.getInt(_codeAgeKey) ?? 0;
      final age = Duration(
        milliseconds: DateTime.now().millisecondsSinceEpoch - stampedAt,
      );
      final hosting = ref.read(groupControllerProvider).session != null;
      if (!hosting && saved != null && saved.length == 6 && age < _codeTtl) {
        if (!mounted) return;
        setState(() {
          _eventCode = saved;
          if (savedName != null && savedName.isNotEmpty) _showName = savedName;
        });
      } else {
        await _persistCode();
      }
    } catch (_) {
      // SharedPreferences unavailable — the in-memory code still works.
    }
  }

  Future<void> _persistCode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_codeKey, _eventCode);
      await prefs.setString(_nameKey, _showName);
      await prefs.setInt(_codeAgeKey, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  // ── Hosting ───────────────────────────────────────────────────────────────

  GroupSession _session() {
    _hostGroupSessionId ??= const Uuid().v4();
    return GroupSession(
      roomId: 'room_$_eventCode',
      role: VisualizerRole.host,
      eventCode: _eventCode,
      eventName: _showName.trim().isEmpty
          ? AppLocalizations.of(context).defaultEventName(_eventCode)
          : _showName.trim(),
      isPublic: _isPublic,
      // Guests always follow the host (2026-10-02); the field stays on the wire
      // for older builds, which read false as exactly that.
      allowGuestEffects: false,
      // Never locked: the PIN was removed from the host UI on 2026-09-28. The
      // field stays on the wire so a guest on an older build still parses a
      // beacon from this one.
      isLocked: false,
      lockPin: null,
      // The effective ceiling (tier safe cap, optionally lowered by host);
      // the card shows the session's own number so it never lies.
      maxGuests: _effectiveCap,
      groupSessionId: _hostGroupSessionId,
      invertHalf: _invertHalf,
    );
  }

  /// "Half opposite" row is dark-launched: shown only when the cached remote
  /// config carries `grp_invert_enabled` >= 0.5 (issue-104).
  bool get _invertRowEnabled => GroupRepository.parseFlag(
        cachedRemoteConfigValue(
          ref.read(sharedPreferencesProvider),
          'grp_invert_enabled',
        ),
      );

  /// Not on the beacon, so no hosting restart: the next Start builds the
  /// session with it (`_session()`); the pending session is kept in step so a
  /// reopened setup screen shows the same choice.
  void _setInvertHalf(bool on) {
    setState(() => _invertHalf = on);
    ref.read(pendingGroupSessionProvider.notifier).state = _session();
  }

  Future<bool> _startHosting() async {
    if (_networkWarningKey != null && mounted) {
      setState(() => _networkWarningKey = null);
    }
    ref.read(appStateProvider.notifier).setGroupEnabled(true);
    ref.read(appStateProvider.notifier).setGroupRole(VisualizerRole.host);
    final granted = await PermissionsService.ensureNanBle();
    if (!mounted) return granted;
    final session = _session();
    ref.read(pendingGroupSessionProvider.notifier).state = session;
    _configDirty = false;
    await ref.read(groupControllerProvider.notifier).startHosting(session);
    return granted;
  }

  Future<void> _setPublic(bool isPublic) async {
    _editConfig(() {
      _isPublic = isPublic;
    });
    final session = _session();
    ref.read(pendingGroupSessionProvider.notifier).state = session;
    await ref.read(groupControllerProvider.notifier).startHosting(session);
    if (isPublic) _maybePromptFix();
  }

  /// Marks the live config stale. Every group field funnels through this, so a
  /// new field cannot forget to trigger the re-host.
  void _editConfig(VoidCallback change) {
    setState(change);
    if (ref.read(groupControllerProvider).hostingStartedAt != null) {
      _configDirty = true;
    }
  }

  Future<bool> _ensureMic() =>
      PermissionsService.ensureMic(context: mounted ? context : null);

  // ── Start ─────────────────────────────────────────────────────────────────

  Future<void> _start() async {
    final pendingEffect = _pendingInitialEffect;
    if (pendingEffect != null) {
      ref.read(appStateProvider.notifier).setStyle(pendingEffect);
      _pendingInitialEffect = null;
    }
    final appState = ref.read(appStateProvider);

    setState(() => _isStarting = true);
    const role = VisualizerRole.host;
    CrashReporter.setRole(role.name);
    ref.read(appStateProvider.notifier).setGroupEnabled(true);
    ref.read(appStateProvider.notifier).setGroupRole(role);
    final granted = await _ensureMic();
    if (!granted) {
      if (mounted) setState(() => _isStarting = false);
      return;
    }
    // issue-110: ask once for Do Not Disturb before the first show.
    if (mounted && AppHealthDiagnostics.instance.connGuidanceEnabled) {
      await maybeAskDoNotDisturb(
        context,
        prefs: ref.read(sharedPreferencesProvider),
        channel: ref.read(deviceStateChannelProvider),
      );
    }

    final session = _session();
    final started = ref.read(groupControllerProvider).hostingStartedAt != null;
    if (!started || _configDirty) {
      ref.read(pendingGroupSessionProvider.notifier).state = session;
      _configDirty = false;
      await ref.read(groupControllerProvider.notifier).startHosting(session);
    }
    await _persistCode();
    if (!mounted) return;
    setState(() => _isStarting = false);

    final colors = resolveColors(appState.settings);
    Analytics.setupCompleted(
      effect: appState.settings.style.name,
      paletteColors: colors.map(colorToHex).join(','),
      role: role.name,
    );
    unawaited(HapticFeedback.heavyImpact());
    unawaited(
      Navigator.push(
        context,
        goLiveRoute(VisualizerScreen(role: role, session: session)),
      ),
    );
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  /// The grid's reading order, which is not the enum's. Brightest and most
  /// useful first, black-and-white last: mono is a deliberate choice, never the
  /// one a host lands on by accident. Custom is not in this list — it is one
  /// cell like the rest, pinned to the far right of the second row.
  ///
  /// Watermelon and Sunset left the grid on 2026-09-28, Aurora on 2026-09-30
  /// (owner: the black-and-green pair read as a dead screen) and Coral took its
  /// place. All three survive in `paletteColors` because the org dashboard
  /// still offers them and the group wire sends the palette as an index; a
  /// host who is somehow still on one — a stored pick is migrated when it is
  /// loaded, so only a synced or preset show can be — is moved to Fire & Ice
  /// by [_migrateRetiredPalette] rather than shown a grid with nothing
  /// selected.
  static const _paletteOrder = [
    ColorPalette.nature, // 1. Ember & Champagne — Crowd Signature, default
    ColorPalette.opulence, // 2. Sunset Arena — Golden Amber + Royal Blue
    ColorPalette.tenderness, // 3. Neon Club — Laser Cyan + Hot Magenta
    ColorPalette.prestige, // 4. Festival Pulse — Solar Yellow + Ultraviolet
    ColorPalette.monochrome, // 5. Acid Rave — Acid Lime + Electric Lavender
    ColorPalette.coral, // 6. Crimson Voltage — Crimson Red + Arctic Ice
    ColorPalette.lagoon, // 7. Aurora Bloom — Emerald Mint + Deep Berry
  ];

  void _migrateRetiredPalette(ColorPalette current) {
    if (!retiredPalettes.contains(current)) return;
    // After the frame: this runs out of build, and setting a provider there
    // is what the framework forbids.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final now = ref.read(appStateProvider).settings.palette;
      if (!retiredPalettes.contains(now)) return;
      ref
          .read(appStateProvider.notifier)
          // Only a synced palette gets here (a stored one is migrated on
          // load), and the host's palette is not the user's pick.
          .setPalette(migrateRetiredPalette(now), persist: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final appState = ref.watch(appStateProvider);
    final settings = appState.settings;
    final activeStyle = _pendingInitialEffect ?? settings.style;
    _migrateRetiredPalette(settings.palette);

    final torchAllowed = ref.watch(torchAllowedProvider);
    final hasTorch = ref.watch(hasTorchProvider).valueOrNull ?? true;
    final torchUnavailable = !hasTorch || !torchAllowed;
    final isFlashBlocked =
        activeStyle == EffectStyle.flash && torchUnavailable;

    final groupState = ref.watch(groupControllerProvider);
    final online =
        groupState.hostingStartedAt != null &&
        groupState.status == GroupConnectionStatus.connected &&
        groupState.session != null;
    final joined = online ? (groupState.memberCount - 1).clamp(0, 999) : 0;

    final t = CrowdTokens.of(context);
    final expanded =
        CrowdTokens.sizeClassOf(context) == CrowdSizeClass.expanded;

    return PopScope(
      canPop: joined == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          if (!_isStarting && !_keepAliveOnExit && !_stoppedOnExit) {
            _stoppedOnExit = true;
            ref.read(pendingGroupSessionProvider.notifier).state = null;
            unawaited(_groupController.stop());
          }
          return;
        }
        unawaited(_confirmLeaveActiveShow(joined));
      },
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: t.bg,
            resizeToAvoidBottomInset: false,
            body: SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: expanded
                        ? CrowdTokens.maxExpandedWidth
                        : CrowdTokens.maxPageWidth,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          CrowdTokens.gutter,
                          CrowdTokens.s4,
                          CrowdTokens.gutter,
                          CrowdTokens.s4,
                        ),
                        child: CrowdPageHeader(title: l10n.settingsSetup),
                      ),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final availH = constraints.maxHeight;
                            final allowScroll =
                                MediaQuery.textScalerOf(context).scale(1.0) >
                                    1.25 ||
                                availH < 400;
                            final compact = availH < 560;
                            final sectionGap = compact
                                ? CrowdTokens.s8
                                : CrowdTokens.s16;
                            final circleSize = compact
                                ? (availH * 0.085).clamp(40.0, 48.0)
                                : (availH * 0.088).clamp(48.0, 58.0);
                            final effectPreviewH = compact
                                ? (availH * 0.125).clamp(56.0, 74.0)
                                : (availH * 0.135).clamp(72.0, 92.0);
                            final body = expanded
                                ? Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        flex: 11,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            SubpageSection(
                                              l10n.settingsColorPalette,
                                              rule: false,
                                              dense: true,
                                            ),
                                            _paletteGrid(
                                              settings,
                                              activeStyle: activeStyle,
                                              circleSize: circleSize,
                                            ),
                                            SizedBox(height: sectionGap),
                                            SubpageSection(
                                              l10n.settingsEffectStyle,
                                              rule: false,
                                              dense: true,
                                            ),
                                            _effectRow(
                                              settings,
                                              activeStyle: activeStyle,
                                              torchUnavailable:
                                                  torchUnavailable,
                                              maxPreviewSide: effectPreviewH,
                                            ),
                                            if (isFlashBlocked)
                                              _flashGuardNotice(
                                                hasTorch: hasTorch,
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: CrowdTokens.s24),
                                      Expanded(
                                        flex: 9,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            SubpageSection(
                                              l10n.settingsGroupMode,
                                              rule: false,
                                              dense: true,
                                            ),
                                            _sharingBlock(
                                              online: online,
                                              joined: joined,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      SubpageSection(
                                        l10n.settingsColorPalette,
                                        rule: false,
                                        dense: true,
                                      ),
                                      _paletteGrid(
                                        settings,
                                        activeStyle: activeStyle,
                                        circleSize: circleSize,
                                      ),
                                      SizedBox(height: sectionGap),
                                      SubpageSection(
                                        l10n.settingsEffectStyle,
                                        rule: false,
                                        dense: true,
                                      ),
                                      _effectRow(
                                        settings,
                                        activeStyle: activeStyle,
                                        torchUnavailable: torchUnavailable,
                                        maxPreviewSide: effectPreviewH,
                                      ),
                                      if (isFlashBlocked)
                                        _flashGuardNotice(hasTorch: hasTorch),
                                      SizedBox(height: sectionGap),
                                      SubpageSection(
                                        l10n.settingsGroupMode,
                                        rule: false,
                                        dense: true,
                                      ),
                                      if (allowScroll)
                                        _sharingBlock(
                                          online: online,
                                          joined: joined,
                                        )
                                      else
                                        Flexible(
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            alignment: Alignment.topCenter,
                                            child: SizedBox(
                                              width: constraints.maxWidth -
                                                  2 * CrowdTokens.gutter,
                                              child: _sharingBlock(
                                                online: online,
                                                joined: joined,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  );
                            final padded = Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: CrowdTokens.gutter,
                              ),
                              child: body,
                            );
                            return allowScroll
                                ? SingleChildScrollView(
                                    physics: const ClampingScrollPhysics(),
                                    child: padded,
                                  )
                                : padded;
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          CrowdTokens.s16,
                          CrowdTokens.s8,
                          CrowdTokens.s16,
                          CrowdTokens.s16,
                        ),
                        child: _bottomBar(
                          joined: joined,
                          startDisabled: isFlashBlocked,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // The unlock burst, over the whole page and past its own pointer region.
          if (_showConfetti)
            Positioned.fill(
              child: IgnorePointer(
                child: ConfettiOverlay(
                  key: ValueKey(_confettiRun),
                  onComplete: () {
                    if (mounted) setState(() => _showConfetti = false);
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _enableTorchFromSetup() async {
    unawaited(HapticFeedback.selectionClick());
    ref.read(torchAllowedProvider.notifier).state = true;
    try {
      await ref
          .read(sharedPreferencesProvider)
          .setBool(torchAllowedKey, true);
    } catch (_) {}
  }

  Widget _flashGuardNotice({required bool hasTorch}) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final stackAction =
        hasTorch &&
        (textScale >= 1.35 ||
            CrowdTokens.sizeClassOf(context) == CrowdSizeClass.compact);

    final messageRow = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            Icons.flashlight_off_rounded,
            size: 18,
            color: t.statusWarn,
          ),
        ),
        const SizedBox(width: CrowdTokens.s8),
        Expanded(
          child: Text(
            hasTorch
                ? l10n.settingsFlashDisabled
                : l10n.settingsFlashNoHardware,
            style: CrowdTokens.body.copyWith(color: t.text),
          ),
        ),
      ],
    );

    final enableButton = hasTorch
        ? TextButton(
            onPressed: _enableTorchFromSetup,
            style: TextButton.styleFrom(
              foregroundColor: t.statusWarn,
              minimumSize: const Size(0, CrowdTokens.minTarget),
              padding: const EdgeInsets.symmetric(
                horizontal: CrowdTokens.s12,
              ),
            ),
            child: Text(
              l10n.settingsFlashEnable,
              style: CrowdTokens.tileMeta.copyWith(
                color: t.statusWarn,
                fontWeight: FontWeight.w700,
              ),
            ),
          )
        : null;

    return Container(
      margin: const EdgeInsets.only(top: CrowdTokens.s12),
      padding: const EdgeInsets.symmetric(
        horizontal: CrowdTokens.s12,
        vertical: CrowdTokens.s8,
      ),
      decoration: BoxDecoration(
        color: t.statusWarn.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(CrowdTokens.r12),
      ),
      child: stackAction
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                messageRow,
                ?enableButton,
              ],
            )
          : Row(
              children: [
                Expanded(child: messageRow),
                if (enableButton != null) ...[
                  const SizedBox(width: CrowdTokens.s8),
                  enableButton,
                ],
              ],
            ),
    );
  }

  /// The four effects, previewed in the palette the show will actually use.
  ///
  /// The preview is a square and the label sits under it, so the row's height
  /// is whatever a quarter of the page is, plus one line. Read off the width
  /// rather than fixed at 104: the page has to hold everything on one screen,
  /// and a 360 dp phone cannot spare the 20 dp the fixed height wasted.
  Widget _effectRow(
    VisualizerSettings settings, {
    required EffectStyle activeStyle,
    required bool torchUnavailable,
    required double maxPreviewSide,
  }) {
    final colors = resolveUiColors(settings);
    final labelHeight =
        MediaQuery.textScalerOf(context).scale(18) + CrowdTokens.s4;
    return LayoutBuilder(
      builder: (context, constraints) {
        final byWidth =
            (constraints.maxWidth - 3 * CrowdTokens.gap) /
            EffectStyle.values.length;
        final side = min(byWidth, maxPreviewSide);
        return SizedBox(
          height: side + labelHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final style in EffectStyle.values) ...[
                if (style != EffectStyle.values.first)
                  const SizedBox(width: CrowdTokens.gap),
                Expanded(
                  child: EffectCard(
                    effectStyle: style,
                    isSelected: activeStyle == style,
                    warningBadge:
                        style == EffectStyle.flash && torchUnavailable,
                    colors: colors,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _pendingInitialEffect = null);
                      ref.read(appStateProvider.notifier).setStyle(style);
                    },
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// Seven palettes and Custom, two rows of four equal cells, Custom last.
  /// The seventh cell sat empty until Lagoon took it (2026-10-02): every tile
  /// is the same size, so no swatch looks more important than another.
  ///
  /// A grid, not the one 40 dp line it was for a day: at a ninth of the page
  /// each swatch was too small to read its two colours, which is the only
  /// thing the tile has to do.
  ///
  /// Flash drives the torch, not the screen, so the palette has nothing to do
  /// while it is selected — the grid dims and stops taking taps rather than
  /// disappearing, so the page does not reflow under the finger. The reason
  /// sits on the dimmed grid itself (2026-10-02): as a line under the effects
  /// it pushed the guests card down the moment Flash was picked, and it
  /// explained a grid half a screen away from it.
  Widget _paletteGrid(
    VisualizerSettings settings, {
    required EffectStyle activeStyle,
    required double circleSize,
  }) {
    final t = CrowdTokens.of(context);
    final isFlash = activeStyle == EffectStyle.flash;
    // Row by row, four circular swatches each.
    final cells = [..._paletteOrder, ColorPalette.custom];
    final grid = IgnorePointer(
      ignoring: isFlash,
      child: AnimatedOpacity(
        duration: CrowdTokens.medium,
        opacity: isFlash ? 0.25 : 1,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final cellWidth = (constraints.maxWidth - 3 * CrowdTokens.gap) / 4;
            final diameter = min(cellWidth, circleSize);
            Widget row(int from) => SizedBox(
              height: diameter,
              child: Row(
                children: [
                  for (var i = from; i < from + 4; i++) ...[
                    if (i > from) const SizedBox(width: CrowdTokens.gap),
                    Expanded(
                      child: _paletteTile(settings, cells[i]),
                    ),
                  ],
                ],
              ),
            );
            return Column(
              children: [
                row(0),
                const SizedBox(height: CrowdTokens.s8),
                row(4),
              ],
            );
          },
        ),
      ),
    );
    return Stack(
      alignment: Alignment.center,
      children: [
        grid,
        IgnorePointer(
          child: AnimatedOpacity(
            duration: CrowdTokens.medium,
            opacity: isFlash ? 1 : 0,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: CrowdTokens.s12,
                vertical: CrowdTokens.s8,
              ),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(CrowdTokens.r12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.flashlight_on_rounded, size: 16, color: t.text),
                  const SizedBox(width: CrowdTokens.s8),
                  Flexible(
                    child: Text(
                      AppLocalizations.of(context).settingsFlashNote,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: CrowdTokens.tileMeta.copyWith(
                        color: t.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _paletteTile(VisualizerSettings settings, ColorPalette palette) {
    final isSelected = settings.palette == palette;
    if (palette == ColorPalette.custom) {
      final c1 = settings.customColor1 ?? const Color(0xFFFFFFFF);
      final c2 = settings.customColor2 ?? const Color(0xFFFFFFFF);
      // Keep exact saved [c1, c2] order so Pulse's background/ring match the
      // swatch and CustomColorPickerSheet swap state.
      final pair = [
        CustomPaletteGuardrails.offPrimaryCalibrate(c1),
        CustomPaletteGuardrails.offPrimaryCalibrate(c2),
      ];
      return PaletteCard(
        // The custom palette really does render the user's own colours, so
        // gamut-softening them matches the real output exactly.
        colors: pair,
        isSelected: isSelected,
        isCustom: true,
        customSet:
            settings.customColor1 != null && settings.customColor2 != null,
        onTap: () {
          HapticFeedback.selectionClick();
          CustomColorPickerSheet.show(
            context,
            color1: settings.customColor1,
            color2: settings.customColor2,
            effectStyle: settings.style,
            onConfirm: (a, b) =>
                ref.read(appStateProvider.notifier).setCustomColors(a, b),
          );
        },
      );
    }
    return PaletteCard(
      // Matte UI twin for dark-venue menus; Stage Mode uses full concert hues.
      colors: paletteUiColors[palette] ?? const [],
      isSelected: isSelected,
      onTap: () {
        HapticFeedback.selectionClick();
        ref.read(appStateProvider.notifier).setPalette(palette);
        Analytics.paletteChanged(palette: palette.telemetryId);
      },
    );
  }

  /// The show, as one card that is always on the page.
  ///
  /// The header is the show and nothing else: avatar, name, a pencil, and —
  /// once the room is up — how good the network is and how many phones are in.
  /// No control sits in it. Everything the host can change is a row under the
  /// hairline, starting with the switch that turns the room on.
  ///
  /// What used to be here and is not any more: the "Guests" heading and the
  /// separate "Let others join" row above the card, the join code, the guest
  /// stepper, the PIN (all 2026-09-28), and the "Visible nearby" switch
  /// (2026-09-30), which is folded into the one Public switch; the brightness
  /// and guest-effects rows (2026-10-02).
  Widget _sharingBlock({
    required bool online,
    required int joined,
  }) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    final name = _showName.trim().isEmpty ? _eventCode : _showName.trim();

    return ShowCard(
      name: name,
      avatarSeed: _avatarSeed,
      // Between the list row's 40 and the header's 56: the card is the page's
      // one object, and the avatar is not the thing being read.
      avatarSize: 48,
      // The same card a guest taps in the join list, on the same fill.
      filled: true,
      chevron: false,
      // The pencil, and the sheet behind it. Not while the Celebration egg is
      // lit: that name is the egg, not a choice.
      onRename: _goldUnlocked ? null : () => unawaited(_showEditSheet()),
      phonesLabel: _tier == LinkTier.offline
          ? l10n.groupPhonesJoined(joined)
          : l10n.groupPhonesJoinedOf(joined, _shownCap),
      onPhonesTap: _tier == LinkTier.offline || _goldUnlocked
          ? null
          : () => unawaited(_showGuestLimitSheet(joined: joined)),
      // The Celebration egg moved off the signal corner onto the avatar
      // (2026-09-28): the signal now opens the network sheet, and sixteen
      // deliberate taps cannot share a target with a modal.
      onAvatarTap: _goldUnlocked ? null : _tapEventDot,
      onAvatarDoubleTap: _goldUnlocked ? _exitCelebration : null,
      // Back in the corner it was in (owner, 2026-09-28): a glyph on the
      // card's own top line, not a row taking 52 dp under the control. It
      // still opens the network sheet, which is where the explanation went.
      trailing: _signalGlyph(online: online),
      // Under a hairline: the block above is the show, this is what the host
      // can change about it. One card, a header and its settings — not a
      // card and a second card under it.
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(
            height: CrowdTokens.s16,
            thickness: 1,
            color: t.text.withValues(alpha: 0.08),
          ),
          _SettingRow(
            label: l10n.groupPublicLabel,
            sub: _isPublic
                ? l10n.groupPublicOnSub
                : _tier == LinkTier.offline
                ? l10n.netHeadOffline
                : l10n.groupPrivateDescOn,
            trailing: Opacity(
              opacity: !_isPublic && _tier == LinkTier.offline ? 0.35 : 1,
              child: CrowdToggle(
                value: _isPublic,
                foreground: _goldUnlocked && _isPublic ? _gold : t.text,
                knob: t.surface,
              ),
            ),
            onTap: () => !_isPublic && _tier == LinkTier.offline
                ? unawaited(_showNetworkSheet())
                : unawaited(_setPublic(!_isPublic)),
          ),
          _SettingRow(
            label: l10n.settingsInviteGuests,
            sub: l10n.qrScanTitle,
            trailing: Icon(
              Icons.qr_code_rounded,
              size: 20,
              color: t.textMuted,
            ),
            onTap: () => unawaited(_showInviteSheet()),
          ),
          if (_invertRowEnabled)
            _SettingRow(
              label: l10n.groupInvertLabel,
              sub: _invertHalf
                  ? l10n.groupInvertOnSub
                  : l10n.groupInvertOffSub,
              trailing: CrowdToggle(
                value: _invertHalf,
                foreground: t.text,
                knob: t.surface,
              ),
              onTap: () => _setInvertHalf(!_invertHalf),
            ),
          if (_roomErrorText(l10n) case final roomErr?)
            Padding(
              padding: const EdgeInsets.only(top: CrowdTokens.s8),
              child: Text(
                roomErr,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: CrowdTokens.tileMeta.copyWith(color: t.error),
              ),
            ),
        ],
      ),
    );
  }

  /// The show's name and icon, in the app's own sheet.
  ///
  /// One line: the icon, then the field. Tapping the icon rolls a new one —
  /// there is no gallery, because a row of identicons is a row of things to
  /// compare and none of them means anything on its own. The icon is this
  /// phone's avatar, the same one the beacon carries, so a new one changes
  /// what the guests see in their list too.
  ///
  /// Its own widget rather than a `StatefulBuilder`: the sheet holds a focused
  /// text field and an overlay-backed tap target, and rebuilding that subtree
  /// from a closure over the page's element is what the framework's
  /// `_dependents.isEmpty` assertion complains about.
  Future<void> _showEditSheet() async {
    final result = await showCrowdSheet<({String name, String seed})>(
      context: context,
      builder: (ctx) => _EditShowSheet(
        name: _showName,
        seed: _avatarSeed ?? DeviceAvatar.cachedSeed ?? '',
      ),
    );
    if (result == null || !mounted) return;

    if (result.seed.isNotEmpty && result.seed != _avatarSeed) {
      await DeviceAvatar.choose(result.seed);
      if (!mounted) return;
      setState(() => _avatarSeed = result.seed);
    }
    // An empty name falls back to a fresh generated one rather than to the
    // code: a show with no name at all is the one thing the sheet must not be
    // able to produce.
    final next = result.name.trim().isEmpty
        ? GroupSession.generateEventName()
        : result.name.trim();
    if (next != _showName) {
      _editConfig(() => _showName = next);
      unawaited(_persistCode());
    }
  }

  /// The link, as one Wi-Fi mark at the card's right edge, lit as far as the
  /// tier reaches. Breathing means the
  /// link is still being probed or the room is still coming up. The sheet
  /// behind it says what the tier means and how to raise it.
  Widget _signalGlyph({required bool online}) {
    final l10n = AppLocalizations.of(context);
    final (lit, color, name) = _tierFace(_tier);
    return _SignalBadge(
      lit: lit,
      color: color,
      busy: _tier == LinkTier.checking || !online,
      label: '${l10n.netConnectionTitle}: $name',
      onTap: () => unawaited(_showNetworkSheet()),
    );
  }

  /// Localized host error or radio warning for the card footer.
  String? _roomErrorText(AppLocalizations l10n) => resolveHostErrorText(
    controllerError: ref.read(groupControllerProvider).errorMessage,
    networkWarningKey: _networkWarningKey,
    l10n: l10n,
  );

  /// The ceiling this host would run a room at right now.
  int get _tierCap => _goldUnlocked
      ? celebrationMaxGuests
      : tierMaxGuests(
          _tier,
          capsOn: linkTierCapsOn(
            cachedRemoteConfigValue(
              ref.read(sharedPreferencesProvider),
              'link_tier_caps',
            ),
          ),
        );

  /// Effective ceiling: the tier's safe cap, optionally lowered by the host.
  int get _effectiveCap {
    final cap = _tierCap;
    if (cap <= 0) return 0;
    final custom = _customMaxGuests;
    if (custom == null) return cap;
    return custom.clamp(1, cap);
  }

  /// The ceiling to show: the running room's own once hosting is up — the
  /// number the repository enforces — and the effective cap before that.
  int get _shownCap => _customMaxGuests != null
      ? _effectiveCap
      : (ref.read(groupControllerProvider).session?.maxGuests ?? _effectiveCap);

  Future<void> _confirmLeaveActiveShow(int joined) async {
    final l10n = AppLocalizations.of(context);
    final keepLive = await CrowdConfirm.show(
      context,
      title: l10n.hostLeaveTitle,
      body: l10n.hostLeaveBody(joined),
      confirmLabel: l10n.hostLeaveKeepLive,
      cancelLabel: l10n.hostLeaveEndShow,
    );
    if (!mounted) return;
    if (keepLive) {
      _keepAliveOnExit = true;
      Navigator.of(context).pop();
    } else {
      _keepAliveOnExit = false;
      _stoppedOnExit = true;
      ref.read(pendingGroupSessionProvider.notifier).state = null;
      unawaited(_groupController.stop());
      Navigator.of(context).pop();
    }
  }

  Future<void> _showGuestLimitSheet({required int joined}) async {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final maxAllowed = _tierCap;
    if (maxAllowed <= 1) {
      await _showNetworkSheet();
      return;
    }
    var draft = _effectiveCap.clamp(1, maxAllowed);
    final picked = await showCrowdSheet<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(CrowdTokens.s24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.guestLimitTitle,
                  style: CrowdTokens.tileLabel.copyWith(
                    color: t.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: CrowdTokens.s4),
                Text(
                  l10n.guestLimitSub(maxAllowed),
                  style: CrowdTokens.tileMeta.copyWith(color: t.textMuted),
                ),
                const SizedBox(height: CrowdTokens.s16),
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        value: draft.toDouble(),
                        min: 1,
                        max: maxAllowed.toDouble(),
                        divisions: maxAllowed - 1,
                        activeColor: t.accentStart,
                        onChanged: (v) =>
                            setModalState(() => draft = v.round()),
                      ),
                    ),
                    const SizedBox(width: CrowdTokens.s8),
                    SizedBox(
                      width: 36,
                      child: Text(
                        '$draft',
                        textAlign: TextAlign.end,
                        style: CrowdTokens.tileLabel.copyWith(
                          color: t.text,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: CrowdTokens.s16),
                CrowdButton(
                  label: l10n.actionApply,
                  variant: CrowdButtonVariant.primary,
                  onTap: () => Navigator.pop(ctx, draft),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _editConfig(() {
      _customMaxGuests = picked;
    });
    final session = _session();
    ref.read(pendingGroupSessionProvider.notifier).state = session;
    await ref.read(groupControllerProvider.notifier).startHosting(session);
  }

  /// How many parts of the Wi-Fi mark are lit, their colour, and the tier's
  /// name (owner, 2026-10-02): excellent lights the whole mark green; good
  /// lights the dot and the small arc yellow; poor lights only the dot red;
  /// offline and checking light nothing.
  (int, Color, String) _tierFace(LinkTier tier) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    return switch (tier) {
      LinkTier.checking => (0, t.textMuted, l10n.netTierChecking),
      LinkTier.excellent => (3, t.statusOk, l10n.netTierExcellent),
      LinkTier.good => (2, t.brandTeal, l10n.netTierGood),
      LinkTier.poor => (1, t.statusWarn, l10n.netTierPoor),
      LinkTier.offline => (0, t.textMuted, l10n.netTierOffline),
    };
  }

  /// "Connection": the tier, what it carries, one plain sentence, and what
  /// the host can do to raise it. Short on purpose (owner, 2026-10-02) — the
  /// host needs the next step, not how the radio works.
  Future<void> _showNetworkSheet() async {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    unawaited(HapticFeedback.selectionClick());

    final (lit, color, _) = _tierFace(_tier);
    final (body, tips) = switch (_tier) {
      LinkTier.checking => (l10n.netConnectingBest, null),
      LinkTier.excellent => (l10n.netExcellentBody, l10n.netTipsExcellent),
      LinkTier.good => Platform.isAndroid
          ? (l10n.netGoodBody, l10n.netTipsLink)
          : (l10n.netOfflineBody2, l10n.connFixSameBodyIos),
      LinkTier.poor => Platform.isAndroid
          ? (l10n.netPoorBody, l10n.netTipsLink)
          : (l10n.netOfflineBody2, l10n.connFixSameBodyIos),
      LinkTier.offline => (
        l10n.netOfflineBody2,
        // issue-110: an iPhone has no way without a shared network, so the
        // Android tip ("turn on Wi-Fi, no network needed") was wrong there.
        Platform.isIOS ? l10n.connFixSameBodyIos : l10n.netTipsOffline,
      ),
    };
    final showRadioButton =
        Platform.isAndroid &&
        _fix == ConnFix.turnOnWifi &&
        AppHealthDiagnostics.instance.connGuidanceEnabled;
    // On Wi-Fi the network's name is the useful detail, when the system gives
    // it. The ceiling is the enforced one; offline says nobody can find this
    // phone, so a number there would contradict it.
    final detail = [
      if (_tier == LinkTier.excellent && _ssid != null) _ssid!,
      if (_tier != LinkTier.checking && _tier != LinkTier.offline)
        l10n.netTierCapacity(_shownCap),
    ].join(' · ');

    await showCrowdSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          // Tighter on top than the other sheets (owner, 2026-10-02): the
          // header is the answer, so it sits right under the handle edge.
          padding: const EdgeInsets.fromLTRB(
            CrowdTokens.s24,
            CrowdTokens.s16,
            CrowdTokens.s24,
            CrowdTokens.s24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // One header line: the status phrase, the mark beside it, the
              // ceiling under it.
              Row(
                children: [
                  _TierGlyph(lit: lit, color: color, size: 32),
                  const SizedBox(width: CrowdTokens.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // One phrase, the status first: "Weak connection"
                        // (owner, 2026-10-02), at row size, not page-title
                        // size.
                        Text(
                          switch (_tier) {
                            LinkTier.checking => l10n.netHeadChecking,
                            LinkTier.excellent => l10n.netHeadExcellent,
                            LinkTier.good => l10n.netHeadGood,
                            LinkTier.poor => l10n.netHeadPoor,
                            LinkTier.offline => l10n.netHeadOffline,
                          },
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: CrowdTokens.tileLabel.copyWith(
                            color: t.text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (detail.isNotEmpty)
                          Text(
                            detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: CrowdTokens.tileMeta.copyWith(
                              color: t.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: CrowdTokens.s12),
              Text(body, style: CrowdTokens.body.copyWith(color: t.textMuted)),
              if (tips != null) ...[
                const SizedBox(height: CrowdTokens.s16),
                Text(
                  l10n.netImproveTitle,
                  style: CrowdTokens.tileMeta.copyWith(
                    color: t.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: CrowdTokens.s8),
                for (final tip in tips.split('\n'))
                  Padding(
                    padding: const EdgeInsets.only(bottom: CrowdTokens.s8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // A plain bullet (owner, 2026-10-02), on the
                        // first line's middle.
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              color: t.text,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        const SizedBox(width: CrowdTokens.s8),
                        Expanded(
                          child: Text(
                            tip,
                            style: CrowdTokens.body.copyWith(color: t.text),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              if (showRadioButton) ...[
                const SizedBox(height: CrowdTokens.s8),
                CrowdButton(
                  label: l10n.connFixRadioAction,
                  variant: CrowdButtonVariant.primary,
                  onTap: () {
                    Navigator.pop(ctx);
                    unawaited(ConnectivityChecker.turnOnWifi());
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// The height the subpage reserves for its pinned action, and therefore the
  /// height this bar must declare for itself.
  static const double _barHeight = 52;

  void _dismissIosDndTip() {
    setState(() => _iosDndTipDismissed = true);
    unawaited(
      ref.read(sharedPreferencesProvider).setBool(iosShowDndTipDismissedKey, true),
    );
  }

  /// The pinned action, and — while sharing is on — the way into the invite
  /// sheet beside it. On iOS, shows a subtle one-time dismissible tip above
  /// the Start button.
  Widget _bottomBar({required int joined, bool startDisabled = false}) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    final settings = ref.read(appStateProvider).settings;
    final Color? customPrimaryFill =
        !_goldUnlocked && settings.palette == ColorPalette.custom
        ? resolveColors(settings).first
        : null;
    final start = CrowdButton(
      label: l10n.actionStartShow,
      variant: CrowdButtonVariant.primary,
      busy: _isStarting,
      fillColor: _goldUnlocked ? _gold : customPrimaryFill,
      onFillColor: _goldUnlocked ? CrowdTokens.darkInk : null,
      onTap: startDisabled ? null : _start,
    );

    final actionRow = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _barHeight),
      child: start,
    );

    if (!Platform.isIOS || _iosDndTipDismissed) {
      return actionRow;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: CrowdTokens.s8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l10n.iosShowDndTip,
                  style: CrowdTokens.footnote.copyWith(color: t.textMuted),
                ),
              ),
              IconButton(
                onPressed: _dismissIosDndTip,
                icon: Icon(Icons.close_rounded, size: 16, color: t.textMuted),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: l10n.actionDismiss,
              ),
            ],
          ),
        ),
        actionRow,
      ],
    );
  }

  void _tapEventDot() {
    // Taps faster than the cooldown are ignored, so mashing cannot stumble into
    // the unlock — it has to be deliberate.
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastTapMs < _tapCooldownMs) return;
    _lastTapMs = now;
    unawaited(HapticFeedback.selectionClick());
    _colorTaps++;
    if (_colorTaps == 16) {
      unawaited(HapticFeedback.heavyImpact());
      _editConfig(() {
        _goldUnlocked = true;
        _eventColor = _gold;
        _showName = 'CELEBRATION';
        _confettiRun++;
        _showConfetti = true;
      });
      return;
    }
    final next = (_eventColors.indexOf(_eventColor) + 1) % _eventColors.length;
    setState(() => _eventColor = _eventColors[next]);
  }

  void _exitCelebration() {
    unawaited(HapticFeedback.mediumImpact());
    _editConfig(() {
      _goldUnlocked = false;
      _showConfetti = false;
      _colorTaps = 0;
      _eventColor = _eventColors[Random().nextInt(_eventColors.length)];
      // Drop the CELEBRATION name so the egg doesn't re-light on the next open.
      _showName = GroupSession.generateEventName();
    });
  }

  /// Share direct deep link (`crowd://join/<code>`) via OS Share Sheet.
  Future<void> _shareInviteLink(BuildContext ctx) async {
    final l10n = AppLocalizations.of(ctx);
    unawaited(HapticFeedback.selectionClick());
    final link = buildCrowdDeepLink(_eventCode);
    await SharePlus.instance.share(
      ShareParams(
        text: link,
        subject: l10n.settingsInviteGuests,
      ),
    );
  }

  // ── Panels ───────────────────────────────────────────────────────────────

  String _buildQrUrl(({String ssid, String passphrase})? hotspotCreds) {
    final includeHotspot =
        AppHealthDiagnostics.instance.qrHotspotEnabled && hotspotCreds != null;
    return buildCrowdJoinQrUrl(
      code: _eventCode,
      hotspotSsid: includeHotspot ? hotspotCreds.ssid : null,
      hotspotPassphrase: includeHotspot ? hotspotCreds.passphrase : null,
    );
  }

  /// Dark Matte inverted QR sheet on Surface 0 with 28 px quiet zone, warm
  /// white rounded modules (#F4F1EA), active-palette finder eyes, and 100 %
  /// screen brightness restored reliably on close, background, or dispose.
  Future<void> _showInviteSheet() async {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final groupRepo = ref.read(groupRepositoryProvider);
    final settings = ref.read(appStateProvider).settings;
    final paletteAccent = resolveColors(settings).first;
    final warmWhite = CrowdTokens.dark.onHero;
    final finderColor = _goldUnlocked
        ? _gold
        : (paletteAccent.computeLuminance() >= 0.25
            ? paletteAccent
            : warmWhite);

    setState(() => _qrOpen = true);
    try {
      await ScreenBrightness().setApplicationScreenBrightness(1.0);
    } catch (_) {}
    if (!mounted) {
      unawaited(
        ScreenBrightness().resetApplicationScreenBrightness().catchError((_) {}),
      );
      return;
    }

    try {
      await showCrowdSheet<void>(
        context: context,
        backgroundColor: CrowdTokens.dark.bg,
        builder: (ctx) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    CrowdTokens.gutter,
                    CrowdTokens.s16,
                    CrowdTokens.gutter,
                    CrowdTokens.s8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.settingsInviteGuests,
                          style: CrowdTokens.pageTitle.copyWith(color: t.text),
                        ),
                      ),
                      Semantics(
                        button: true,
                        label: MaterialLocalizations.of(
                          context,
                        ).closeButtonTooltip,
                        child: InkResponse(
                          onTap: () => Navigator.pop(ctx),
                          radius: CrowdTokens.minTarget / 2,
                          child: SizedBox(
                            width: CrowdTokens.minTarget,
                            height: CrowdTokens.minTarget,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: Icon(
                                Icons.close_rounded,
                                size: 24,
                                color: t.text,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final maxByWidth = constraints.maxWidth - 56;
                    final maxByHeight =
                        MediaQuery.sizeOf(context).height * 0.48;
                    final side = min(maxByWidth, maxByHeight).clamp(160.0, 320.0);
                    return Padding(
                      padding: const EdgeInsets.all(28),
                      child: SizedBox(
                        width: side,
                        height: side,
                        child: StreamBuilder<
                            ({String ssid, String passphrase})?>(
                          stream: groupRepo.hotspotCredentialsStream,
                          initialData: groupRepo.activeHotspotCredentials,
                          builder: (_, snapshot) => PrettyQrView.data(
                            data: _buildQrUrl(snapshot.data),
                            errorCorrectLevel: QrErrorCorrectLevel.H,
                            decoration: PrettyQrDecoration(
                              background: CrowdTokens.dark.bg,
                              // ignore: experimental_member_use
                              shape: PrettyQrShape.custom(
                                PrettyQrSmoothSymbol(
                                  color: warmWhite,
                                  roundFactor: 0.75,
                                ),
                                finderPattern: PrettyQrSmoothSymbol(
                                  color: finderColor,
                                  roundFactor: 1.0,
                                ),
                              ),
                              image: const PrettyQrDecorationImage(
                                image: AssetImage(
                                  'assets/icons/crowd_mark_1024.png',
                                ),
                                position:
                                    PrettyQrDecorationImagePosition.embedded,
                                scale: 0.18,
                                padding: EdgeInsets.all(3),
                                clipper: PrettyQrCircleClipper(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: CrowdTokens.s16),
                  child: TextButton.icon(
                    onPressed: () => unawaited(_shareInviteLink(ctx)),
                    style: TextButton.styleFrom(
                      foregroundColor: t.textMuted,
                      minimumSize: const Size(0, CrowdTokens.minTarget),
                      padding: const EdgeInsets.symmetric(
                        horizontal: CrowdTokens.s16,
                      ),
                    ),
                    icon: const Icon(Icons.ios_share_rounded, size: 18),
                    label: Text(
                      l10n.shareLink,
                      style: CrowdTokens.body.copyWith(color: t.text),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      try {
        await ScreenBrightness().resetApplicationScreenBrightness();
      } catch (_) {}
      if (mounted) setState(() => _qrOpen = false);
    }
  }
}

/// The Wi-Fi mark — a dot and two arcs — with the first [lit] parts, counted
/// from the dot, in [color] and the rest in a quiet grey. One drawing instead
/// of three stock icons, so the three tiers are the same mark filled to a
/// different height, which is what the owner asked to read at a glance.
class _TierGlyph extends StatelessWidget {
  const _TierGlyph({
    super.key,
    required this.lit,
    required this.color,
    required this.size,
  });

  /// 0 (nothing lit) to 3 (dot and both arcs).
  final int lit;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return CustomPaint(
      size: Size.square(size),
      painter: _WifiMarkPainter(
        lit: lit,
        color: color,
        grey: t.textMuted.withValues(alpha: 0.45),
      ),
    );
  }
}

class _WifiMarkPainter extends CustomPainter {
  const _WifiMarkPainter({
    required this.lit,
    required this.color,
    required this.grey,
  });

  final int lit;
  final Color color;
  final Color grey;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final origin = Offset(size.width / 2, size.height * 0.80);
    Color part(int i) => i < lit ? color : grey;

    canvas.drawCircle(origin, s * 0.10, Paint()..color = part(0));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.12
      ..strokeCap = StrokeCap.round;
    // A quarter circle each, opening upwards around the dot.
    for (final (i, r) in [(1, 0.36), (2, 0.62)]) {
      canvas.drawArc(
        Rect.fromCircle(center: origin, radius: s * r),
        -3 * pi / 4,
        pi / 2,
        false,
        stroke..color = part(i),
      );
    }
  }

  @override
  bool shouldRepaint(_WifiMarkPainter old) =>
      old.lit != lit || old.color != color || old.grey != grey;
}

/// The network badge: the tier's Wi-Fi mark, breathing while the link is
/// being probed or the room is coming up. It replaced a bare 20 dp glyph on the card's top line that read
/// as decoration rather than as a state (owner, 2026-10-02). It presses like
/// the other controls on the page, because it opens a sheet.
class _SignalBadge extends StatefulWidget {
  const _SignalBadge({
    required this.lit,
    required this.color,
    required this.busy,
    required this.label,
    required this.onTap,
  });

  final int lit;
  final Color color;
  final bool busy;
  final String label;
  final VoidCallback onTap;

  @override
  State<_SignalBadge> createState() => _SignalBadgeState();
}

class _SignalBadgeState extends State<_SignalBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool _motionOff = false;
  double _scale = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motionOff = MediaQuery.of(context).disableAnimations;
    _syncBreath();
  }

  @override
  void didUpdateWidget(_SignalBadge old) {
    super.didUpdateWidget(old);
    _syncBreath();
  }

  void _syncBreath() {
    final wanted = widget.busy && !_motionOff;
    if (wanted && !_breath.isAnimating) {
      _breath.repeat();
    } else if (!wanted && _breath.isAnimating) {
      _breath
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _scale = 0.9),
        onTapUp: (_) {
          setState(() => _scale = 1);
          widget.onTap();
        },
        onTapCancel: () => setState(() => _scale = 1),
        child: SizedBox.square(
          dimension: CrowdTokens.minTarget,
          child: AnimatedScale(
            scale: _scale,
            duration: CrowdTokens.fast,
            curve: CrowdTokens.standard,
            // The glyph alone, no disc or ring around it (owner,
            // 2026-10-02). While busy it breathes between full and faint.
            child: AnimatedBuilder(
              animation: _breath,
              builder: (context, child) => Opacity(
                opacity: _breath.isAnimating
                    ? 0.35 + 0.65 * (0.5 + 0.5 * cos(_breath.value * 2 * pi))
                    : 1,
                child: child,
              ),
              child: Center(
                child: AnimatedSwitcher(
                  duration: CrowdTokens.medium,
                  child: _TierGlyph(
                    key: ValueKey((widget.lit, widget.color)),
                    lit: widget.lit,
                    color: widget.color,
                    size: 28,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The name-and-icon sheet. Pops its result rather than writing through a
/// callback, so nothing it holds outlives it.
class _EditShowSheet extends StatefulWidget {
  const _EditShowSheet({required this.name, required this.seed});

  final String name;
  final String seed;

  @override
  State<_EditShowSheet> createState() => _EditShowSheetState();
}

class _EditShowSheetState extends State<_EditShowSheet> {
  /// Long enough for any real show name, short enough that a guest's list row
  /// shows it whole and the NAN join ack does not have to cut it.
  static const int _maxName = 24;

  // The whole name selected: the field opens on a generated name, and the
  // first keystroke should replace it, not append to it.
  late final TextEditingController _controller = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);
  final FocusNode _focus = FocusNode();
  late String _seed = widget.seed;
  Animation<double>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_route != null) return;
    _route = ModalRoute.of(context)?.animation;
    _route?.addStatusListener(_focusWhenOpen);
    if (_route == null || _route!.isCompleted) _focus.requestFocus();
  }

  /// The keyboard comes up once the sheet has finished rising, not with it
  /// (owner, 2026-10-02): with `autofocus` the two moved at once and the sheet
  /// rode the keyboard's insets frame by frame mid-slide — the jump the owner
  /// saw when tapping the pencil.
  void _focusWhenOpen(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _route?.removeStatusListener(_focusWhenOpen);
    if (mounted) _focus.requestFocus();
  }

  @override
  void dispose() {
    _route?.removeStatusListener(_focusWhenOpen);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _rollIcon() {
    HapticFeedback.selectionClick();
    setState(() => _seed = DeviceAvatar.randomSeed());
  }

  void _done() => Navigator.pop(context, (name: _controller.text, seed: _seed));

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(CrowdTokens.r8),
      borderSide: BorderSide(color: t.optionCard),
    );

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        // Above the keyboard: the field is focused on open, and a sheet under
        // the keyboard is a sheet with no field.
        padding: EdgeInsets.fromLTRB(
          CrowdTokens.s24,
          CrowdTokens.s24,
          CrowdTokens.s24,
          CrowdTokens.s24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.settingsEditShow,
              style: CrowdTokens.tileTitle.copyWith(color: t.text),
            ),
            const SizedBox(height: CrowdTokens.s16),
            Row(
              children: [
                Semantics(
                  button: true,
                  label: l10n.settingsShowIcon,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _rollIcon,
                    child: Container(
                      padding: const EdgeInsets.all(CrowdTokens.s8),
                      decoration: BoxDecoration(
                        color: Color.lerp(t.bg, t.surface, 0.5),
                        borderRadius: BorderRadius.circular(CrowdTokens.r8),
                      ),
                      // A new icon turns in rather than cutting: the roll is
                      // the only feedback the tap has.
                      child: AnimatedSwitcher(
                        duration: CrowdTokens.medium,
                        transitionBuilder: (child, a) => RotationTransition(
                          turns: Tween(begin: 0.75, end: 1.0).animate(a),
                          child: FadeTransition(opacity: a, child: child),
                        ),
                        child: CrowdAvatar(
                          key: ValueKey(_seed),
                          seed: _seed,
                          size: 32,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: CrowdTokens.gap),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    focusNode: _focus,
                    maxLength: _maxName,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _done(),
                    cursorColor: t.text,
                    style: CrowdTokens.body.copyWith(color: t.text),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Color.lerp(t.bg, t.surface, 0.5),
                      hintText: l10n.groupEventName,
                      hintStyle: CrowdTokens.body.copyWith(color: t.textMuted),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: CrowdTokens.s16,
                        vertical: CrowdTokens.s12,
                      ),
                      // The limit is felt at the 24th character, not counted
                      // under the field on every keystroke.
                      counterText: '',
                      border: border,
                      enabledBorder: border,
                      // The field says it has the keyboard: the old focused
                      // border was the resting one.
                      focusedBorder: border.copyWith(
                        borderSide: BorderSide(color: t.text, width: 1.5),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: CrowdTokens.s8),
            Text(
              l10n.settingsShowIconHint,
              style: CrowdTokens.tileMeta.copyWith(color: t.textMuted),
            ),
            const SizedBox(height: CrowdTokens.s24),
            SubpageButton(
              label: l10n.actionDone,
              fillColor: t.accentStart,
              onFillColor: t.onAccentStart,
              onTap: _done,
            ),
          ],
        ),
      ),
    );
  }
}

/// One setting on the card: its name on the left, what it is doing now under
/// that, and the control on the right. The two lines sit tight together — they
/// are one sentence in two weights, not two rows.
class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.label,
    required this.sub,
    required this.trailing,
    required this.onTap,
  });

  final String label;
  final String sub;
  final Widget trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Semantics(
      button: true,
      label: '$label. $sub',
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: CrowdTokens.minTarget),
          padding: const EdgeInsets.symmetric(vertical: CrowdTokens.s4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: CrowdTokens.body.copyWith(
                        color: t.text,
                        fontWeight: FontWeight.w600,
                        height: 1.15,
                      ),
                    ),
                    Text(
                      sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: CrowdTokens.tileMeta.copyWith(
                        color: t.textMuted,
                        height: 1.15,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: CrowdTokens.s12),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}
