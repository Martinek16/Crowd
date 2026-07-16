import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/app_colors.dart';
import '../../core/connectivity_checker.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/di.dart';
import '../../common/app_router.dart';
import '../visualizer/visualizer_screen.dart';
import '../group_mode/group_session.dart';

enum _ConnectionTier { wifi, nan, offline }

class GroupSettingsScreen extends ConsumerStatefulWidget {
  final bool returnToVisualizer;
  final bool returnToSettings;
  /// Event code for this session. Provided by SettingsScreen on first open;
  /// null when opened from VisualizerMenuModal (reuses last known code).
  final String? eventCode;

  /// Pending session config written here before navigating to VisualizerScreen,
  /// cleared in main() on cold start.
  static GroupSession? pendingSession;

  const GroupSettingsScreen({
    super.key,
    this.returnToVisualizer = false,
    this.returnToSettings = false,
    this.eventCode,
  });

  @override
  ConsumerState<GroupSettingsScreen> createState() => _GroupSettingsScreenState();
}

class _GroupSettingsScreenState extends ConsumerState<GroupSettingsScreen>
    with WidgetsBindingObserver {
  late TextEditingController _eventNameController;
  late TextEditingController _pinController;
  final FocusNode _nameFocusNode = FocusNode();
  final FocusNode _pinFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _pinFieldKey = GlobalKey();
  final GlobalKey _securityKey = GlobalKey();
  String _savedPin = '';
  late String _eventCode;
  bool _isLocked = false;
  bool _pinError = false;
  bool _isPublic = true;
  final bool _allowGuestEffects = false;
  _ConnectionTier _connectionTier = _ConnectionTier.wifi;
  bool _connectionLoading = true;
  int _maxGuests = 10; // default cap; raised to 20 by the Celebration easter egg

  // Event icon color — starts teal, cycles on tap.
  Color _eventColor = AppColors.brand;
  static const List<Color> _baseEventColors = [
    Color(0xFF0F7C85), // teal (brand)
    Color(0xFF6C5CE7), // purple
    Color(0xFFE84393), // pink
    Color(0xFF1A8745), // green
    Color(0xFFE07B2A), // orange
    Color(0xFF3B82F6), // blue
    Color(0xFF8B5CF6), // violet
    Color(0xFFC23B3B), // red
  ];

  // Hidden "Celebration" easter egg: exactly 16 taps on the event icon turn
  // the icon + screen title gold and lock the name to "Celebration".
  static const Color _goldColor = Color(0xFFD4A017);
  bool _goldUnlocked = false;
  int _colorTapCount = 0;
  // Taps faster than this are ignored, so mashing skips past the count.
  int _lastTapMs = 0;
  static const int _tapCooldownMs = 240;
  // Confetti burst shown the moment the easter egg unlocks.
  bool _showConfetti = false;
  int _confettiRunId = 0;

  // Page-wide gold theming once the easter egg is unlocked. [_goldAccent]
  // replaces the brand teal on icons/buttons; [_goldHairline] is a thin gold
  // card/divider border (lighter than the event-icon border).
  Color get _goldAccent => _goldUnlocked ? _goldColor : AppColors.brand;
  Color get _goldHairline =>
      _goldUnlocked ? _goldColor.withValues(alpha: 0.40) : Colors.black12;

  // Instance-only — no persistence across opens.
  bool _isNameEdited = false;
  bool _isPinEdited = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Restore the session already in progress so reopening Configure shows the
    // values the user entered before — instead of a fresh, randomized window.
    final existing = ref.read(groupControllerProvider).session ??
        ref.read(pendingGroupSessionProvider) ??
        GroupSettingsScreen.pendingSession;

    _eventCode = existing?.eventCode ?? widget.eventCode ?? _generateFallbackCode();
    _eventNameController = TextEditingController(
      text: existing?.eventName ?? GroupSession.generateEventName(),
    );
    _pinController = TextEditingController(text: existing?.lockPin ?? '');
    if (existing != null) {
      _isPublic = existing.isPublic;
      _isLocked = existing.isLocked;
      _savedPin = existing.lockPin ?? '';
      _maxGuests = existing.maxGuests ?? _maxGuests;
      // Treat a restored name as user-set so it isn't auto-cleared on focus.
      _isNameEdited = true;
    }

    // The Celebration easter egg lives only inside the active session — it is
    // never a permanent global flag. Once the host taps Done the session keeps
    // the CELEBRATION name, so reopening Configure restores the gold styling.
    // Reset the session (leave / start over) and it's gone, so it must be
    // unlocked again — that's what keeps it rare.
    if (existing?.eventName == 'CELEBRATION') {
      _goldUnlocked = true;
      _eventColor = _goldColor;
    } else {
      // Fresh room icon starts on a random palette colour (still tap-cyclable).
      _eventColor = _baseEventColors[Random().nextInt(_baseEventColors.length)];
    }

    _analyzeConnection();

    _nameFocusNode.addListener(() {
      if (_nameFocusNode.hasFocus && !_isNameEdited) {
        _eventNameController.clear();
      }
      if (!_nameFocusNode.hasFocus && _eventNameController.text.isEmpty) {
        _isNameEdited = false;
        _eventNameController.text = GroupSession.generateEventName();
      }
    });

    _pinFocusNode.addListener(() {
      // Rebuild so the scroll physics flips on/off with PIN focus — the page
      // is fixed unless the PIN field is being edited.
      if (mounted) setState(() {});
      if (_pinFocusNode.hasFocus) {
        _savedPin = _pinController.text;
        _pinController.clear();
        // Scroll the Security section to the very top. The scroll room only
        // exists once the keyboard has risen and grown the bottom padding, so
        // wait for the keyboard animation (~280ms) before gliding up — running
        // it earlier leaves too little extent and the section sticks partway.
        Future.delayed(const Duration(milliseconds: 280), () {
          if (!mounted || !_pinFocusNode.hasFocus) return;
          final ctx = _securityKey.currentContext;
          if (ctx != null) {
            Scrollable.ensureVisible(
              // ignore: use_build_context_synchronously
              ctx,
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
              alignment: 0.0,
            );
          }
        });
      } else {
        if (_pinController.text.isEmpty) {
          _pinController.text = _savedPin;
        }
      }
    });

  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-check connection tier when user returns to the app
    if (state == AppLifecycleState.resumed) {
      _checkAndSetTier();
    }
  }

  /// Emergency fallback — should never be reached in normal flow since
  /// SettingsScreen always provides the event code.
  String _generateFallbackCode() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final random = Random();
    return String.fromCharCodes(
      Iterable.generate(6, (_) => chars.codeUnitAt(random.nextInt(chars.length))),
    );
  }

  /// Generates a random 4-digit PIN, avoiding trivially simple combinations.
  String _generatePin() {
    const trivial = {
      '0000', '1111', '2222', '3333', '4444', '5555', '6666', '7777', '8888', '9999',
      '1234', '2345', '3456', '4567', '5678', '6789', '0123',
      '9876', '8765', '7654', '6543', '5432', '4321', '3210',
    };
    final random = Random();
    String pin;
    do {
      pin = List.generate(4, (_) => random.nextInt(10)).join();
    } while (trivial.contains(pin));
    return pin;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _eventNameController.dispose();
    _pinController.dispose();
    _nameFocusNode.dispose();
    _pinFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// Tapping outside the keyboard just closes it WITHOUT committing the edit:
  /// the in-progress PIN reverts to its previous value. To actually keep a new
  /// PIN the user must confirm on the keyboard (which fires onSubmitted).
  void _dismissKeyboardDiscard() {
    if (_pinFocusNode.hasFocus) {
      _pinController.text = _savedPin;
    }
    FocusScope.of(context).unfocus();
  }

  /// Checks connection state once on open — no prompts, no dialogs.
  Future<void> _analyzeConnection() => _checkAndSetTier();

  /// Checks current network state and updates the badge tier.
  Future<void> _checkAndSetTier() async {
    try {
      // Real Wi-Fi/LAN (private IPv4 on wlan/en) — not cellular. UDP broadcast
      // only reaches peers on a shared LAN, so cellular-only must NOT count as
      // the 20-guest WiFi tier.
      final hasWifi = await ConnectivityChecker.hasWifiNetwork();
      if (!mounted) return;
      final tier = hasWifi
          ? _ConnectionTier.wifi
          : Platform.isAndroid
              ? _ConnectionTier.nan
              : _ConnectionTier.offline;
      // Reveal the capacity card immediately — the glyph stage is driven by the
      // connection tier, so no latency probe is needed.
      setState(() {
        _connectionTier = tier;
        _connectionLoading = false;
        // Clamp to effective max for current tier (never below the floor).
        final cap = _effectiveMaxGuests < _minGuests ? _minGuests : _effectiveMaxGuests;
        _maxGuests = _maxGuests.clamp(_minGuests, cap);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _connectionLoading = false);
    }
  }

  static const int _minGuests = 2;

  /// Whether this host has beta ("Help improve Crowd") turned on. Beta hosts get
  /// a slightly higher normal guest cap. Read once — it doesn't change while this
  /// screen is open.
  bool get _betaOn => ref.read(analyticsOptInProvider);

  /// Effective maximum based on connection. The hidden "Celebration" easter egg
  /// ([_goldUnlocked]) raises the WiFi cap to 50; beta hosts get 20, everyone
  /// else 15. NAN stays at its ~8 Wi-Fi Aware hardware limit.
  ///   WiFi:    15 → 20 (beta) → 50 (celebration)
  ///   NAN:      5 → 8  (celebration, hardware ceiling)
  ///   offline:  solo only
  int get _effectiveMaxGuests => switch (_connectionTier) {
    _ConnectionTier.wifi    => _goldUnlocked ? 50 : (_betaOn ? 20 : 15),
    _ConnectionTier.nan     => _goldUnlocked ? 8 : 5,
    _ConnectionTier.offline => 0,
  };

  /// Cap available without the easter egg. Guest counts above this are part of
  /// the unlocked "Celebration" range and are shown in gold.
  int get _normalMaxGuests => switch (_connectionTier) {
    _ConnectionTier.wifi    => _betaOn ? 20 : 15,
    _ConnectionTier.nan     => 5,
    _ConnectionTier.offline => 0,
  };

  void _stepMaxGuests(int dir) {
    if (_connectionTier == _ConnectionTier.offline) return;
    HapticFeedback.selectionClick();
    final next = (_maxGuests + dir).clamp(1, _effectiveMaxGuests);
    setState(() => _maxGuests = next);
  }

  void _showConnectionInfo() {
    final l10n = AppLocalizations.of(context);
    IconData icon;
    Color iconColor;
    String title;
    String capacity;
    String body;
    String? improve;
    // Heading for the tip box. Wi-Fi is already the best tier, so its tip is
    // about keeping sync tight ("Keep it strong") rather than "Connect more".
    String improveLabel = l10n.netImproveLabel;
    bool canRetry;

    switch (_connectionTier) {
      case _ConnectionTier.wifi:
        icon = Icons.wifi_rounded;
        iconColor = const Color(0xFF1A8745);
        title = l10n.netWifi;
        capacity = l10n.capUpToGuests(_effectiveMaxGuests);
        body = l10n.netWifiBody;
        improve = l10n.netWifiImprove; // keep-it-strong tip
        improveLabel = l10n.netKeepStrongLabel;
        canRetry = false;
      case _ConnectionTier.nan:
        icon = Icons.wifi_tethering_rounded;
        iconColor = const Color(0xFFE07B2A);
        title = l10n.netNanTitle;
        capacity = l10n.capUpToGuests(_effectiveMaxGuests);
        body = l10n.netNanBody;
        improve = l10n.netNanImprove;
        canRetry = true;
      case _ConnectionTier.offline:
        icon = Icons.wifi_off_rounded;
        iconColor = const Color(0xFFC23B3B);
        title = l10n.netOfflineTitle;
        capacity = l10n.capSoloOnly;
        body = l10n.netOfflineBody;
        improve = l10n.netOfflineImprove;
        canRetry = true;
    }

    final bottomPadding = MediaQuery.of(context).padding.bottom;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.85,
        ),
        child: SingleChildScrollView(
          child: Padding(
        padding: EdgeInsets.fromLTRB(24, 12, 24, 24 + bottomPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle bar
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black12,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            // Icon + title + capacity
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(icon, size: 22, color: iconColor),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textBody,
                      ),
                    ),
                    Text(
                      capacity,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: iconColor,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 18),
            // How it works
            Text(
              l10n.netHowLabel.toUpperCase(),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: AppColors.textHint,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              body,
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary,
                height: 1.55,
              ),
            ),
            // How to get more guests — only when there's headroom to improve
            if (improve != null) ...[
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: iconColor.withValues(alpha: 0.25)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.trending_up_rounded, size: 16, color: iconColor),
                        const SizedBox(width: 6),
                        Text(
                          improveLabel.toUpperCase(),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: iconColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      improve,
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            if (canRetry) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    // Drop any lingering focus so re-running the check never
                    // lands the cursor in the name/PIN field or pops the keyboard.
                    _nameFocusNode.unfocus();
                    _pinFocusNode.unfocus();
                    FocusManager.instance.primaryFocus?.unfocus();
                    setState(() => _connectionLoading = true);
                    _analyzeConnection();
                  },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 50),
                  ),
                  child: Text(l10n.actionTryAgain),
                ),
              ),
              const SizedBox(height: 8),
            ],
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(ctx),
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                child: Text(l10n.actionGotIt),
              ),
            ),
          ],
        ),
          ),
        ),
      ),
    ).whenComplete(() {
      // Backstop for drag-down / barrier dismissal: any way the sheet closes,
      // clear focus so it never restores the cursor to the name/PIN field.
      if (!mounted) return;
      _nameFocusNode.unfocus();
      _pinFocusNode.unfocus();
      FocusManager.instance.primaryFocus?.unfocus();
    });
  }

  Widget _buildConnectionCapacity() {
    final l10n = AppLocalizations.of(context);
    if (_connectionLoading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.groupCapacity,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _goldHairline),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Text(
                  l10n.netConnectingBest,
                  style: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    IconData icon;
    String label;
    String capacity;

    // A 3-stage curved Wi-Fi-arc glyph: the "stage" tracks the connection tier,
    // The glyph stage tracks the connection tier, not a flaky RTT read, so being
    // on Wi-Fi always reads as full arcs. Full arcs = Wi-Fi (best), two arcs =
    // direct sync, crossed-out = no network (solo).
    switch (_connectionTier) {
      case _ConnectionTier.wifi:
        icon = Icons.wifi_rounded;                       // full arcs
        label = l10n.netWifiConnected;
        capacity = l10n.capUpToGuests(_effectiveMaxGuests);
      case _ConnectionTier.nan:
        icon = Icons.network_wifi_2_bar_rounded;         // two arcs
        label = l10n.netNoRouterP2p;
        capacity = l10n.capUpToGuests(_effectiveMaxGuests);
      case _ConnectionTier.offline:
        icon = Icons.wifi_off_rounded;                   // no connection
        label = l10n.netNoNetworkDetected;
        capacity = l10n.capSoloOnly;
    }
    // The capacity icon always wears the app's colour (gold once the Celebration
    // easter egg is unlocked); only the glyph changes with the situation.
    final Color iconColor = _goldAccent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.groupCapacity,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _goldHairline),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Connection info row
              GestureDetector(
                onTap: _showConnectionInfo,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Icon(icon, size: 18, color: iconColor),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              capacity,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              label,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: _goldAccent.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.question_mark_rounded,
                          size: 18,
                          color: _goldAccent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Max guests stepper (hidden when offline)
              if (_connectionTier != _ConnectionTier.offline) ...[
                Divider(height: 1, color: _goldHairline),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Icon(Icons.people_outline_rounded, size: 18, color: _goldAccent),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Builder(builder: (ctx) {
                          final l10n = AppLocalizations.of(ctx);
                          final groupState = ref.watch(groupControllerProvider);
                          final isHosting = groupState.hostingStartedAt != null;
                          final guests = groupState.memberCount > 0
                              ? groupState.memberCount - 1
                              : 0;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                l10n.groupMaxGuests,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                isHosting && guests > 0 ? l10n.groupConnected(guests) : l10n.groupLimitJoin,
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                              ),
                            ],
                          );
                        }),
                      ),
                      // − value + stepper
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GestureDetector(
                            onTap: _maxGuests > 1 ? () => _stepMaxGuests(-1) : null,
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0F4F6),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(Icons.remove_rounded, size: 14,
                                color: _maxGuests > 1
                                    ? const Color(0xFF52646B)
                                    : const Color(0xFFBBCDD3),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 36,
                            child: Text(
                              '$_maxGuests',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: _maxGuests > _normalMaxGuests
                                    ? _goldColor
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: _maxGuests < _effectiveMaxGuests ? () => _stepMaxGuests(1) : null,
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0F4F6),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(Icons.add_rounded, size: 14,
                                color: _maxGuests < _effectiveMaxGuests
                                    ? const Color(0xFF52646B)
                                    : const Color(0xFFBBCDD3),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSecuritySection(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.groupSecurity,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        _buildSecurityCard(context),
      ],
    );
  }

  Widget _buildSecurityCard(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _goldHairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Visibility / Private toggle
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  !_isPublic ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                  size: 18,
                  color: _goldAccent,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.groupPrivateEvent,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                      ),
                      Text(
                        !_isPublic
                            ? l10n.groupPrivateDescOn
                            : l10n.groupPrivateDescOff,
                        style: const TextStyle(fontSize: 11, color: AppColors.textHint),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: !_isPublic,
                  activeTrackColor: _goldUnlocked ? _goldColor : AppColors.switchActive,
                  onChanged: (v) {
                    HapticFeedback.selectionClick();
                    setState(() => _isPublic = !v);
                  },
                ),
              ],
            ),
          ),
          Divider(height: 1, color: _goldHairline),
          // Lock with PIN toggle
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  _isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                  size: 18,
                  color: _goldAccent,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.groupLockPin,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                      ),
                      Text(
                        _isLocked ? l10n.groupLockPinDescOn : l10n.groupLockPinDescOff,
                        style: const TextStyle(fontSize: 11, color: AppColors.textHint),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: _isLocked,
                  activeTrackColor: _goldUnlocked ? _goldColor : AppColors.switchActive,
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _isLocked = v;
                        _pinError = false;
                        if (v) {
                          if (_pinController.text.isEmpty) {
                            _pinController.text = _generatePin();
                            _isPinEdited = false;
                          }
                        } else {
                          _pinController.clear();
                        }
                      });
                    },
                ),
              ],
            ),
          ),

          // Animated PIN field
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            child: _isLocked
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Divider(height: 1, color: _goldHairline),
                      Padding(
                        key: _pinFieldKey,
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                        child: TextField(
                          controller: _pinController,
                          focusNode: _pinFocusNode,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => FocusScope.of(context).unfocus(),
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(4),
                          ],
                          textAlign: TextAlign.center,
                          autofocus: !_isPinEdited,
                          onChanged: (v) {
                            setState(() {
                              if (_pinError) _pinError = false;
                              _isPinEdited = true;
                            });
                          },
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: _isPinEdited ? FontWeight.w500 : FontWeight.w400,
                            letterSpacing: 8,
                            color: _pinError
                                ? const Color(0xFFC23B3B)
                                : (_isPinEdited
                                    ? AppColors.textPrimary
                                    : AppColors.textHint),
                          ),
                          decoration: InputDecoration(
                            hintText: '• • • •',
                            hintStyle: const TextStyle(
                              fontSize: 14,
                              letterSpacing: 6,
                              color: Color(0xFFCED4DA),
                            ),
                            filled: true,
                            fillColor: const Color(0xFFF7F9FA),
                            contentPadding: const EdgeInsets.symmetric(vertical: 8),
                            errorText: _pinError ? l10n.groupEnterPinError : null,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: _pinError ? const Color(0xFFC23B3B) : _goldHairline,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: _pinError ? const Color(0xFFC23B3B) : _goldHairline,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: _pinError
                                    ? const Color(0xFFC23B3B)
                                    : Theme.of(context).colorScheme.primary,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }


  Future<void> _showQrDialog() async {
    final l10n = AppLocalizations.of(context);
    final url = 'https://crowdapp.live/join/$_eventCode';
    final subject = _eventNameController.text.trim().isEmpty
        ? l10n.shareSubject
        : _eventNameController.text.trim();

    // Boost brightness only while the QR sheet is open so it scans easily;
    // restored on dismiss. Everywhere else the user's own brightness stays.
    try { await ScreenBrightness().setApplicationScreenBrightness(1.0); } catch (_) {}
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final bottomPadding = MediaQuery.of(ctx).padding.bottom;
        return Padding(
          padding: EdgeInsets.only(bottom: bottomPadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Handle bar
              Container(
                margin: const EdgeInsets.only(top: 12),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              // Header row
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.groupInviteFriends,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            l10n.groupInviteFriendsDesc,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textHint,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                      iconSize: 20,
                      color: AppColors.textHint,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              // QR code — larger, centered
              GestureDetector(
                onTap: () {
                  Navigator.pop(ctx);
                  SharePlus.instance.share(ShareParams(
                    text: '${l10n.shareBody}\n$url',
                    subject: subject,
                  ));
                },
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.07),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: SizedBox(
                    width: 300,
                    height: 300,
                    child: PrettyQrView.data(
                      data: url,
                      errorCorrectLevel: QrErrorCorrectLevel.H,
                      decoration: const PrettyQrDecoration(
                        shape: PrettyQrSmoothSymbol(
                          color: Color(0xFF0F7C85),
                          roundFactor: 0.5,
                        ),
                        image: PrettyQrDecorationImage(
                          image: AssetImage(
                            'assets/icons/transparent/android_launcher_round_96x96.png',
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // Event code — tap to copy
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  Clipboard.setData(ClipboardData(text: _eventCode));
                },
                child: Text(
                  _eventCode,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 2.5,
                    color: AppColors.textHint,
                  ),
                ),
              ),
              const SizedBox(height: 28),
            ],
          ),
        );
      },
    );

    // Restore brightness after sheet dismissed
    try { await ScreenBrightness().resetApplicationScreenBrightness(); } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;

    return Scaffold(
      backgroundColor: AppColors.surface,
      resizeToAvoidBottomInset: false,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _dismissKeyboardDiscard,
        child: Stack(
        children: [
          // Content Area
          SafeArea(
            bottom: false, // Handle bottom padding manually for the button
            child: Column(
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back_ios_new_rounded),
                        color: AppColors.textBody,
                      ),
                      Expanded(
                        child: Text(
                          l10n.groupSetup,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textBody,
                          ),
                        ),
                      ),
                      const SizedBox(width: 40),
                    ],
                  ),
                ),
                
                // Content
                Expanded(
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(context)
                        .copyWith(overscroll: false),
                    child: SingleChildScrollView(
                    controller: _scrollController,
                    // The page is intentionally fixed — scrolling is only
                    // enabled while the PIN field is focused, so the Security
                    // section can lift above the keyboard.
                    physics: _pinFocusNode.hasFocus
                        ? const ClampingScrollPhysics()
                        : const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(20, 4, 20, 160 + keyboardInset),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Event name input
                        Text(
                          l10n.groupEventName,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Event icon — tap to cycle color. While in
                              // Celebration mode a double-tap exits it, so the
                              // host can go back to picking a normal colour.
                              GestureDetector(
                                onDoubleTap: _goldUnlocked
                                    ? () {
                                        unawaited(
                                            HapticFeedback.mediumImpact());
                                        setState(() {
                                          _goldUnlocked = false;
                                          _showConfetti = false;
                                          _colorTapCount = 0;
                                          // Back to a random normal palette colour.
                                          _eventColor = _baseEventColors[
                                              Random().nextInt(
                                                  _baseEventColors.length)];
                                          // Drop the CELEBRATION name so the egg
                                          // doesn't re-light on the next open.
                                          _eventNameController.text =
                                              GroupSession.generateEventName();
                                          _isNameEdited = true;
                                          // Re-clamp guests to the normal cap.
                                          _maxGuests = _maxGuests
                                              .clamp(_minGuests, _effectiveMaxGuests);
                                        });
                                      }
                                    : null,
                                onTap: _goldUnlocked
                                    ? null
                                    : () {
                                        // Ignore taps that arrive too fast —
                                        // mashing then skips past the count and
                                        // the reveal needs deliberate tapping.
                                        final now = DateTime.now()
                                            .millisecondsSinceEpoch;
                                        if (now - _lastTapMs < _tapCooldownMs) {
                                          return;
                                        }
                                        _lastTapMs = now;
                                        unawaited(HapticFeedback.selectionClick());
                                        _colorTapCount++;
                                        // Exactly 16 taps → the gold
                                        // "Celebration" reveal. One short or one
                                        // over just keeps cycling colours.
                                        if (_colorTapCount == 16) {
                                          unawaited(HapticFeedback.heavyImpact());
                                          setState(() {
                                            _goldUnlocked = true;
                                            _eventColor = _goldColor;
                                            _eventNameController.text = 'CELEBRATION';
                                            _isNameEdited = true;
                                            // Unlock the raised capacity ceiling.
                                            _maxGuests = _effectiveMaxGuests;
                                            // Rain gold confetti.
                                            _confettiRunId++;
                                            _showConfetti = true;
                                          });
                                          // No global persistence: the unlock
                                          // only commits to the session when the
                                          // host taps Done (which saves the
                                          // CELEBRATION name). Leaving without
                                          // Done discards it, keeping it rare.
                                          return;
                                        }
                                        final next =
                                            (_baseEventColors.indexOf(_eventColor) + 1) %
                                                _baseEventColors.length;
                                        setState(() => _eventColor = _baseEventColors[next]);
                                      },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 420),
                                  curve: Curves.easeOutCubic,
                                  width: 58,
                                  decoration: BoxDecoration(
                                    // Keep the background airy/translucent — the
                                    // gold border + slightly larger icon do the
                                    // talking, so it reads cool, not a gold blob.
                                    color: _eventColor.withValues(
                                        alpha: _goldUnlocked ? 0.08 : 0.1),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: _goldUnlocked
                                          ? _goldColor
                                          : Colors.black12,
                                      width: _goldUnlocked ? 2 : 1,
                                    ),
                                    boxShadow: _goldUnlocked
                                        ? [
                                            BoxShadow(
                                              color: _goldColor.withValues(alpha: 0.28),
                                              blurRadius: 12,
                                            ),
                                          ]
                                        : null,
                                  ),
                                  padding: EdgeInsets.all(_goldUnlocked ? 8 : 12),
                                  child: ColorFiltered(
                                    colorFilter: ColorFilter.mode(
                                      _eventColor,
                                      BlendMode.srcIn,
                                    ),
                                    child: Image.asset(
                                      'assets/icons/transparent/android_launcher_round_96x96.png',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: TextField(
                                  controller: _eventNameController,
                                  focusNode: _nameFocusNode,
                                  readOnly: _goldUnlocked,
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) => _nameFocusNode.unfocus(),
                                  onChanged: (v) {
                                    if (!_isNameEdited) setState(() => _isNameEdited = true);
                                  },
                                  decoration: InputDecoration(
                                    hintText: l10n.groupEventName,
                                    hintStyle: const TextStyle(
                                      color: Colors.black26,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w400,
                                    ),
                                    filled: true,
                                    fillColor: Colors.white,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide.none,
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(color: _goldHairline),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(
                                        color: Theme.of(context).colorScheme.primary,
                                        width: 1.5,
                                      ),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 18,
                                    ),
                                  ),
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: _goldUnlocked
                                        ? FontWeight.w700
                                        : (_isNameEdited
                                            ? FontWeight.w500
                                            : FontWeight.w400),
                                    color: _goldUnlocked
                                        ? _goldColor
                                        : (_isNameEdited
                                            ? AppColors.textPrimary
                                            : AppColors.textHint),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Capacity (includes max guests stepper)
                        _buildConnectionCapacity(),
                        const SizedBox(height: 20),

                        // Security (lock + visibility)
                        KeyedSubtree(
                          key: _securityKey,
                          child: _buildSecuritySection(context),
                        ),
                        const SizedBox(height: 20),

                        // Invite section
                        Text(
                          l10n.groupInvite,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        GestureDetector(
                          onTap: _showQrDialog,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: _goldHairline),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            child: Row(
                              children: [
                                Icon(Icons.qr_code_rounded, size: 18, color: _goldAccent),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(l10n.groupShowQr, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                                      const SizedBox(height: 1),
                                      Text(l10n.groupShowQrDesc, style: const TextStyle(fontSize: 12, color: AppColors.textHint)),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textHint),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                  ),
                ),
              ],
            ),
          ),


          // Fixed Bottom Button — pinned to the physical bottom. Because the
          // Scaffold uses resizeToAvoidBottomInset:false, the system keyboard
          // simply slides over it (no resize, no pop), so it never appears
          // above the keyboard and can't be mistaken for "confirm PIN/name".
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x00F2EDE3), AppColors.surface],
                  stops: [0.0, 0.55],
                ),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottomPadding),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      if (widget.returnToVisualizer) {
                        Navigator.pop(context);
                      } else if (widget.returnToSettings) {
                        // Validate PIN when locked
                        if (_isLocked && _pinController.text.length != 4) {
                          setState(() => _pinError = true);
                          unawaited(HapticFeedback.lightImpact());
                          return;
                        }
                        final session = GroupSession(
                          roomId: 'room_$_eventCode',
                          role: VisualizerRole.host,
                          eventCode: _eventCode,
                          eventName: _eventNameController.text.isEmpty
                              ? 'Party $_eventCode'
                              : _eventNameController.text,
                          isPublic: _isPublic,
                          isLocked: _isLocked,
                          lockPin: _isLocked ? _pinController.text : null,
                          maxGuests: _maxGuests,
                          allowGuestEffects: _allowGuestEffects,
                        );
                        GroupSettingsScreen.pendingSession = session;
                        // Restart hosting with updated session config
                        final nav = Navigator.of(context);
                        await ref.read(groupControllerProvider.notifier).startHosting(session);
                        nav.pop();
                      } else {
                        final navigator = Navigator.of(context);

                        // Validate PIN when locked
                        if (_isLocked && _pinController.text.length != 4) {
                          setState(() => _pinError = true);
                          unawaited(HapticFeedback.lightImpact());
                          return;
                        }

                        // Create session
                        final session = GroupSession(
                          roomId: 'room_$_eventCode',
                          role: VisualizerRole.host,
                          eventCode: _eventCode,
                          eventName: _eventNameController.text.isEmpty
                              ? 'Party $_eventCode'
                              : _eventNameController.text,
                          isPublic: _isPublic,
                          isLocked: _isLocked,
                          lockPin: _isLocked ? _pinController.text : null,
                          maxGuests: _maxGuests,
                          allowGuestEffects: _allowGuestEffects,
                        );

                        // Start hosting via controller
                        await ref.read(groupControllerProvider.notifier).startHosting(session);

                        // Navigate to visualizer screen as host
                        unawaited(navigator.push(
                          appRoute(VisualizerScreen(role: VisualizerRole.host, session: session)),
                        ));
                      }
                    },
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 54),
                      backgroundColor: _goldUnlocked ? _goldColor : null,
                    ),
                    child: Text(
                      widget.returnToVisualizer
                          ? l10n.actionApply
                          : widget.returnToSettings
                              ? l10n.actionDone
                              : l10n.actionStartShow,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Celebration easter-egg: gold confetti rains down once on unlock.
          if (_showConfetti)
            Positioned.fill(
              child: IgnorePointer(
                child: _ConfettiOverlay(
                  key: ValueKey(_confettiRunId),
                  onComplete: () {
                    if (mounted) setState(() => _showConfetti = false);
                  },
                ),
              ),
            ),
        ],
        ),
      ),
    );
  }
}

