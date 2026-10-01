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
import '../../app/di.dart';
import '../../common/app_router.dart';
import '../../common/color_safety.dart';
import '../../common/crowd_avatar.dart';
import '../../common/crowd_tokens.dart';
import '../../common/show_card.dart';
import '../../common/models.dart';
import '../../core/analytics.dart';
import '../../core/connectivity_checker.dart';
import '../../core/device/device_avatar.dart';
import '../../core/permissions_service.dart';
import '../group_mode/group_session.dart';
import '../group_mode/group_state.dart';
import '../home/widgets/home_pages.dart';
import '../home/widgets/home_tiles.dart';
import '../visualizer/visualizer_screen.dart';
import 'setup_cards.dart';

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
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});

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
const int hostMaxGuests = 20;

/// The ceiling the Celebration easter egg unlocks. The egg has no UI of its
/// own any more — this is the one thing it still changes.
const int celebrationMaxGuests = 50;

/// The characters a join code may contain. 0/O, 1/I and L are left out — they
/// are the pairs a guest mistypes off a screen held up across a room.
const String joinCodeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

/// A 6-character room code, from an alphabet with no 0/O, 1/I or L in it: the
/// code is read off one phone's screen and typed into another's, and those are
/// the pairs that get read wrong.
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

  /// The show's name. A plain field rather than a controller: the page has no
  /// text input on it — the name and the icon are edited in a sheet.
  late String _showName;

  /// This phone's avatar seed, for the card the host sees and the beacon the
  /// guests read. Loaded once; null for the frame before it arrives.
  String? _avatarSeed = DeviceAvatar.cachedSeed;

  /// How good the room is for a show right now: a real LAN carries a crowd, a
  /// direct NAN link carries a handful, and neither carries anybody. Probed on
  /// open and on resume — never mid-edit, so the badge cannot change under a
  /// finger that is doing something else.
  _Signal _signal = _Signal.unknown;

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

  /// Guests may pick their own effect; the palette still follows the host.
  /// Carried to guests in the join ack and in every settings sync.
  bool _allowGuestEffects = false;

  /// A group field changed after hosting had already started, so Start has to
  /// re-host with the new config before it navigates.
  bool _configDirty = false;

  bool _isStarting = false;

  /// The invite sheet is open, so the screen is at full brightness and must
  /// be handed back if the page goes away under it.
  bool _qrOpen = false;

  // ── Celebration easter egg ────────────────────────────────────────────────
  // Sixteen deliberate taps on the event dot. It raises the guest ceiling and
  // is never persisted globally: it lives in the session, so starting over
  // means earning it again.
  static const Color _gold = Color(0xFFD4A017);

  static const List<Color> _eventColors = [
    Color(0xFF0F7C85), // teal
    Color(0xFF6C5CE7), // purple
    Color(0xFFE84393), // pink
    Color(0xFF1A8745), // green
    Color(0xFFE07B2A), // orange
    Color(0xFF3B82F6), // blue
    Color(0xFF8B5CF6), // violet
    Color(0xFFC23B3B), // red
  ];
  static const int _tapCooldownMs = 240;
  Color _eventColor = _eventColors.first;
  bool _goldUnlocked = false;
  int _colorTaps = 0;
  int _lastTapMs = 0;
  bool _showConfetti = false;
  int _confettiRun = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // A session already in progress wins over anything cached: reopening Setup
    // while hosting must show the room the guests are actually in. Only the
    // fields the screen still offers are read back — a session saved by an
    // older build may carry a PIN or a guest cap, and both are ignored rather
    // than migrated, which is what keeps that build's users from crashing into
    // controls that no longer exist.
    final existing =
        ref.read(groupControllerProvider).session ??
        ref.read(pendingGroupSessionProvider);
    _eventCode = existing?.eventCode ?? generateJoinCode();
    _showName = existing?.eventName ?? GroupSession.generateEventName();
    if (existing != null) _allowGuestEffects = existing.allowGuestEffects;
    if (existing?.eventName == 'CELEBRATION') {
      _goldUnlocked = true;
      _eventColor = _gold;
    } else {
      _eventColor = _eventColors[Random().nextInt(_eventColors.length)];
    }

    _loadOrCreateCode();
    _checkSignal();
    if (_avatarSeed == null) {
      DeviceAvatar.seed().then((seed) {
        if (mounted) setState(() => _avatarSeed = seed);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Analytics.setupViewed();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkSignal();
  }

  Future<void> _checkSignal() async {
    // Real Wi-Fi/LAN (a private IPv4 on wlan/en), not cellular: UDP broadcast
    // only reaches peers on a shared LAN, so a cellular-only phone is not the
    // strong case however many bars the system shows.
    try {
      final hasWifi = await ConnectivityChecker.hasWifiNetwork();
      final ssid = hasWifi ? await ConnectivityChecker.currentSsid() : null;
      if (!mounted) return;
      setState(() {
        _signal = hasWifi
            ? _Signal.lan
            : (Platform.isAndroid ? _Signal.direct : _Signal.none);
        _ssid = ssid;
      });
    } catch (_) {
      if (mounted) setState(() => _signal = _Signal.none);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // The invite panel boosts the screen; leaving the page with it open must
    // not leave the phone at full brightness for the rest of the night.
    if (_qrOpen) {
      unawaited(ScreenBrightness().resetApplicationScreenBrightness());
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

  /// A fresh code and name for a new event — every time the toggle goes on, so
  /// a guest list never carries over from the last party.
  Future<void> _refreshCode() async {
    setState(() {
      _eventCode = generateJoinCode();
      _showName = GroupSession.generateEventName();
    });
    await _persistCode();
  }

  // ── Hosting ───────────────────────────────────────────────────────────────

  GroupSession _session() => GroupSession(
    roomId: 'room_$_eventCode',
    role: VisualizerRole.host,
    eventCode: _eventCode,
    eventName: _showName.trim().isEmpty
        ? 'Party $_eventCode'
        : _showName.trim(),
    isPublic: true,
    allowGuestEffects: _allowGuestEffects,
    // Never locked: the PIN was removed from the host UI on 2026-09-28. The
    // field stays on the wire so a guest on an older build still parses a
    // beacon from this one.
    isLocked: false,
    lockPin: null,
    maxGuests: _goldUnlocked ? celebrationMaxGuests : hostMaxGuests,
  );

  Future<void> _startHosting() async {
    await PermissionsService.ensureGroup();
    final micGranted = await _ensureMic();
    if (!micGranted || !mounted) return;
    final session = _session();
    ref.read(pendingGroupSessionProvider.notifier).state = session;
    _configDirty = false;
    await ref.read(groupControllerProvider.notifier).startHosting(session);
  }

  Future<void> _stopHosting() async {
    ref.read(pendingGroupSessionProvider.notifier).state = null;
    await ref.read(groupControllerProvider.notifier).stop();
  }

  Future<void> _setGroupEnabled(bool enabled) async {
    final notifier = ref.read(appStateProvider.notifier);
    notifier.setGroupEnabled(enabled);
    if (enabled) {
      notifier.setGroupRole(VisualizerRole.host);
      await _refreshCode();
      if (!mounted) return;
      await _startHosting();
    } else {
      await _stopHosting();
    }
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
    final appState = ref.read(appStateProvider);
    final hosting = appState.groupEnabled;

    setState(() => _isStarting = true);
    final role = hosting ? VisualizerRole.host : VisualizerRole.solo;
    final granted = await _ensureMic();
    if (!granted) {
      if (mounted) setState(() => _isStarting = false);
      return;
    }

    GroupSession? session;
    if (hosting) {
      session = _session();
      final started =
          ref.read(groupControllerProvider).hostingStartedAt != null;
      if (!started || _configDirty) {
        ref.read(pendingGroupSessionProvider.notifier).state = session;
        _configDirty = false;
        await ref.read(groupControllerProvider.notifier).startHosting(session);
      }
      await _persistCode();
    }
    if (!mounted) return;
    setState(() => _isStarting = false);

    final colors = resolveColors(appState.settings);
    Analytics.setupCompleted(
      effect: appState.settings.style.name,
      paletteColors: colors.map(colorToHex).join(','),
      role: role.name,
    );
    unawaited(
      Navigator.push(
        context,
        appRoute(VisualizerScreen(role: role, session: session)),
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
  /// host who is somehow still on one — the palette is not persisted, so only
  /// a synced or preset show can be — is moved to Fire & Ice by
  /// [_migrateRetiredPalette] rather than shown a grid with nothing selected.
  static const _paletteOrder = [
    ColorPalette.nature, // Fire & Ice — teal + orange, the default
    ColorPalette.opulence, // Barça — blue + garnet
    ColorPalette.prestige, // Electric — violet + yellow
    ColorPalette.tenderness, // Berry — magenta + lime
    ColorPalette.coral, // Coral — indigo + coral
    ColorPalette.monochrome, // Mono — near-black + cream
  ];

  /// The palettes the grid no longer offers, and what a host on one lands on.
  static const _retiredPalettes = {
    ColorPalette.energy,
    ColorPalette.sunset,
    ColorPalette.aurora,
  };

  void _migrateRetiredPalette(ColorPalette current) {
    if (!_retiredPalettes.contains(current)) return;
    // After the frame: this runs out of build, and setting a provider there
    // is what the framework forbids.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_retiredPalettes.contains(
        ref.read(appStateProvider).settings.palette,
      )) {
        return;
      }
      ref.read(appStateProvider.notifier).setPalette(ColorPalette.nature);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    final appState = ref.watch(appStateProvider);
    final settings = appState.settings;
    _migrateRetiredPalette(settings.palette);

    final groupState = ref.watch(groupControllerProvider);
    final sharing = appState.groupEnabled;
    final online =
        sharing &&
        groupState.hostingStartedAt != null &&
        groupState.status == GroupConnectionStatus.connected &&
        groupState.session != null;
    final joined = online ? (groupState.memberCount - 1).clamp(0, 999) : 0;

    return Stack(
      children: [
        CrowdSubpage(
          title: l10n.settingsSetup,
          contentGap: CrowdTokens.s4,
          // Start sits lower than a page-level action: it is the last thing
          // before the gesture bar and nothing follows it.
          bottomActionGap: CrowdTokens.s4,
          bottomAction: _bottomBar(sharing: sharing, joined: joined),
          children: [
            // Colour first, effect second: the effect previews are drawn in
            // the palette, so choosing the palette afterwards changes four
            // illustrations the host has just compared. This way each choice
            // only ever changes what is below it.
            SubpageSection(l10n.settingsColorPalette, rule: false, dense: true),
            _paletteGrid(settings),
            const SizedBox(height: CrowdTokens.s16),
            SubpageSection(l10n.settingsEffectStyle, rule: false, dense: true),
            _effectRow(settings),
            if (settings.style == EffectStyle.flash)
              Padding(
                padding: const EdgeInsets.only(top: CrowdTokens.s8),
                child: Text(
                  l10n.settingsFlashNote,
                  style: CrowdTokens.tileMeta.copyWith(color: t.textMuted),
                ),
              ),
            const SizedBox(height: CrowdTokens.s16),
            SubpageSection(l10n.settingsGroupMode, rule: false, dense: true),
            _sharingBlock(sharing: sharing, online: online, joined: joined),
          ],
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
    );
  }

  /// The four effects, previewed in the palette the show will actually use.
  ///
  /// The preview is a square and the label sits under it, so the row's height
  /// is whatever a quarter of the page is, plus one line. Read off the width
  /// rather than fixed at 104: the page has to hold everything on one screen,
  /// and a 360 dp phone cannot spare the 20 dp the fixed height wasted.
  Widget _effectRow(VisualizerSettings settings) {
    final colors = ColorSafety.toSafeGamutList(resolveColors(settings));
    return LayoutBuilder(
      builder: (context, constraints) {
        final side =
            (constraints.maxWidth - 3 * CrowdTokens.gap) /
            EffectStyle.values.length;
        return SizedBox(
          height: side + _effectLabelHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final style in EffectStyle.values) ...[
                if (style != EffectStyle.values.first)
                  const SizedBox(width: CrowdTokens.gap),
                Expanded(
                  child: EffectCard(
                    effectStyle: style,
                    isSelected: settings.style == style,
                    colors: colors,
                    onTap: () {
                      HapticFeedback.selectionClick();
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

  /// One line of [CrowdTokens.tileMeta] plus the gap over it — what [EffectCard]
  /// puts under its preview.
  static const double _effectLabelHeight = 18 + CrowdTokens.s4;

  /// Six palettes and Custom, two rows of four equal cells. Custom sits in the
  /// last one, far right on the second row, and the cell before it is left
  /// empty rather than stretching Custom over it: every tile is the same size,
  /// so no swatch looks more important than another.
  ///
  /// A grid, not the one 40 dp line it was for a day: at a ninth of the page
  /// each swatch was too small to read its two colours, which is the only
  /// thing the tile has to do.
  ///
  /// Flash drives the torch, not the screen, so the palette has nothing to do
  /// while it is selected — the grid dims and stops taking taps rather than
  /// disappearing, so the page does not reflow under the finger.
  Widget _paletteGrid(VisualizerSettings settings) {
    final isFlash = settings.style == EffectStyle.flash;
    // Row by row, four cells each; null is the empty cell before Custom.
    final cells = <ColorPalette?>[
      ..._paletteOrder,
      for (var i = _paletteOrder.length; i < 7; i++) null,
      ColorPalette.custom,
    ];
    return IgnorePointer(
      ignoring: isFlash,
      child: Opacity(
        opacity: isFlash ? 0.45 : 1,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // A quarter of the row, at the 1.35 aspect the owner picked on
            // 2026-09-28.
            final side = (constraints.maxWidth - 3 * CrowdTokens.gap) / 4;
            final height = side / 1.35;
            Widget row(int from) => SizedBox(
              height: height,
              child: Row(
                children: [
                  for (var i = from; i < from + 4; i++) ...[
                    if (i > from) const SizedBox(width: CrowdTokens.gap),
                    SizedBox(
                      width: side,
                      child: cells[i] == null
                          ? null
                          : _paletteTile(settings, cells[i]!),
                    ),
                  ],
                ],
              ),
            );
            return Column(
              children: [
                row(0),
                const SizedBox(height: CrowdTokens.gap),
                row(4),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _paletteTile(VisualizerSettings settings, ColorPalette palette) {
    final isSelected = settings.palette == palette;
    if (palette == ColorPalette.custom) {
      final c1 = settings.customColor1 ?? const Color(0xFFFFFFFF);
      final c2 = settings.customColor2 ?? const Color(0xFFFFFFFF);
      final c3 = settings.customColor3 ?? const Color(0xFFFFFFFF);
      // Darker half left, like every fixed palette — the tables are written
      // that way and the card no longer sorts, so the host's own pair is the
      // one place that still has to be put in order here.
      final pair = ColorSafety.toSafeGamutList([c1, c2])
        ..sort((a, b) => a.computeLuminance().compareTo(b.computeLuminance()));
      return PaletteCard(
        // The custom palette really does render the user's own colours, so
        // gamut-softening them matches the real output exactly.
        colors: pair,
        isSelected: isSelected,
        isCustom: true,
        customSet: settings.customColor1 != null,
        onTap: () {
          HapticFeedback.selectionClick();
          CustomColorPickerSheet.show(
            context,
            color1: c1,
            color2: c2,
            color3: c3,
            onConfirm: (a, b, c) =>
                ref.read(appStateProvider.notifier).setCustomColors(a, b, c),
          );
        },
      );
    }
    return PaletteCard(
      // The output table itself: the swatch is the colour the show draws, bit
      // for bit.
      colors: ColorSafety.toSafeGamutList(paletteColors[palette] ?? const []),
      isSelected: isSelected,
      onTap: () {
        HapticFeedback.selectionClick();
        ref.read(appStateProvider.notifier).setPalette(palette);
        Analytics.paletteChanged(palette: palette.name);
      },
    );
  }

  /// The show, as one card that is always on the page.
  ///
  /// The header is the show and nothing else: avatar, name, a pencil, and —
  /// once the room is up — how good the network is and how many phones are in.
  /// No control sits in it. Everything the host can change is a row under the
  /// hairline, ending with the switch that turns the room on.
  ///
  /// What used to be here and is not any more: the "Guests" heading and the
  /// separate "Let others join" row above the card, the join code, the guest
  /// stepper, the PIN (all 2026-09-28), and the "Visible nearby" switch
  /// (2026-09-30), which is folded into the one Public switch at the bottom.
  Widget _sharingBlock({
    required bool sharing,
    required bool online,
    required int joined,
  }) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    final name = _showName.trim().isEmpty ? _eventCode : _showName.trim();

    return AnimatedSize(
      duration: CrowdTokens.medium,
      curve: CrowdTokens.standard,
      alignment: Alignment.topCenter,
      child: ShowCard(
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
        // Under the name, always: how many are in, or that nobody is. Off, the
        // card is about this phone, so it says so.
        phonesLabel: sharing
            ? l10n.groupPhonesJoined(joined)
            : l10n.groupOnlyYourPhone,
        // The Celebration egg moved off the signal corner onto the avatar
        // (2026-09-28): the signal now opens the network sheet, and sixteen
        // deliberate taps cannot share a target with a modal.
        onAvatarTap: _goldUnlocked ? null : _tapEventDot,
        onAvatarDoubleTap: _goldUnlocked ? _exitCelebration : null,
        // Back in the corner it was in (owner, 2026-09-28): a glyph on the
        // card's own top line, not a row taking 52 dp under the control. It
        // still opens the network sheet, which is where the explanation went.
        trailing: _signalGlyph(online: online, sharing: sharing),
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
            // Rows, not a segmented control (owner, 2026-09-28): the
            // setting's name on the left with its state under it, the control
            // on the right, the way the rest of the app writes a setting.
            //
            // This phone first: the same switch Home's settings page holds,
            // on the same provider and key, so the two cannot disagree.
            _SettingRow(
              label: l10n.settingsMusicBrightness,
              sub: ref.watch(musicBrightnessProvider)
                  ? l10n.showBrightnessMusicSub
                  : l10n.showBrightnessSteadySub,
              trailing: CrowdToggle(
                value: ref.watch(musicBrightnessProvider),
                foreground: t.text,
                knob: t.surface,
              ),
              onTap: () {
                final next = !ref.read(musicBrightnessProvider);
                unawaited(
                  ref
                      .read(sharedPreferencesProvider)
                      .setBool(musicBrightnessKey, next),
                );
                ref.read(musicBrightnessProvider.notifier).state = next;
              },
            ),
            // Then the guests. Always on the page, even while the show is
            // private: it is part of the show's config either way, and a row
            // that appears above the switch would move it under the finger.
            _SettingRow(
              label: l10n.orgDashGuestEffects,
              sub: _allowGuestEffects
                  ? l10n.orgDashGuestEffectsSub
                  : l10n.groupGuestEffectsOffSub,
              trailing: CrowdToggle(
                value: _allowGuestEffects,
                foreground: t.text,
                knob: t.surface,
              ),
              onTap: () =>
                  _editConfig(() => _allowGuestEffects = !_allowGuestEffects),
            ),
            // Last, at the bottom (owner, 2026-09-30): the one switch that
            // decides whether anybody else is in the show at all. Public means
            // phones nearby see the room and can join; off, it is only this
            // phone. It replaced "Let others join" + "Visible nearby", which
            // read as the same switch twice.
            _SettingRow(
              label: l10n.groupPublicLabel,
              sub: sharing ? l10n.groupPublicOnSub : l10n.groupOnlyYourPhone,
              trailing: CrowdToggle(
                value: sharing,
                foreground: _goldUnlocked && sharing ? _gold : t.text,
                knob: t.surface,
              ),
              onTap: () => unawaited(_setGroupEnabled(!sharing)),
            ),
            // The network is said once, in the corner glyph that opens the
            // sheet — the row under it was the same fact a second time. Only
            // what the glyph cannot carry stays here: the beacon has not come
            // up, or it failed.
            if (sharing && _roomTrouble(online: online) != null)
              Padding(
                padding: const EdgeInsets.only(top: CrowdTokens.s8),
                child: Text(
                  _roomTrouble(online: online)!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: CrowdTokens.tileMeta.copyWith(
                    color:
                        ref
                                .read(groupControllerProvider)
                                .errorMessage
                                ?.isNotEmpty ==
                            true
                        ? t.error
                        : t.textMuted,
                  ),
                ),
              ),
          ],
        ),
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
    final t = CrowdTokens.of(context);
    final result = await showModalBottomSheet<({String name, String seed})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r16),
        ),
      ),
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

  /// The network, as one glyph on the card's top line. The colour is the
  /// message; the sheet behind it is the explanation.
  Widget _signalGlyph({required bool online, required bool sharing}) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final (icon, color, label) = _signalFace();
    // Hosting is on but the beacon has not come up: the glyph greys out, which
    // is what the old "Starting…" line said.
    final pending = sharing && !online;

    return Semantics(
      button: true,
      label: '$label. ${l10n.netHowLabel}',
      child: InkWell(
        onTap: () => unawaited(_showNetworkSheet()),
        borderRadius: BorderRadius.circular(CrowdTokens.r8),
        child: Padding(
          padding: const EdgeInsets.all(CrowdTokens.s4),
          child: Icon(
            icon,
            size: 20,
            color: pending ? t.textMuted.withValues(alpha: 0.6) : color,
          ),
        ),
      ),
    );
  }

  /// The one thing the corner glyph cannot carry: the beacon is still coming
  /// up, or it failed. Null when the room is simply fine.
  String? _roomTrouble({required bool online}) {
    final l10n = AppLocalizations.of(context);
    final error = ref.read(groupControllerProvider).errorMessage;
    if (error != null && error.isNotEmpty) return error;
    return online ? null : l10n.groupStatusStarting;
  }

  /// Glyph, colour and one-line name for the current link. On Wi-Fi the SSID is
  /// the name, because "Wi-Fi" is not news and the network's name is.
  (IconData, Color, String) _signalFace() {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return switch (_signal) {
      _Signal.lan => (
        Icons.wifi_rounded,
        const Color(0xFF3BA55C),
        _ssid ?? l10n.netWifiConnected,
      ),
      _Signal.direct => (
        Icons.wifi_tethering_rounded,
        const Color(0xFFD4A017),
        l10n.netNoRouterP2p,
      ),
      _Signal.none => (
        Icons.wifi_off_rounded,
        t.error,
        l10n.netNoNetworkDetected,
      ),
      _Signal.unknown => (
        Icons.wifi_rounded,
        t.textMuted,
        l10n.netConnectingBest,
      ),
    };
  }

  /// What this link can do, and what would make it better.
  ///
  /// The copy has been in the ARBs for all nine locales since the network
  /// explainer was first written; this is the screen that finally asks for it.
  Future<void> _showNetworkSheet() async {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    unawaited(HapticFeedback.selectionClick());

    final (icon, color, _) = _signalFace();
    final (title, body, improveLabel, improve) = switch (_signal) {
      _Signal.lan => (
        _ssid ?? l10n.netWifi,
        l10n.netWifiBody,
        l10n.netKeepStrongLabel,
        l10n.netWifiImprove,
      ),
      _Signal.direct => (
        l10n.netNanTitle,
        l10n.netNanBody,
        l10n.netImproveLabel,
        l10n.netNanImprove,
      ),
      // Still probing: the offline copy is the honest one — nothing has been
      // found yet, and the way out of that is the same way out of offline.
      _ => (
        l10n.netOfflineTitle,
        l10n.netOfflineBody,
        l10n.netImproveLabel,
        l10n.netOfflineImprove,
      ),
    };

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r16),
        ),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(CrowdTokens.s24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(icon, size: 24, color: color),
                  const SizedBox(width: CrowdTokens.s12),
                  Expanded(
                    child: Text(
                      title,
                      style: CrowdTokens.tileLabel.copyWith(color: t.text),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: CrowdTokens.s12),
              Text(body, style: CrowdTokens.body.copyWith(color: t.textMuted)),
              const SizedBox(height: CrowdTokens.s16),
              Text(
                improveLabel,
                style: CrowdTokens.tileMeta.copyWith(
                  color: t.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: CrowdTokens.s4),
              Text(
                improve,
                style: CrowdTokens.body.copyWith(color: t.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The height the subpage reserves for its pinned action, and therefore the
  /// height this bar must declare for itself.
  static const double _barHeight = 52;

  /// The pinned action, and — while sharing is on — the way into the invite
  /// sheet beside it.
  Widget _bottomBar({required bool sharing, required int joined}) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    final start = SubpageButton(
      label: l10n.actionStartShow,
      busy: _isStarting,
      // The same terracotta as Home's Start card: the two are the same button,
      // one screen apart.
      fillColor: _goldUnlocked ? _gold : t.accentStart,
      onFillColor: _goldUnlocked ? t.text : t.onAccentStart,
      onTap: _start,
    );

    // Start never moves, it only gives up room: the QR tile opens from the
    // left edge of the bar and Start's left edge follows it, which is one
    // motion instead of the cross-fade's two — that faded a whole 52 dp bar
    // out and another in, and the label visibly doubled mid-way.
    //
    // The tile keeps its own 1/5 width behind the clip while the slot grows,
    // so the glyph never squashes; it fades and settles in from 0.85 on the
    // same curve the slot uses.
    // Measured off the window, not with a LayoutBuilder: this bar is the
    // subpage's pinned action, laid out inside a Positioned in a Stack, and a
    // LayoutBuilder there re-entered its own layout —
    // `'!_debugDoingThisLayout': is not true`. The slot is arithmetic anyway:
    // the page pins the bar 16 dp from each edge.
    final barWidth =
        MediaQuery.sizeOf(context).width - 2 * CrowdTokens.s16;
    final slot = (barWidth - CrowdTokens.gap) / 5 + CrowdTokens.gap;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: sharing ? 1 : 0),
      duration: CrowdTokens.medium,
      curve: CrowdTokens.enter,
      // The bar's own height, stated: it hangs in a `Positioned` with no
      // bottom-up constraint, and the OverflowBox inside sizes itself to the
      // biggest height it is allowed — which, unstated, is infinity. That is
      // the "RenderFlex was given an infinite size" the device logged.
      builder: (context, v, child) => SizedBox(
        height: _barHeight,
        child: Row(
          children: [
            // Never taken out of the tree, only clipped to nothing: the tile
            // carries a Tooltip, and a Tooltip whose element is deactivated
            // while its overlay still has dependents trips the framework's
            // `_dependents.isEmpty` assertion. Width 0 is the "not there"
            // state, and IgnorePointer is what makes it untappable.
            SizedBox(
              width: slot * v,
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.centerLeft,
                  minWidth: slot,
                  maxWidth: slot,
                  // Stated for the same reason the bar's height is: an
                  // OverflowBox takes the biggest size it is allowed.
                  minHeight: _barHeight,
                  maxHeight: _barHeight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: CrowdTokens.gap),
                    child: IgnorePointer(
                      ignoring: v < 0.5,
                      child: Opacity(
                        opacity: v.clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: 0.85 + 0.15 * v,
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(child: start),
          ],
        ),
      ),
      // Built once: the tile does not depend on the animation's value, only on
      // the slot it is being revealed through.
      child: _InviteButton(
        label: l10n.groupInvite,
        onTap: () => unawaited(_showInviteSheet()),
      ),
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

  /// Copy the join code, and say so — the tap has no other visible result.
  void _copyCode() {
    final l10n = AppLocalizations.of(context);
    unawaited(HapticFeedback.selectionClick());
    Clipboard.setData(ClipboardData(text: _eventCode));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.groupCodeCopied),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ── Panels ───────────────────────────────────────────────────────────────

  String get _joinUrl => 'https://crowdapp.live/join/$_eventCode';

  /// The QR a guest scans, in the app's own sheet — the same surface every
  /// confirmation uses. It was a panel on the page for one revision; a code
  /// meant to be held up to someone else's camera wants the screen, not a
  /// third of it. Full brightness while the sheet is up, the user's own
  /// brightness back when it closes.
  Future<void> _showInviteSheet() async {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final name = _showName.trim();

    setState(() => _qrOpen = true);
    try {
      await ScreenBrightness().setApplicationScreenBrightness(1.0);
    } catch (_) {}
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r16),
        ),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(CrowdTokens.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.settingsInviteGuests,
                style: CrowdTokens.tileTitle.copyWith(color: t.text),
              ),
              Text(
                l10n.groupInviteFriendsDesc,
                style: CrowdTokens.tileMeta.copyWith(color: t.textMuted),
              ),
              const SizedBox(height: CrowdTokens.s16),
              // The block is as wide as the sheet allows: it is scanned from
              // across a room, and every millimetre counts there.
              LayoutBuilder(
                builder: (context, constraints) {
                  final side = constraints.maxWidth.clamp(0.0, 320.0);
                  return GestureDetector(
                    onTap: () => _shareInvite(ctx, name),
                    child: Container(
                      width: side,
                      padding: const EdgeInsets.all(CrowdTokens.s16),
                      decoration: BoxDecoration(
                        color: t.bg,
                        borderRadius: BorderRadius.circular(CrowdTokens.r16),
                      ),
                      child: SizedBox(
                        height: side - 2 * CrowdTokens.s16,
                        child: PrettyQrView.data(
                          data: _joinUrl,
                          errorCorrectLevel: QrErrorCorrectLevel.H,
                          // No logo in the middle: the centre image costs
                          // error-correction budget and the code is scanned
                          // across a room, where every module counts.
                          decoration: PrettyQrDecoration(
                            shape: PrettyQrSmoothSymbol(
                              color: _goldUnlocked ? _gold : t.text,
                              roundFactor: 0.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: CrowdTokens.s12),
              GestureDetector(
                onTap: _copyCode,
                child: Text(
                  _eventCode,
                  // Full ink, not muted: this is the thing a guest reads off
                  // the screen when the camera will not cooperate.
                  style: CrowdTokens.tileTitle.copyWith(
                    color: _goldUnlocked ? _gold : t.text,
                    letterSpacing: 4,
                  ),
                ),
              ),
              const SizedBox(height: CrowdTokens.s16),
              // The share was a tap on the QR and nothing said so.
              SubpageButton(
                label: l10n.actionShare,
                icon: Icons.ios_share_rounded,
                fillColor: t.accentStart,
                onFillColor: t.onAccentStart,
                onTap: () => _shareInvite(ctx, name),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      await ScreenBrightness().resetApplicationScreenBrightness();
    } catch (_) {}
    if (mounted) setState(() => _qrOpen = false);
  }

  /// Close the sheet, then hand the link to the system share sheet.
  void _shareInvite(BuildContext sheetContext, String name) {
    final l10n = AppLocalizations.of(context);
    Navigator.pop(sheetContext);
    SharePlus.instance.share(
      ShareParams(
        text: '${l10n.shareBody}\n$_joinUrl',
        subject: name.isEmpty ? l10n.shareSubject : name,
      ),
    );
  }
}

/// The way into the invite sheet, beside Start while sharing is on.
///
/// The glyph alone: at a fifth of the row there is no room for a word, and a
/// QR code is the one icon on this page nobody has to be taught. [label] is
/// what a screen reader and a long-press say instead.
class _InviteButton extends StatelessWidget {
  const _InviteButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          borderRadius: BorderRadius.circular(CrowdTokens.r8),
          child: Container(
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.optionCard,
              borderRadius: BorderRadius.circular(CrowdTokens.r8),
            ),
            child: Icon(Icons.qr_code_rounded, size: 32, color: t.text),
          ),
        ),
      ),
    );
  }
}

/// How good the room is for a show.
///
/// Three states and no more: a LAN carries a crowd, a direct Wi-Fi Aware link
/// carries a handful, and neither carries anybody. Drawn by `_signalRow` /
/// `_signalFace` in the card's footer — it used to be a bare glyph in the
/// card's corner, where there was no room to name the network.
enum _Signal { unknown, lan, direct, none }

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
  late final TextEditingController _controller = TextEditingController(
    text: widget.name,
  );
  late String _seed = widget.seed;

  @override
  void dispose() {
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
      child: Padding(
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
                      child: CrowdAvatar(seed: _seed, size: 32),
                    ),
                  ),
                ),
                const SizedBox(width: CrowdTokens.gap),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    autofocus: true,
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
                      border: border,
                      enabledBorder: border,
                      focusedBorder: border,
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
                      maxLines: 1,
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
