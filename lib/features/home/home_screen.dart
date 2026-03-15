import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/di.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../common/models.dart';
import '../../common/responsive.dart';
import '../../core/analytics.dart';
import '../../core/supabase_service.dart';
import '../group_mode/group_mode_screen.dart';
import '../group_mode/org_dash_screen.dart';
import '../settings/settings_screen.dart';
import 'widgets/home_header.dart';
import 'widgets/privacy_sheet.dart';
import 'widgets/start_button.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _visible = false;
  int _tapCount = 0;
  Timer? _tapResetTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _tapResetTimer?.cancel();
    super.dispose();
  }

  void _onHeaderTap() {
    _tapResetTimer?.cancel();
    _tapResetTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _tapCount = 0);
    });
    setState(() => _tapCount++);
    if (_tapCount >= 10) {
      _tapResetTimer?.cancel();
      setState(() => _tapCount = 0);
      HapticFeedback.heavyImpact();
      _showOrgEventDialog();
    }
  }

  void _showOrgEventDialog() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF7F4EE),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _OrgEventSheet(
        onSuccess: (event) {
          // Apply effect style
          final effectName = event['effect_style'] as String?;
          if (effectName != null) {
            final style = EffectStyle.values.firstWhere(
              (s) => s.name == effectName,
              orElse: () => EffectStyle.pulse,
            );
            ref.read(appStateProvider.notifier).setStyle(style);
          }
          // Apply palette
          final paletteName = event['palette'] as String?;
          if (paletteName != null) {
            final palette = ColorPalette.values.firstWhere(
              (p) => p.name == paletteName,
              orElse: () => ColorPalette.energy,
            );
            ref.read(appStateProvider.notifier).setPalette(palette);
          }
          Navigator.of(context).push(appRoute(OrgDashScreen(event: event)));
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const subtitleColor = Color(0xFF658386);

    return Scaffold(
      backgroundColor: AppColors.surface,
      resizeToAvoidBottomInset: false,
      body: AnimatedOpacity(
        opacity: _visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  child: Column(
                    children: [
                      const Spacer(flex: 3),
                      GestureDetector(
                        onTap: _onHeaderTap,
                        behavior: HitTestBehavior.opaque,
                        child: const HomeHeader(),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Text(
                          'TURN YOUR PHONE INTO A LIGHT SHOW',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: context.sp(12),
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.6,
                            color: subtitleColor,
                          ),
                        ),
                      ),
                      const Spacer(flex: 5),
                      StartButton(
                        onTap: () {
                          HapticFeedback.mediumImpact();
                          Analytics.capture('start_tapped');
                          Navigator.push(context, appRoute(const SettingsScreen()));
                        },
                      ),
                      const SizedBox(height: 12),
                      _JoinGroupButton(colorScheme: colorScheme),
                      const Spacer(flex: 1),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.only(bottom: context.dp(18)),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.offline_pin_rounded,
                          size: context.dp(14),
                          color: Colors.black38,
                        ),
                        SizedBox(width: context.dp(6)),
                        Text(
                          'WORKS OFFLINE',
                          style: TextStyle(
                            color: Colors.black38,
                            fontSize: context.sp(11),
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(width: context.dp(12)),
                        Container(
                          width: 4,
                          height: 4,
                          decoration: const BoxDecoration(
                            color: Colors.black26,
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(width: context.dp(12)),
                        Icon(
                          Icons.no_accounts_rounded,
                          size: context.dp(14),
                          color: Colors.black38,
                        ),
                        SizedBox(width: context.dp(6)),
                        Text(
                          'NO LOGIN',
                          style: TextStyle(
                            color: Colors.black38,
                            fontSize: context.sp(11),
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: () => PrivacySheet.show(context),
                      child: Text(
                        'Privacy Policy',
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontSize: context.sp(12),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Organised Event Sheet — opened via 10-tap easter egg on the Crowd logo
// =============================================================================

class _OrgEventSheet extends StatefulWidget {
  final void Function(Map<String, dynamic> event) onSuccess;

  const _OrgEventSheet({required this.onSuccess});

  @override
  State<_OrgEventSheet> createState() => _OrgEventSheetState();
}

class _OrgEventSheetState extends State<_OrgEventSheet> {
  final _codeController = TextEditingController();
  bool _loading = false;
  bool _notFound = false;
  bool _networkError = false;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final code = _codeController.text.trim().toUpperCase();
    if (code.isEmpty) return;

    setState(() {
      _loading = true;
      _notFound = false;
      _networkError = false;
    });

    try {
      final event = await SupabaseService.fetchEvent(code);
      if (!mounted) return;

      if (event == null) {
        setState(() { _loading = false; _notFound = true; });
        return;
      }

      Navigator.of(context).pop();
      widget.onSuccess(event);
    } catch (_) {
      if (!mounted) return;
      setState(() { _loading = false; _networkError = true; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final hasError = _notFound || _networkError;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Handle bar
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          // Header: title + close button
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Organised Event',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF121717),
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Enter your event code to open the dashboard.',
                        style: TextStyle(
                          fontSize: 13,
                          color: Color(0xFF8A9BA5),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                  iconSize: 20,
                  color: const Color(0xFF9EADB5),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                ),
              ],
            ),
          ),
          // Code input
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
            child: TextField(
              controller: _codeController,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                TextInputFormatter.withFunction(
                  (old, new_) => new_.copyWith(
                    text: new_.text.toUpperCase(),
                    selection: new_.selection,
                  ),
                ),
              ],
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _connect(),
              onChanged: (_) {
                if (_notFound || _networkError) {
                  setState(() { _notFound = false; _networkError = false; });
                }
              },
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                letterSpacing: 2.5,
                color: Color(0xFF121717),
              ),
              decoration: InputDecoration(
                hintText: 'EVENT CODE',
                hintStyle: const TextStyle(
                  fontSize: 15,
                  letterSpacing: 2,
                  color: Color(0xFFB0BEC5),
                  fontWeight: FontWeight.w400,
                ),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: hasError ? const Color(0xFFD94040) : Colors.black12,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: hasError ? const Color(0xFFD94040) : const Color(0xFF1FA2AD),
                    width: 1.5,
                  ),
                ),
                errorText: _notFound
                    ? 'Code not found'
                    : _networkError
                        ? 'Could not connect — check your internet'
                        : null,
                errorStyle: const TextStyle(fontSize: 12, color: Color(0xFFD94040)),
              ),
            ),
          ),
          // Connect button
          Padding(
            padding: EdgeInsets.fromLTRB(24, 16, 24, 24 + bottomPadding),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _loading ? null : _connect,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 54),
                ),
                child: _loading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Connect',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Join Group button with press feedback
// =============================================================================

class _JoinGroupButton extends StatefulWidget {
  final ColorScheme colorScheme;

  const _JoinGroupButton({required this.colorScheme});

  @override
  State<_JoinGroupButton> createState() => _JoinGroupButtonState();
}

class _JoinGroupButtonState extends State<_JoinGroupButton> {
  double _scale = 1.0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _scale = 0.97),
      onTapUp: (_) {
        setState(() => _scale = 1.0);
        HapticFeedback.mediumImpact();
        Analytics.capture('join_group_tapped');
        Navigator.push(context, appRoute(const GroupModeScreen()));
      },
      onTapCancel: () => setState(() => _scale = 1.0),
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(context.dp(16)),
            border: Border.all(
              color: Colors.black12,
              width: 1,
            ),
          ),
          child: Padding(
            padding: EdgeInsets.all(context.dp(18)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      height: context.dp(40),
                      width: context.dp(40),
                      decoration: BoxDecoration(
                        color: widget.colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(context.dp(12)),
                      ),
                      child: Icon(
                        Icons.groups_rounded,
                        color: widget.colorScheme.primary,
                        size: context.dp(24),
                      ),
                    ),
                    SizedBox(width: context.dp(14)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Join Group',
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: context.sp(18),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        SizedBox(height: context.dp(4)),
                        Text(
                          'Join a friend\'s light show',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: context.sp(12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: context.dp(16),
                  color: AppColors.textHint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