/// A one-shot gold confetti burst that rains from the top and removes itself
/// via [onComplete]. Self-contained: owns its own ticker and particles.
class _ConfettiOverlay extends StatefulWidget {
  final VoidCallback onComplete;
  const _ConfettiOverlay({super.key, required this.onComplete});

  @override
  State<_ConfettiOverlay> createState() => _ConfettiOverlayState();
}

class _ConfettiOverlayState extends State<_ConfettiOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_ConfettiParticle> _particles;

  static const List<Color> _goldShades = [
    Color(0xFFD4A017), // gold
    Color(0xFFF5C84B), // light gold
    Color(0xFFB8860B), // dark gold
    Color(0xFFFFF1C2), // pale champagne
    Color(0xFFFFFFFF), // white sparkle
  ];

  @override
  void initState() {
    super.initState();
    final rnd = Random();
    _particles = List.generate(112, (_) {
      return _ConfettiParticle(
        startX: rnd.nextDouble(),
        color: _goldShades[rnd.nextInt(_goldShades.length)],
        size: 6 + rnd.nextDouble() * 8,
        delay: rnd.nextDouble() * 0.4,
        fallFactor: 0.6 + rnd.nextDouble() * 0.5,
        swayAmp: 12 + rnd.nextDouble() * 26,
        swayCycles: 1.0 + rnd.nextDouble() * 2.0,
        swayPhase: rnd.nextDouble() * pi * 2,
        rotSpeed: (rnd.nextDouble() - 0.5) * 12,
        wide: rnd.nextBool(),
      );
    });
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3800),
    )..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onComplete();
      });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _ConfettiPainter(_particles, _controller),
      ),
    );
  }
}

