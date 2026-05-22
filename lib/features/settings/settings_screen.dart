import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/permissions_service.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../app/di.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../common/models.dart';
import '../../common/app_state.dart' show AppStateData;
import '../../common/responsive.dart';
import '../../common/color_palettes.dart';
import '../visualizer/visualizer_screen.dart';
import '../group_mode/group_state.dart';
import '../group_mode/group_session.dart';
import 'group_settings_screen.dart';
import '../../core/analytics.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  final bool returnToVisualizer;

  const SettingsScreen({
    super.key,
    this.returnToVisualizer = false,
  });

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _isStarting = false;
  bool _visible = false;
  final ScrollController _scrollController = ScrollController();
  // Session-stable event code. Persisted in SharedPreferences for 4 hours so
  // the code stays consistent even if the user backs out and reopens settings.
  String? _sessionEventCode;

  static const _codeKey = 'session_event_code';
  static const _codeAgeKey = 'session_event_code_age';
  static const Duration _codeTtl = Duration(hours: 4);

  static String _generateSessionCode() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final random = Random();
    return String.fromCharCodes(
      Iterable.generate(6, (_) => chars.codeUnitAt(random.nextInt(chars.length))),
    );
  }

  @override
  void initState() {
    super.initState();
    // Generate synchronously as fallback, then replace with persisted code async.
    _sessionEventCode = _generateSessionCode();
    _loadOrCreateSessionCode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _visible = true);
      if (!widget.returnToVisualizer) {
        // Clear any leftover group session from previous start flow.
        ref.read(pendingGroupSessionProvider.notifier).state = null;
      }
    });
  }

  /// Load a persisted session code if it's still within TTL, otherwise
  /// save the freshly generated one for future opens this session.
  Future<void> _loadOrCreateSessionCode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final age = prefs.getInt(_codeAgeKey) ?? 0;
      final codeAge = Duration(milliseconds: DateTime.now().millisecondsSinceEpoch - age);
      final saved = prefs.getString(_codeKey);
      if (saved != null && saved.length == 6 && codeAge < _codeTtl) {
        if (mounted) setState(() => _sessionEventCode = saved);
      } else {
        // Current code is fresh — persist it
        await prefs.setString(_codeKey, _sessionEventCode!);
        await prefs.setInt(_codeAgeKey, DateTime.now().millisecondsSinceEpoch);
      }
    } catch (_) {
      // SharedPreferences unavailable — use in-memory generated code
    }
  }

  /// Generate a brand-new code and overwrite the cache.
  /// Called every time group mode is turned ON so guests always get a fresh code.
  Future<void> _refreshSessionCode() async {
    final fresh = _generateSessionCode();
    if (mounted) setState(() => _sessionEventCode = fresh);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_codeKey, fresh);
      await prefs.setInt(_codeAgeKey, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final appState = ref.watch(appStateProvider);
    final settings = appState.settings;
    final colorScheme = Theme.of(context).colorScheme;

    // Schedule rebuild after 5s to switch "Starting…" → member count
    ref.listen<GroupState>(groupControllerProvider, (prev, next) {
      if (prev?.hostingStartedAt == null && next.hostingStartedAt != null) {
        Future.delayed(const Duration(seconds: 5), () {
          if (mounted) setState(() {});
        });
      }
    });

    return Scaffold(
      body: AnimatedOpacity(
        opacity: _visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
        child: Stack(
          children: [
            // Content Area
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  // Header — more top breathing room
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
                            'Setup',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: context.sp(20),
                              fontWeight: FontWeight.w700,
                              color: AppColors.textBody,
                            ),
                          ),
                        ),
                        const SizedBox(width: 40),
                      ],
                    ),
                  ),
                  // Scrollable content — added top padding, consistent section gaps
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _scrollController,
                      physics: const ClampingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 88),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // --- Effect Style ---
                          _buildEffectSection(settings, colorScheme),

                          // --- Color Palette ---
                          _buildPaletteSection(settings, colorScheme),

                          // --- Group Mode ---
                          _buildGroupModeSection(appState, colorScheme),

                          // Bottom spacer so last section clears the button shadow
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Fixed Bottom Button
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .scaffoldBackgroundColor
                      .withValues(alpha: 0.95),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 10,
                      offset: const Offset(0, -5),
                    ),
                  ],
                  border: const Border(
                    top: BorderSide(color: Colors.black12),
                  ),
                ),
                child: Padding(
                  padding:
                      EdgeInsets.fromLTRB(20, 16, 20, 16 + bottomPadding),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _isStarting ? null : () => _handleStartLightShow(appState),
                      style: FilledButton.styleFrom(
                        minimumSize: Size(0, context.dp(54)),
                      ),
                      child: _isStarting
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : Text(_bottomButtonLabel(widget.returnToVisualizer, appState)),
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

  static const _paletteDisplayOrder = [
    ColorPalette.monochrome,
    ColorPalette.nature,
    ColorPalette.opulence,
    ColorPalette.prestige,
    ColorPalette.tenderness,
    ColorPalette.energy,
    ColorPalette.custom,
  ];

  // ---------------------------------------------------------------------------
  // Color Palette Grid (disabled when Flash – uses flashlight, not screen)
  // ---------------------------------------------------------------------------
  Widget _buildPaletteSection(
      VisualizerSettings settings, ColorScheme colorScheme) {
    final isFlash = settings.style == EffectStyle.flash;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        Opacity(
          opacity: isFlash ? 0.6 : 1.0,
          child: Text(
            'Color palette',
            style: TextStyle(
              fontSize: context.sp(15),
              fontWeight: FontWeight.w600,
              color: AppColors.textBody,
            ),
          ),
        ),
        if (isFlash) ...[
          const SizedBox(height: 3),
          Row(
            children: [
              Icon(Icons.flashlight_on_rounded,
                  size: context.dp(12), color: AppColors.textHint),
              SizedBox(width: context.dp(4)),
              Text(
                'Flash uses the device flashlight — colors not applied',
                style: TextStyle(
                  fontSize: context.sp(11),
                  color: AppColors.textHint,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 6),
        IgnorePointer(
          ignoring: isFlash,
          child: Opacity(
            opacity: isFlash ? 0.45 : 1,
            child: GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 1.55,
              children: _paletteDisplayOrder.map((palette) {
                final isSelected = settings.palette == palette;
                final stylePalette = ColorPalettes.getByIndex(palette.index);

                // Custom palette card shows user's chosen colors
                if (palette == ColorPalette.custom) {
                  final c1 = settings.customColor1 ?? const Color(0xFFFFFFFF);
                  final c2 = settings.customColor2 ?? const Color(0xFFFFFFFF);
                  final c3 = settings.customColor3 ?? const Color(0xFFFFFFFF);
                  return _PaletteCard(
                    colors: [c1, c2],
                    isSelected: isSelected,
                    accentColor: colorScheme.primary,
                    isCustom: true,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _showCustomColorPicker(c1, c2, c3);
                    },
                  );
                }

                return _PaletteCard(
                  colors: stylePalette.colors,
                  isSelected: isSelected,
                  accentColor: colorScheme.primary,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ref.read(appStateProvider.notifier).setPalette(palette);
                  },
                );
              }).toList(),
            ),
          ),
        ),
      ],
    );
  }

  void _showCustomColorPicker(Color currentColor1, Color currentColor2, Color currentColor3) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _CustomColorPickerSheet(
        initialColor1: currentColor1,
        initialColor2: currentColor2,
        initialColor3: currentColor3,
        onConfirm: (c1, c2, c3) {
          ref.read(appStateProvider.notifier).setCustomColors(c1, c2, c3);
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Effect Style Cards with Animated Previews
  // ---------------------------------------------------------------------------
  Widget _buildEffectSection(
      VisualizerSettings settings, ColorScheme colorScheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Effect style',
          style: TextStyle(
            fontSize: context.sp(15),
            fontWeight: FontWeight.w600,
            color: AppColors.textBody,
          ),
        ),
        const SizedBox(height: 6),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: 0.78,
          children: List.generate(EffectStyle.values.length, (index) {
            final effectStyle = EffectStyle.values[index];
            final isSelected = settings.style.index == index;

            return _EffectCard(
              effectStyle: effectStyle,
              isSelected: isSelected,
              accentColor: colorScheme.primary,
              onTap: () {
                HapticFeedback.selectionClick();
                ref.read(appStateProvider.notifier).setStyle(effectStyle);
              },
            );
          }),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Group Mode Section
  // ---------------------------------------------------------------------------
  String _groupSubtitle(bool enabled, GroupState groupState) {
    if (!enabled) return '';
    if (groupState.hostingStartedAt == null ||
        groupState.status != GroupConnectionStatus.connected ||
        groupState.session == null) {
      return 'Starting…';
    }
    return 'Online';
  }

  Future<void> _showJoinQrSheet(String? eventName) async {
    final code = _sessionEventCode;
    if (code == null) return;
    final url = 'https://crowdapp.live/join/$code';
    final subject = eventName?.isNotEmpty == true ? eventName! : 'Crowd light show';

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
              Container(
                margin: const EdgeInsets.only(top: 12),
                width: 36, height: 4,
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Invite guests',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            subject,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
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
              GestureDetector(
                onTap: () {
                  Navigator.pop(ctx);
                  SharePlus.instance.share(ShareParams(
                    text: 'Join my Crowd light show!\n$url',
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
                    width: 280, height: 280,
                    child: PrettyQrView.data(
                      data: url,
                      errorCorrectLevel: QrErrorCorrectLevel.H,
                      decoration: const PrettyQrDecoration(
                        shape: PrettyQrSmoothSymbol(
                          color: AppColors.brand,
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
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  Clipboard.setData(ClipboardData(text: code));
                },
                child: Text(
                  code,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 2.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 28),
            ],
          ),
        );
      },
    );

    try { await ScreenBrightness().resetApplicationScreenBrightness(); } catch (_) {}
  }

  Widget _buildGroupModeSection(AppStateData appState, ColorScheme colorScheme) {
    final groupState = ref.watch(groupControllerProvider);
    final isOnline = appState.groupEnabled &&
        groupState.hostingStartedAt != null &&
        groupState.status == GroupConnectionStatus.connected &&
        groupState.session != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        Text(
          'Group mode',
          style: TextStyle(
            fontSize: context.sp(15),
            fontWeight: FontWeight.w600,
            color: AppColors.textBody,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Toggle row
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: context.dp(14),
                  vertical: context.dp(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.group_rounded,
                      size: context.dp(22),
                      color: AppColors.brand,
                    ),
                    SizedBox(width: context.dp(12)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Host a group',
                            style: TextStyle(
                              fontSize: context.sp(13),
                              fontWeight: FontWeight.w600,
                              color: AppColors.textBody,
                            ),
                          ),
                          if (appState.groupEnabled && groupState.session != null) ...[
                            const SizedBox(height: 1),
                            Text(
                              groupState.session!.eventName,
                              style: TextStyle(
                                fontSize: context.sp(11),
                                fontWeight: FontWeight.w400,
                                color: AppColors.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: appState.groupEnabled,
                      activeTrackColor: AppColors.switchActive,
                      onChanged: (v) {
                        final notifier = ref.read(appStateProvider.notifier);
                        notifier.setGroupEnabled(v);
                        if (v) {
                          notifier.setGroupRole(VisualizerRole.host);
                          _refreshSessionCode();
                          _autoStartHosting();
                        } else {
                          _stopHosting();
                        }
                      },
                    ),
                  ],
                ),
              ),
              // Event code — visible only when ON
              if (appState.groupEnabled) ...[
                const Divider(height: 1, color: Colors.black12),
                InkWell(
                  onTap: () => _showJoinQrSheet(
                    ref.read(groupControllerProvider).session?.eventName,
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      context.dp(14), context.dp(14),
                      context.dp(14), context.dp(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Code block — left aligned
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Join code',
                              style: TextStyle(
                                fontSize: context.sp(11),
                                fontWeight: FontWeight.w500,
                                color: AppColors.textSecondary,
                                letterSpacing: 0.3,
                              ),
                            ),
                            SizedBox(height: context.dp(4)),
                            Text(
                              _sessionEventCode ?? '------',
                              style: TextStyle(
                                fontSize: context.sp(28),
                                fontWeight: FontWeight.w800,
                                color: AppColors.textBody,
                                letterSpacing: 4,
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Status
                            if (_groupSubtitle(appState.groupEnabled, groupState).isNotEmpty)
                              Text(
                                _groupSubtitle(appState.groupEnabled, groupState).toUpperCase(),
                                style: TextStyle(
                                  fontSize: context.sp(13),
                                  fontWeight: FontWeight.w800,
                                  color: isOnline
                                      ? AppColors.switchActive
                                      : AppColors.textHint,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            SizedBox(height: context.dp(3)),
                            // 👥 current/max
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.people_alt_rounded,
                                  size: context.dp(18),
                                  color: isOnline ? AppColors.switchActive : AppColors.textHint,
                                ),
                                SizedBox(width: context.dp(5)),
                                Text(
                                  () {
                                    final current = isOnline
                                        ? (groupState.memberCount - 1).clamp(0, 999)
                                        : 0;
                                    final max = groupState.session?.maxGuests;
                                    return max != null ? '$current/$max' : '$current';
                                  }(),
                                  style: TextStyle(
                                    fontSize: context.sp(15),
                                    fontWeight: FontWeight.w700,
                                    color: isOnline ? AppColors.switchActive : AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                            // 🔒 PIN — only when locked
                            if (groupState.session?.isLocked == true) ...[
                              SizedBox(height: context.dp(3)),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.lock_rounded, size: context.dp(10), color: AppColors.textHint),
                                  SizedBox(width: context.dp(3)),
                                  Text(
                                    '••••',
                                    style: TextStyle(
                                      fontSize: context.sp(11),
                                      fontWeight: FontWeight.w500,
                                      color: AppColors.textSecondary,
                                      letterSpacing: 1.5,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                // Configure link at bottom
                const Divider(height: 1, color: Colors.black12),
                InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      appRoute(GroupSettingsScreen(
                        eventCode: _sessionEventCode ?? _generateSessionCode(),
                        returnToSettings: true,
                      )),
                    );
                  },
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(12),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.dp(14),
                      vertical: context.dp(15),
                    ),
                    child: Row(
                      children: [
                        SizedBox(width: context.dp(30)),
                        Expanded(
                          child: Text(
                            'Configure name and guest settings',
                            style: TextStyle(
                              fontSize: context.sp(14),
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: context.dp(20),
                          color: AppColors.textHint,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Auto Brightness Toggle
  // ---------------------------------------------------------------------------

  String _bottomButtonLabel(bool returnToVisualizer, AppStateData appState) {
    if (returnToVisualizer) return 'Apply';
    return 'Start Light Show';
  }

  static String _generateAutoEventName() {
    final hour = DateTime.now().hour;
    if (hour >= 20 || hour < 4) return 'Night Light Show';
    if (hour >= 16) return 'Evening Light Show';
    if (hour >= 12) return 'Afternoon Light Show';
    return 'Morning Light Show';
  }

  Future<void> _autoStartHosting() async {
    // Guard: already hosting
    final groupState = ref.read(groupControllerProvider);
    if (groupState.hostingStartedAt != null) return;

    // Request permissions
    await PermissionsService.ensureGroup();
    final micGranted = await _requestMicPermission();
    if (!micGranted || !mounted) return;

    final code = _sessionEventCode!;
    final session = GroupSession(
      roomId: 'room_$code',
      role: VisualizerRole.host,
      eventCode: code,
      eventName: _generateAutoEventName(),
      isPublic: true,
      isLocked: false,
    );
    ref.read(pendingGroupSessionProvider.notifier).state = session;
    await ref.read(groupControllerProvider.notifier).startHosting(session);
  }

  Future<void> _stopHosting() async {
    ref.read(pendingGroupSessionProvider.notifier).state = null;
    await ref.read(groupControllerProvider.notifier).stop();
  }

  // ---------------------------------------------------------------------------
  // Start Light Show
  // ---------------------------------------------------------------------------
  Future<void> _handleStartLightShow(AppStateData appState) async {
    if (widget.returnToVisualizer) {
      Navigator.pop(context);
      return;
    }

    // Host mode: hosting already started when toggle was turned ON — just navigate
    if (appState.groupEnabled && appState.groupRole == VisualizerRole.host) {
      // If auto-start hasn't finished yet (e.g. permissions still pending), start now
      if (ref.read(groupControllerProvider).hostingStartedAt == null) {
        await _autoStartHosting();
      }
      final session = ref.read(pendingGroupSessionProvider);
      if (session == null || !mounted) return;
      final hostColors = resolveColors(appState.settings);
      Analytics.setupCompleted(
        effect: appState.settings.style.name,
        paletteColors: hostColors.map(colorToHex).join(','),
        role: VisualizerRole.host.name,
      );
      unawaited(Navigator.push(
        context,
        appRoute(VisualizerScreen(role: VisualizerRole.host, session: session)),
      ));
      return;
    }

    setState(() => _isStarting = true);

    final role = appState.groupEnabled && appState.groupRole == VisualizerRole.client
        ? VisualizerRole.client
        : VisualizerRole.solo;

    // Client mode doesn't need mic (receives audio from host)
    if (role != VisualizerRole.client) {
      final granted = await _requestMicPermission();
      if (!granted) {
        if (mounted) setState(() => _isStarting = false);
        return;
      }
    }

    if (!mounted) return;
    setState(() => _isStarting = false);
    final startColors = resolveColors(appState.settings);
    Analytics.setupCompleted(
      effect: appState.settings.style.name,
      paletteColors: startColors.map(colorToHex).join(','),
      role: role.name,
    );
    unawaited(Navigator.push(context, appRoute(VisualizerScreen(role: role))));
  }

  Future<bool> _requestMicPermission() =>
      PermissionsService.ensureMic(context: mounted ? context : null);
}

// =============================================================================
// Palette Card — full-width color stripe swatch
// Selection shown via accent border + checkmark badge (clearly visible on
// any palette color combination).
// =============================================================================
class _PaletteCard extends StatefulWidget {
  final List<Color> colors;
  final bool isSelected;
  final Color accentColor;
  final VoidCallback onTap;
  final bool isCustom;

  const _PaletteCard({
    required this.colors,
    required this.isSelected,
    required this.accentColor,
    required this.onTap,
    this.isCustom = false,
  });

  @override
  State<_PaletteCard> createState() => _PaletteCardState();
}

class _PaletteCardState extends State<_PaletteCard> {
  double _scale = 1.0;

  @override
  Widget build(BuildContext context) {
    final borderWidth = widget.isSelected ? 2.5 : 1.0;
    final innerRadius = widget.isSelected ? 6.5 : 8.0;

    return GestureDetector(
      onTapDown: (_) => setState(() => _scale = 0.94),
      onTapUp: (_) {
        setState(() => _scale = 1.0);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _scale = 1.0),
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: widget.isSelected ? widget.accentColor : AppColors.border,
              width: borderWidth,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(innerRadius),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Black background — matches the visualizer's dark canvas so the
                // preview colors appear exactly as they will during the show.
                const ColoredBox(color: Colors.black),
                // Equal-width solid stripes — one per palette color
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.colors
                      .map((c) => Expanded(child: ColoredBox(color: c)))
                      .toList(),
                ),
                // Edit icon — centered, white bg + dark icon (distinct from checkmark)
                if (widget.isCustom)
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.edit_rounded,
                        size: 18,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                // Selection checkmark — always visible regardless of palette colors
                if (widget.isSelected)
                  Positioned(
                    bottom: 4,
                    right: 4,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        size: 12,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
String _effectStyleLabel(EffectStyle style) {
  switch (style) {
    case EffectStyle.basic:
      return 'Basic';
    case EffectStyle.pulse:
      return 'Pulse';
    case EffectStyle.flow:
      return 'Flow';
    case EffectStyle.flash:
      return 'Flash';
  }
}

// Effect Card
// =============================================================================
class _EffectCard extends StatefulWidget {
  final EffectStyle effectStyle;
  final bool isSelected;
  final Color accentColor;
  final VoidCallback onTap;

  const _EffectCard({
    required this.effectStyle,
    required this.isSelected,
    required this.accentColor,
    required this.onTap,
  });

  @override
  State<_EffectCard> createState() => _EffectCardState();
}

class _EffectCardState extends State<_EffectCard> {
  double _scale = 1.0;

  Widget _buildStaticPreview() {
    switch (widget.effectStyle) {
      case EffectStyle.basic:
        return Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [AppColors.brandDeep, AppColors.brand, AppColors.brandMid],
            ),
            borderRadius: BorderRadius.circular(8),
          ),
        );
      case EffectStyle.pulse:
        return Container(
          decoration: BoxDecoration(
            color: AppColors.brandDeep.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 50, height: 50,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.brand.withValues(alpha: 0.3),
                  ),
                ),
                Container(
                  width: 34, height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.brand.withValues(alpha: 0.6),
                  ),
                ),
                Container(
                  width: 18, height: 18,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.brandMid,
                  ),
                ),
              ],
            ),
          ),
        );
      case EffectStyle.flow:
        return Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8)),
          child: Column(
            children: [
              Expanded(
                child: Container(
                  decoration: const BoxDecoration(
                    color: AppColors.brandLight,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
                  ),
                ),
              ),
              Expanded(child: Container(color: const Color(0xFF62AAAF))),
              Expanded(
                child: Container(
                  decoration: const BoxDecoration(
                    color: AppColors.brand,
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(8)),
                  ),
                ),
              ),
            ],
          ),
        );
      case EffectStyle.flash:
        return Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Center(
            child: Icon(Icons.flash_on_rounded, size: 40, color: AppColors.brand),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _scale = 0.94),
      onTapUp: (_) {
        setState(() => _scale = 1.0);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _scale = 1.0),
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: widget.isSelected ? widget.accentColor.withValues(alpha: 0.08) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.isSelected
                  ? widget.accentColor.withValues(alpha: 0.6)
                  : AppColors.border,
              width: widget.isSelected ? 2.0 : 1.0,
            ),
            boxShadow: widget.isSelected
                ? [
                    BoxShadow(
                      color: widget.accentColor.withValues(alpha: 0.12),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _effectStyleLabel(widget.effectStyle),
                style: TextStyle(
                  fontSize: context.sp(13),
                  fontWeight: widget.isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: widget.isSelected ? widget.accentColor : AppColors.textBody,
                ),
              ),
              SizedBox(height: context.dp(8)),
              Expanded(child: _buildStaticPreview()),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Custom Color Picker Bottom Sheet
// =============================================================================
class _CustomColorPickerSheet extends StatefulWidget {
  final Color initialColor1;
  final Color initialColor2;
  final Color initialColor3;
  final void Function(Color, Color, Color) onConfirm;

  const _CustomColorPickerSheet({
    required this.initialColor1,
    required this.initialColor2,
    required this.initialColor3,
    required this.onConfirm,
  });

  @override
  State<_CustomColorPickerSheet> createState() => _CustomColorPickerSheetState();
}

class _CustomColorPickerSheetState extends State<_CustomColorPickerSheet> {
  late Color _color1;
  late Color _color2;
  late Color _color3;
  int _editingIndex = 0;

  static const List<Color> _presets = [
    Color(0xFFFFFFFF), Color(0xFF111111), Color(0xFFFF1E1E), Color(0xFFFF6200),
    Color(0xFFFF9100), Color(0xFFFFD600), Color(0xFFCCFF00), Color(0xFF00E676),
    Color(0xFF00BFFF), Color(0xFF2244E8), Color(0xFF9B59FF), Color(0xFFCC00FF),
    Color(0xFFFF2D78), Color(0xFFF0478A), Color(0xFF00C896), Color(0xFF3B6FF0),
  ];

  @override
  void initState() {
    super.initState();
    _color1 = widget.initialColor1;
    _color2 = widget.initialColor2;
    _color3 = widget.initialColor3;
  }

  void _setActiveColor(Color color) {
    setState(() {
      if (_editingIndex == 0) {
        _color1 = color;
      } else if (_editingIndex == 1) {
        _color2 = color;
      } else {
        _color3 = color;
      }
    });
  }

  Color get _activeColor {
    if (_editingIndex == 0) return _color1;
    if (_editingIndex == 1) return _color2;
    return _color3;
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final accent = Theme.of(context).colorScheme.primary;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottomPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Drag handle
            Container(
              width: 36, height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFDDDDDD),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),

            // Title
            Text(
              'Custom colors',
              style: TextStyle(
                fontSize: context.sp(17),
                fontWeight: FontWeight.w700,
                color: AppColors.textBody,
              ),
            ),
            const SizedBox(height: 14),

            // Two color slot cards
            Row(
              children: [
                _buildColorCard(0, _color1, 'Color 1', accent),
                const SizedBox(width: 8),
                _buildColorCard(1, _color2, 'Color 2', accent),
              ],
            ),
            const SizedBox(height: 14),

            // Preset swatches
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 8, crossAxisSpacing: 8, mainAxisSpacing: 8,
              ),
              itemCount: _presets.length,
              itemBuilder: (context, index) {
                final color = _presets[index];
                final isActive = _activeColor == color;
                return GestureDetector(
                  onTap: () {
                    _setActiveColor(color);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 100),
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isActive
                            ? accent
                            : (color == const Color(0xFFFFFFFF)
                                ? const Color(0xFFDDDDDD)
                                : Colors.transparent),
                        width: isActive ? 2.5 : 1,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),

            // Hue bar for fine-tuning
            _HueBar(
              selectedColor: _activeColor,
              onColorSelected: _setActiveColor,
            ),
            const SizedBox(height: 16),

            // Apply button
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  widget.onConfirm(_color1, _color2, _color3);
                  Navigator.pop(context);
                },
                style: FilledButton.styleFrom(minimumSize: Size(0, context.dp(50))),
                child: const Text('Apply'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildColorCard(int index, Color color, String label, Color accent) {
    final isActive = _editingIndex == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _editingIndex = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 58,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isActive ? accent : Colors.black12,
              width: isActive ? 2.5 : 1.0,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: context.sp(12),
                fontWeight: FontWeight.w600,
                color: color.computeLuminance() > 0.35 ? Colors.black : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HueBar extends StatelessWidget {
  final Color selectedColor;
  final ValueChanged<Color> onColorSelected;

  const _HueBar({required this.selectedColor, required this.onColorSelected});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: context.dp(36),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return GestureDetector(
            onTapDown: (details) => _onSelect(details.localPosition.dx, constraints.maxWidth),
            onPanUpdate: (details) => _onSelect(details.localPosition.dx, constraints.maxWidth),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFFFF0000), Color(0xFFFFFF00), Color(0xFF00FF00),
                    Color(0xFF00FFFF), Color(0xFF0000FF), Color(0xFFFF00FF),
                    Color(0xFFFF0000),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _onSelect(double dx, double maxWidth) {
    final hue = (dx / maxWidth).clamp(0.0, 1.0) * 360.0;
    final hsv = HSVColor.fromAHSV(1.0, hue, 0.85, 0.95);
    onColorSelected(hsv.toColor());
  }
}

