import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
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
import '../group_mode/group_permissions.dart';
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
  // Fresh code generated every time Settings opens.
  String? _sessionEventCode;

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
    // Always generate synchronously — never null when configure row is tapped.
    _sessionEventCode = _generateSessionCode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _visible = true);
      if (!widget.returnToVisualizer) {
        // Clear any leftover group session from previous start flow.
        ref.read(pendingGroupSessionProvider.notifier).state = null;
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    // _sessionEventCode is instance var — disposed automatically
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

                          // --- Auto Effect (audio-driven style pick) ---
                          _buildAutoEffectToggle(settings),

                          // --- Color Palette ---
                          _buildPaletteSection(settings, colorScheme),

                          // --- Auto Brightness ---
                          _buildAutoBrightnessToggle(settings),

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
              color: AppColors.textSection,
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
                    colors: [c1, c2, c3],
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
            color: AppColors.textSection,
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
    if (!enabled) return 'Let others join your light show';
    final startedAt = groupState.hostingStartedAt;
    if (startedAt == null ||
        DateTime.now().difference(startedAt).inSeconds < 5) {
      return 'Starting…';
    }
    final guests = groupState.memberCount > 0 ? groupState.memberCount - 1 : 0;
    return guests == 0 ? 'Online · waiting for guests' : 'Online · $guests connected';
  }

  Widget _buildGroupModeSection(AppStateData appState, ColorScheme colorScheme) {
    final groupState = ref.watch(groupControllerProvider);
    final isOnline = appState.groupEnabled &&
        groupState.hostingStartedAt != null &&
        DateTime.now().difference(groupState.hostingStartedAt!).inSeconds >= 5;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        Text(
          'Group mode',
          style: TextStyle(
            fontSize: context.sp(15),
            fontWeight: FontWeight.w600,
            color: AppColors.textSection,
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
                      color: const Color(0xFF1FA2AD),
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
                              color: AppColors.textSection,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _groupSubtitle(appState.groupEnabled, groupState),
                            style: TextStyle(
                              fontSize: context.sp(11),
                              color: isOnline
                                  ? const Color(0xFF2EAD6E)
                                  : AppColors.textSubtle,
                              fontWeight: isOnline
                                  ? FontWeight.w500
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Transform.scale(
                      scale: 0.80,
                      alignment: Alignment.centerRight,
                      child: Switch.adaptive(
                        value: appState.groupEnabled,
                        activeTrackColor: AppColors.switchActive,
                        onChanged: (v) {
                          final notifier = ref.read(appStateProvider.notifier);
                          notifier.setGroupEnabled(v);
                          if (v) {
                            notifier.setGroupRole(VisualizerRole.host);
                            _autoStartHosting();
                          } else {
                            _stopHosting();
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              // Configure row — visible only when ON
              if (appState.groupEnabled) ...[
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
                      vertical: context.dp(10),
                    ),
                    child: Row(
                      children: [
                        SizedBox(width: context.dp(30)),
                        Expanded(
                          child: Text(
                            'Configure name, code and guest settings',
                            style: TextStyle(
                              fontSize: context.sp(11),
                              color: AppColors.textSubtle,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: context.dp(16),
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
  // Auto Effect Toggle — audio-driven effect style picker
  // ---------------------------------------------------------------------------
  Widget _buildAutoEffectToggle(VisualizerSettings settings) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Container(
          padding: EdgeInsets.symmetric(
              horizontal: context.dp(14), vertical: context.dp(12)),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Icon(Icons.auto_awesome_rounded,
                  size: context.dp(22), color: const Color(0xFF1FA2AD)),
              SizedBox(width: context.dp(12)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Auto effect',
                      style: TextStyle(
                        fontSize: context.sp(13),
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSection,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Pick the style automatically based on the music',
                      style: TextStyle(
                        fontSize: context.sp(11),
                        color: AppColors.textSubtle,
                      ),
                    ),
                  ],
                ),
              ),
              Transform.scale(
                scale: 0.80,
                alignment: Alignment.centerRight,
                child: Switch.adaptive(
                  value: settings.autoEffect,
                  activeTrackColor: AppColors.switchActive,
                  onChanged: (v) {
                    HapticFeedback.selectionClick();
                    ref.read(appStateProvider.notifier).setAutoEffect(v);
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Auto Brightness Toggle
  // ---------------------------------------------------------------------------
  Widget _buildAutoBrightnessToggle(VisualizerSettings settings) {
    final isFlash = settings.style == EffectStyle.flash;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        Opacity(
          opacity: isFlash ? 0.6 : 1.0,
          child: Text(
            'Brightness',
            style: TextStyle(
              fontSize: context.sp(15),
              fontWeight: FontWeight.w600,
              color: AppColors.textSection,
            ),
          ),
        ),
        const SizedBox(height: 6),
        IgnorePointer(
          ignoring: isFlash,
          child: Opacity(
            opacity: isFlash ? 0.45 : 1.0,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: context.dp(14), vertical: context.dp(12)),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.brightness_6_rounded, size: context.dp(22), color: const Color(0xFF1FA2AD)),
                  SizedBox(width: context.dp(12)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Auto brightness',
                          style: TextStyle(
                            fontSize: context.sp(13),
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSection,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isFlash ? 'Not available in Flash mode' : 'Screen follows the music',
                          style: TextStyle(
                            fontSize: context.sp(11),
                            color: AppColors.textSubtle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Transform.scale(
                    scale: 0.80,
                    alignment: Alignment.centerRight,
                    child: Switch.adaptive(
                      value: settings.autoBrightness,
                      activeTrackColor: AppColors.switchActive,
                      onChanged: (v) {
                        HapticFeedback.selectionClick();
                        ref.read(appStateProvider.notifier).setAutoBrightness(v);
                      },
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
    await requestGroupPermissions();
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

  Future<bool> _requestMicPermission() async {
    // Permission was already requested at startup — just check status, never prompt again.
    final status = await Permission.microphone.status;
    if (status.isGranted) return true;

    if (!mounted) return false;

    // Rare edge-case: revoked after startup. Send user to settings.
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Microphone access required'),
        action: SnackBarAction(
          label: 'Settings',
          onPressed: openAppSettings,
        ),
      ),
    );
    return false;
  }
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
                // Equal-width solid stripes — one per palette color
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.colors
                      .map((c) => Expanded(child: ColoredBox(color: c)))
                      .toList(),
                ),
                // Edit icon overlay for custom palette
                if (widget.isCustom)
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: const BoxDecoration(
                        color: Color(0x99000000),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.edit_rounded,
                        size: 14,
                        color: Colors.white,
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
              colors: [Color(0xFF004d40), Color(0xFF00897b), Color(0xFF26a69a)],
            ),
            borderRadius: BorderRadius.circular(8),
          ),
        );
      case EffectStyle.pulse:
        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFF004d40).withValues(alpha: 0.3),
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
                    color: const Color(0xFF00897b).withValues(alpha: 0.3),
                  ),
                ),
                Container(
                  width: 34, height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF00897b).withValues(alpha: 0.6),
                  ),
                ),
                Container(
                  width: 18, height: 18,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFF26a69a),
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
                    color: Color(0xFF80cbc4),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
                  ),
                ),
              ),
              Expanded(child: Container(color: const Color(0xFF26a69a))),
              Expanded(
                child: Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFF00897b),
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
            color: const Color(0xFFF5F2ED),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Center(
            child: Icon(Icons.flash_on_rounded, size: 40, color: Color(0xFF00897b)),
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
                  color: widget.isSelected ? widget.accentColor : const Color(0xFF2d2d2d),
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
    Color(0xFFFFFFFF), Color(0xFF1A1A1A), Color(0xFFC41E3A), Color(0xFFFF6F61),
    Color(0xFFE8B4B8), Color(0xFFD4AF37), Color(0xFF9CAF88), Color(0xFF008080),
    Color(0xFF00E5FF), Color(0xFF1B3A5C), Color(0xFF5B2C6F), Color(0xFFFF4081),
    Color(0xFFFF9800), Color(0xFFFFEB3B), Color(0xFF4CAF50), Color(0xFF2196F3),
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
                color: AppColors.textSection,
              ),
            ),
            const SizedBox(height: 14),

            // Three color slot cards
            Row(
              children: [
                _buildColorCard(0, _color1, 'Color 1', accent),
                const SizedBox(width: 8),
                _buildColorCard(1, _color2, 'Color 2', accent),
                const SizedBox(width: 8),
                _buildColorCard(2, _color3, 'Accent', accent),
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
                    if (_editingIndex < 2) setState(() => _editingIndex += 1);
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
              onColorSelected: (color) {
                _setActiveColor(color);
                if (_editingIndex < 2) setState(() => _editingIndex += 1);
              },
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
                color: color.computeLuminance() > 0.5 ? Colors.black54 : Colors.white70,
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