class _ConfettiParticle {
  final double startX; // 0..1 fraction of width
  final Color color;
  final double size;
  final double delay; // 0..1 fraction of timeline before it starts falling
  final double fallFactor;
  final double swayAmp;
  final double swayCycles;
  final double swayPhase;
  final double rotSpeed;
  final bool wide;

  const _ConfettiParticle({
    required this.startX,
    required this.color,
    required this.size,
    required this.delay,
    required this.fallFactor,
    required this.swayAmp,
    required this.swayCycles,
    required this.swayPhase,
    required this.rotSpeed,
    required this.wide,
  });
}

class _ConfettiPainter extends CustomPainter {
  final List<_ConfettiParticle> particles;
  final Animation<double> progress;
  _ConfettiPainter(this.particles, this.progress) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final paint = Paint();
    for (final p in particles) {
      // Per-particle normalized progress after its delay.
      final local = ((t - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final travel = size.height + p.size * 2;
      final y = -p.size + local * travel * p.fallFactor;
      final x = p.startX * size.width +
          sin(local * p.swayCycles * pi * 2 + p.swayPhase) * p.swayAmp;
      // Fade out over the last 25% of the fall.
      final opacity = local < 0.75 ? 1.0 : (1.0 - (local - 0.75) / 0.25);
      paint.color = p.color.withValues(alpha: opacity.clamp(0.0, 1.0));

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(local * p.rotSpeed);
      final w = p.wide ? p.size : p.size * 0.5;
      final h = p.wide ? p.size * 0.5 : p.size;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: w, height: h),
          const Radius.circular(1.5),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) => false;
}
