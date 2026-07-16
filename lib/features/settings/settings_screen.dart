import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../core/permissions_service.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../app/di.dart';
import '../../audio/latency_calibration.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../common/models.dart';
import '../../common/app_state.dart' show AppStateData;
import '../../common/responsive.dart';
import '../../common/color_palettes.dart';
import '../../common/color_safety.dart';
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
  // Session-stable event name, persisted alongside the code so it stays
  // identical across configure opens and is shown before the user ever
  // enters the Configure screen. Regenerated only when group mode is toggled
  // ON (a new event), never on each configure open.
  String? _sessionEventName;

  static const _codeKey = 'session_event_code';
  static const _codeAgeKey = 'session_event_code_age';
  static const _nameKey = 'session_event_name';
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
    // Generate synchronously as fallback, then replace with persisted values async.
    _sessionEventCode = _generateSessionCode();
    _sessionEventName = GroupSession.generateEventName();
    _loadOrCreateSessionCode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _visible = true);
      if (!widget.returnToVisualizer) {
        Analytics.setupViewed();
        // Clear any leftover group session from previous start flow — both the
        // provider and the legacy static fallback, so a past Celebration session
        // can't bleed back in and re-light the gold styling.
        ref.read(pendingGroupSessionProvider.notifier).state = null;
        GroupSettingsScreen.pendingSession = null;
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
      final savedName = prefs.getString(_nameKey);
      if (saved != null && saved.length == 6 && codeAge < _codeTtl) {
        if (mounted) {
          setState(() {
            _sessionEventCode = saved;
            if (savedName != null && savedName.isNotEmpty) {
              _sessionEventName = savedName;
            }
          });
        }
      } else {
        // Current code/name are fresh — persist them together
        await prefs.setString(_codeKey, _sessionEventCode!);
        await prefs.setString(_nameKey, _sessionEventName!);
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
    final freshName = GroupSession.generateEventName();
    if (mounted) {
      setState(() {
        _sessionEventCode = fresh;
        _sessionEventName = freshName;
      });
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_codeKey, fresh);
      await prefs.setString(_nameKey, freshName);
      await prefs.setInt(_codeAgeKey, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {}
  }

  /// Hidden tester tool (long-press on the "Setup" title): runs the native
  /// loopback latency self-calibration and optionally persists the measured
  /// unreported-latency offset. English-only on purpose — dark-launch dev
  /// tool, not user-facing UI (no l10n entries until it graduates).
  Future<void> _showLatencyCalibrationDialog() async {
    final micOk = await PermissionsService.ensureMic(
      context: mounted ? context : null,
    );
    if (!micOk || !mounted) return;
    final storedOffset = await LatencyCalibrationStore.loadOffsetMs();
    if (!mounted) return;

    var phase = 0; // 0 intro, 1 running, 2 done, 3 error
    LatencyCalibrationStats? stats;
    String error = '';

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> start() async {
            setDialogState(() => phase = 1);
            try {
              final s = await LatencyCalibrator.run();
              setDialogState(() {
                stats = s;
                phase = 2;
              });
            } on PlatformException catch (e) {
              setDialogState(() {
                error = e.message ?? e.code;
                phase = 3;
              });
            }
          }

          final s = stats;
          return AlertDialog(
            title: const Text('Latency calibration'),
            content: switch (phase) {
              0 => Text(
                  'Plays 12 short test tones (~6 s) and measures this '
                  'device\'s real input latency through its own mic.\n\n'
                  '• media volume up (~80%)\n'
                  '• quiet room, phone on a table\n\n'
                  'Stored offset: ${storedOffset.toStringAsFixed(0)} ms',
                ),
              1 => const SizedBox(
                  height: 64,
                  child: Center(child: CircularProgressIndicator()),
                ),
              2 => Text(
                  'Measured: ${s!.medianMs.toStringAsFixed(1)} ms '
                  '(±${s.spreadMs.toStringAsFixed(1)})\n'
                  'HAL reports: ${s.halLatencyMs < 0 ? 'n/a' : '${s.halLatencyMs.toStringAsFixed(1)} ms'}\n'
                  'Unreported offset: ${s.offsetMs.toStringAsFixed(1)} ms\n'
                  'Clicks: ${s.kept}/${s.played} kept\n\n'
                  '${s.ok ? 'Quality OK — save to apply to the show.' : 'Rejected — too noisy or too few detections. Retry in a quieter spot.'}',
                ),
              _ => Text('Failed: $error'),
            },
            actions: [
              if (phase == 0 && storedOffset != 0)
                TextButton(
                  onPressed: () async {
                    await LatencyCalibrationStore.clear();
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }
                  },
                  child: const Text('Clear stored'),
                ),
              if (phase != 1)
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Close'),
                ),
              if (phase == 0)
                FilledButton(onPressed: start, child: const Text('Start')),
              if (phase == 2 && s != null && s.ok)
                FilledButton(
                  onPressed: () async {
                    await LatencyCalibrationStore.save(s);
                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }
                  },
                  child: const Text('Save'),
                ),
              if (phase == 3 || (phase == 2 && s != null && !s.ok))
                FilledButton(onPressed: start, child: const Text('Retry')),
            ],
          );
        },
      ),
    );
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
                          // Hidden tester tool: long-press the title runs the
                          // loopback latency self-calibration (dark-launch —
                          // no visible UI entry until validated on devices).
                          child: GestureDetector(
                            onLongPress: _showLatencyCalibrationDialog,
                            child: Text(
                              AppLocalizations.of(context).settingsSetup,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: context.sp(20),
                                fontWeight: FontWeight.w700,
                                color: AppColors.textBody,
                              ),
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
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00F2EDE3), AppColors.surface],
                    stops: [0.0, 0.55],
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
                        minimumSize: const Size(0, 54),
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
            AppLocalizations.of(context).settingsColorPalette,
            style: TextStyle(
              fontSize: context.sp(15),
              fontWeight: FontWeight.w600,
              color: AppColors.textBody,
            ),
          ),
        ),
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
                    // Show the same gamut-softened colors the light show renders
                    // (see ColorSafety), so the swatch matches the real output.
                    colors: ColorSafety.toSafeGamutList([c1, c2]),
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
                  // Preview the gamut-softened colors the show renders (see
                  // ColorSafety) so the swatch matches the real output.
                  colors: ColorSafety.toSafeGamutList(stylePalette.colors),
                  isSelected: isSelected,
                  accentColor: colorScheme.primary,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ref.read(appStateProvider.notifier).setPalette(palette);
                    Analytics.paletteChanged(palette: palette.name);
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
          AppLocalizations.of(context).settingsEffectStyle,
          style: TextStyle(
            fontSize: context.sp(15),
            fontWeight: FontWeight.w600,
            color: AppColors.textBody,
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: context.dp(104),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: List.generate(EffectStyle.values.length, (index) {
              final effectStyle = EffectStyle.values[index];
              final isSelected = settings.style.index == index;

              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    left: index == 0 ? 0 : context.dp(8),
                  ),
                  child: _EffectCard(
                    effectStyle: effectStyle,
                    isSelected: isSelected,
                    accentColor: colorScheme.primary,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      ref.read(appStateProvider.notifier).setStyle(effectStyle);
                    },
                  ),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Group Mode Section
  // ---------------------------------------------------------------------------
  String _groupSubtitle(bool enabled, GroupState groupState) {
    if (!enabled) return '';
    final l10n = AppLocalizations.of(context);
    if (groupState.hostingStartedAt == null ||
        groupState.status != GroupConnectionStatus.connected ||
        groupState.session == null) {
      return l10n.settingsStarting;
    }
    return l10n.settingsOnline;
  }

  Future<void> _showJoinQrSheet(String? eventName) async {
    final code = _sessionEventCode;
    if (code == null) return;
    final l10n = AppLocalizations.of(context);
    final url = 'https://crowdapp.live/join/$code';
    final subject = eventName?.isNotEmpty == true ? eventName! : l10n.shareSubject;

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
                          Text(
                            l10n.settingsInviteGuests,
                            style: const TextStyle(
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
          AppLocalizations.of(context).settingsGroupMode,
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
                padding: EdgeInsets.fromLTRB(
                  context.dp(18),
                  context.dp(12),
                  context.dp(14),
                  context.dp(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.group_rounded,
                      size: context.dp(34),
                      color: AppColors.brand,
                    ),
                    SizedBox(width: context.dp(14)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            AppLocalizations.of(context).settingsHostGroup,
                            style: TextStyle(
                              fontSize: context.sp(
                                appState.groupEnabled && groupState.session != null
                                    ? 13
                                    : 15,
                              ),
                              fontWeight: FontWeight.w600,
                              color: AppColors.textBody,
                            ),
                          ),
                          if (appState.groupEnabled && groupState.session != null) ...[
                            SizedBox(height: context.dp(2)),
                            Text(
                              groupState.session!.eventName,
                              style: TextStyle(
                                fontSize: context.sp(17),
                                fontWeight: FontWeight.w700,
                                color: AppColors.brand,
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
                              AppLocalizations.of(context).settingsJoinCode,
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
                            // 🔒 lock (when locked) + 👥 current/max
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (groupState.session?.isLocked == true) ...[
                                  Icon(
                                    Icons.lock_rounded,
                                    size: context.dp(16),
                                    color: isOnline ? AppColors.switchActive : AppColors.textHint,
                                  ),
                                  SizedBox(width: context.dp(6)),
                                ],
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
                      appRouteNoAnim(GroupSettingsScreen(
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
                        Icon(
                          Icons.tune_rounded,
                          size: context.dp(18),
                          color: AppColors.textSecondary,
                        ),
                        SizedBox(width: context.dp(10)),
                        Expanded(
                          child: Text(
                            AppLocalizations.of(context).settingsConfigureNameGuest,
                            style: TextStyle(
                              fontSize: context.sp(13),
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
    final l10n = AppLocalizations.of(context);
    if (returnToVisualizer) return l10n.actionApply;
    return l10n.actionStartShow;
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
      eventName: _sessionEventName ?? GroupSession.generateEventName(),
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
                // Equal-width solid stripes — one per palette color, always
                // ordered darkest→lightest so previews read consistently
                // (dark on the left, the lighter "lead" colour on the right).
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: (List<Color>.of(widget.colors)
                        ..sort((a, b) =>
                            a.computeLuminance().compareTo(b.computeLuminance())))
                      .map((c) => Expanded(child: ColoredBox(color: c)))
                      .toList(),
                ),
                // Edit icon — centered, transparent bg, bold dark-turquoise brand
                // icon (no shadow) so it reads as part of the app.
                if (widget.isCustom)
                  const Center(
                    child: Icon(
                      Icons.edit_rounded,
                      size: 24,
                      color: AppColors.brand,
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
String _effectStyleLabel(BuildContext context, EffectStyle style) {
  final l10n = AppLocalizations.of(context);
  switch (style) {
    case EffectStyle.basic:
      return l10n.effectBasic;
    case EffectStyle.pulse:
      return l10n.effectPulse;
    case EffectStyle.flow:
      return l10n.effectFlow;
    case EffectStyle.flash:
      return l10n.effectFlash;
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
        // The flashlight icon on a dark teal canvas. Dynamic: selected = rays
        // radiating (flash firing), unselected = a plain flashlight (idle).
        final flashOn = widget.isSelected;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            gradient: const RadialGradient(
              radius: 0.95,
              colors: [AppColors.brand, AppColors.brandDeep],
              stops: [0.0, 1.0],
            ),
          ),
          child: Center(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final s = constraints.biggest.shortestSide;
                return SizedBox(
                  width: s,
                  height: s,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Rays only when active — off state is just the flashlight.
                      if (flashOn)
                        CustomPaint(
                          size: Size(s, s),
                          painter: const _FlashRaysPainter(),
                        ),
                      // Nudge the flashlight down so its lens sits under the
                      // beam — the light reads as bursting up out of the head.
                      Transform.translate(
                        offset: Offset(0, s * 0.08),
                        child: Icon(
                          Icons.flashlight_on_rounded,
                          size: s * 0.46,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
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
            // Subtle white card so unselected effects still stand out against
            // the muted surface; selection adds a thicker accent border + tint.
            color: widget.isSelected
                ? widget.accentColor.withValues(alpha: 0.06)
                : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.isSelected
                  ? widget.accentColor
                  : AppColors.border,
              width: widget.isSelected ? 2.0 : 1.2,
            ),
            boxShadow: widget.isSelected
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _effectStyleLabel(context, widget.effectStyle),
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

/// A cone of light spreading up out of the flashlight lens — a torch that's
/// switched on, not rays shooting from a single point. The beam starts at the
/// lens width and widens as it rises, with a soft fade plus a couple of crisp
/// edge streaks so it reads unmistakably as a flashlight beam.
class _FlashRaysPainter extends CustomPainter {
  const _FlashRaysPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final cx = size.width / 2;
    final lensY = size.height * 0.34;  // just above the flashlight lens
    final topY = size.height * 0.05;   // beam reaches near the top edge
    final lensHalf = s * 0.08;         // narrow where it leaves the lens
    final topHalf = s * 0.22;          // widens into a cone

    // Soft cone — brightest at the lens, fading out as it spreads upward.
    final cone = Path()
      ..moveTo(cx - lensHalf, lensY)
      ..lineTo(cx + lensHalf, lensY)
      ..lineTo(cx + topHalf, topY)
      ..lineTo(cx - topHalf, topY)
      ..close();
    final coneRect = Rect.fromLTRB(cx - topHalf, topY, cx + topHalf, lensY);
    canvas.drawPath(
      cone,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            Colors.white.withValues(alpha: 0.5),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(coneRect),
    );

    // Short crisp streaks that follow the cone, spreading with it. They stop
    // partway up so the beam reads as light near the lens, not long rays.
    final streak = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..strokeWidth = s * 0.028
      ..strokeCap = StrokeCap.round;
    const frac = 0.5; // how far up the cone each streak reaches
    final endY = lensY + (topY - lensY) * frac;
    final endHalf = lensHalf + (topHalf - lensHalf) * frac;
    for (final t in [-0.7, -0.35, 0.0, 0.35, 0.7]) {
      canvas.drawLine(
        Offset(cx + lensHalf * t, lensY),
        Offset(cx + endHalf * t, endY),
        streak,
      );
    }
  }

  @override
  bool shouldRepaint(_FlashRaysPainter oldDelegate) => false;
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

  // Curated, slightly softened swatches matching the app's palette scheme.
  // One tidy 6-across grid (2 rows) instead of a dense 8-across block.
  // Evenly spread around the hue wheel with only two reds, and every swatch at
  // the SAME tone (HSV saturation 0.65, value 0.85) so none looks brighter or
  // washed-out than the rest — only the hue changes.
  static const List<Color> _presets = [
    Color(0xFFD94C4C), Color(0xFFD9974C), Color(0xFFD9B64C),
    Color(0xFFBAD94C), Color(0xFF53D94C), Color(0xFF4CD9B6),
    Color(0xFF4CBAD9), Color(0xFF4C90D9), Color(0xFF4C55D9),
    Color(0xFF7B4CD9), Color(0xFFBF4CD9), Color(0xFFD94C7B),
  ];

  // Two colours that are too close make a flat, muddy gradient with nothing to
  // animate, so we lock those out — not just exact matches. Distance is plain
  // RGB Euclidean (0–441); below this threshold counts as "too similar".
  static const double _minColorDistance = 110.0;

  static double _colorDistance(Color a, Color b) {
    final dr = (a.r - b.r);
    final dg = (a.g - b.g);
    final db = (a.b - b.b);
    return sqrt(dr * dr + dg * dg + db * db) * 255;
  }

  static bool _tooSimilar(Color a, Color b) =>
      _colorDistance(a, b) < _minColorDistance;

  @override
  void initState() {
    super.initState();
    _color1 = widget.initialColor1;
    _color2 = widget.initialColor2;
    _color3 = widget.initialColor3;
  }

  // True while a hue-bar drag is sitting in the blocked zone, so the reject
  // haptic fires once when you hit the wall — not on every pan frame.
  bool _wasBlocked = false;

  void _setActiveColor(Color color) {
    // Reject picks too close to the other slot's colour — this guard covers the
    // hue bar too (the swatches already disable such picks via `taken`), so a
    // drag along the bar stops at the boundary instead of muddying the gradient.
    final other = _editingIndex == 0 ? _color2 : _color1;
    if (_tooSimilar(other, color)) {
      if (!_wasBlocked) {
        _wasBlocked = true;
        HapticFeedback.lightImpact();
      }
      return;
    }
    _wasBlocked = false;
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
        color: AppColors.surface,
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
              AppLocalizations.of(context).settingsCustomColors,
              style: TextStyle(
                fontSize: context.sp(17),
                fontWeight: FontWeight.w700,
                color: AppColors.textBody,
              ),
            ),
            const SizedBox(height: 16),

            // Two color slot cards — the one being edited is highlighted.
            Row(
              children: [
                _buildColorCard(0, _color1, AppLocalizations.of(context).settingsColor1, accent),
                const SizedBox(width: 10),
                _buildColorCard(1, _color2, AppLocalizations.of(context).settingsColor2, accent),
              ],
            ),
            const SizedBox(height: 16),

            // Preset swatches — single tidy 6-across grid of curated colours.
            GridView.builder(
              shrinkWrap: true,
              // Without this, a vertical GridView auto-injects the MediaQuery
              // top/bottom padding (status + nav bar insets) — in a bottom sheet
              // that adds a ~40px phantom gap below the swatches. Zero it out.
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 6, crossAxisSpacing: 10, mainAxisSpacing: 10,
              ),
              itemCount: _presets.length,
              itemBuilder: (context, index) {
                final color = _presets[index];
                final isActive = _activeColor == color;
                // Lock any swatch too close to the other slot's colour — picking
                // it would leave the gradient with no visible contrast.
                final taken = _tooSimilar(
                    _editingIndex == 0 ? _color2 : _color1, color);
                return GestureDetector(
                  onTap: taken
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          _setActiveColor(color);
                        },
                  child: Opacity(
                    opacity: taken ? 0.3 : 1.0,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 100),
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isActive
                              ? accent
                              : (color.computeLuminance() > 0.8
                                  ? const Color(0xFFDDDDDD)
                                  : Colors.transparent),
                          width: isActive ? 2.5 : 1,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            // Hue bar for fine-tuning the active slot — the swatches sit right
            // against it (this SizedBox is the ONLY gap above the bar), larger
            // gap below so it reads as tied to the swatches.
            const SizedBox(height: 10),
            _HueBar(
              selectedColor: _activeColor,
              onColorSelected: _setActiveColor,
            ),

            const SizedBox(height: 48),

            // Apply button — always the same brand turquoise.
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  widget.onConfirm(_color1, _color2, _color3);
                  Navigator.pop(context);
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 54),
                  backgroundColor: AppColors.brand,
                  foregroundColor: Colors.white,
                ),
                child: Text(AppLocalizations.of(context).actionApply),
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
          height: 62,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(14),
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

class _HueBar extends StatefulWidget {
  final Color selectedColor;
  final ValueChanged<Color> onColorSelected;

  const _HueBar({required this.selectedColor, required this.onColorSelected});

  @override
  State<_HueBar> createState() => _HueBarState();
}

class _HueBarState extends State<_HueBar> {
  // Reference point captured when a drag begins, so vertical movement adjusts
  // brightness relative to the colour the user started from (rather than
  // jumping). ~140 px of travel spans the full brightness range.
  static const double _valueRangePx = 140.0;
  double _dragStartDy = 0;
  double _dragStartValue = 0.95;
  // The handle only shows while the user is actively touching the bar.
  bool _active = false;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return GestureDetector(
            onTapDown: (d) {
              HapticFeedback.selectionClick();
              setState(() => _active = true);
              _emit(
                d.localPosition.dx,
                constraints.maxWidth,
                HSVColor.fromColor(widget.selectedColor).value,
              );
            },
            onTapUp: (_) => setState(() => _active = false),
            onTapCancel: () => setState(() => _active = false),
            onPanStart: (d) {
              HapticFeedback.selectionClick();
              _dragStartDy = d.localPosition.dy;
              _dragStartValue = HSVColor.fromColor(widget.selectedColor).value;
              setState(() => _active = true);
              _emit(d.localPosition.dx, constraints.maxWidth, _dragStartValue);
            },
            onPanUpdate: (d) {
              // Horizontal picks the hue (unchanged); dragging up brightens and
              // down darkens, measured from the drag's start point.
              final dv = (_dragStartDy - d.localPosition.dy) / _valueRangePx;
              final value = (_dragStartValue + dv).clamp(0.2, 1.0);
              _emit(d.localPosition.dx, constraints.maxWidth, value);
            },
            onPanEnd: (_) => setState(() => _active = false),
            onPanCancel: () => setState(() => _active = false),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    // Even hue spread with red only on the left (no wrap-around
                    // red on the right edge). Same muted tone (S 0.65, V 0.85)
                    // as the swatches, not the neon full-saturation rainbow.
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFFD94C4C), Color(0xFFD9D94C), Color(0xFF4CD94C),
                        Color(0xFF4CD9D9), Color(0xFF4C4CD9), Color(0xFFD94CD9),
                      ],
                    ),
                  ),
                ),
                // Handle marking the current hue position — shown only while the
                // user is touching the bar. Just the picked colour, no ring.
                if (_active)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: (_huePosition(constraints.maxWidth) - 8)
                        .clamp(0.0, constraints.maxWidth - 16),
                    child: Center(
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: widget.selectedColor,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.3),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  // Horizontal centre (in px) for the current colour's hue on the bar.
  double _huePosition(double maxWidth) =>
      (HSVColor.fromColor(widget.selectedColor).hue.clamp(0.0, 300.0) / 300.0) *
      maxWidth;

  void _emit(double dx, double maxWidth, double value) {
    // Bar spans red→magenta (0–300°) so red appears once, on the left. Same
    // tone as the swatches (saturation 0.65); value stays draggable.
    final hue = (dx / maxWidth).clamp(0.0, 1.0) * 300.0;
    final hsv = HSVColor.fromAHSV(1.0, hue, 0.65, value.clamp(0.2, 1.0));
    widget.onColorSelected(hsv.toColor());
  }
}

