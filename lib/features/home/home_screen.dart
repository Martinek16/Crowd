import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../common/responsive.dart';
import '../../core/analytics.dart';
import '../../core/supabase_service.dart';
import '../group_mode/group_mode_screen.dart';
import '../org_event/my_events_screen.dart';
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

  Future<void> _showOrgEventDialog() async {
    final username = await SupabaseService.getOrgUsername();
    if (!mounted) return;

    if (username == null) {
      final confirmed = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => const _UsernameEntrySheet(),
      );
      if (confirmed != true || !mounted) return;
    }

    if (mounted) {
      unawaited(Navigator.of(context).push(appRoute(const MyEventsScreen())));
    }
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
// Join Group button with press feedback
// =============================================================================

// =============================================================================
// Username entry sheet — shown once on first org-event access
// =============================================================================

class _UsernameEntrySheet extends StatefulWidget {
  const _UsernameEntrySheet();

  @override
  State<_UsernameEntrySheet> createState() => _UsernameEntrySheetState();
}

class _UsernameEntrySheetState extends State<_UsernameEntrySheet> {
  final _controller = TextEditingController();
  String? _errorText;
  bool _saving = false;

  static final _validChars = RegExp(r'^[a-zA-Z0-9_]+$');

  String? _localValidate(String value) {
    final v = value.trim();
    if (v.length < 3)             return 'Min 3 characters';
    if (v.length > 20)            return 'Max 20 characters';
    if (!_validChars.hasMatch(v)) return 'Letters, numbers and _ only';
    return null;
  }

  Future<void> _confirm() async {
    final localError = _localValidate(_controller.text);
    if (localError != null) {
      setState(() => _errorText = localError);
      unawaited(HapticFeedback.lightImpact());
      return;
    }
    setState(() { _saving = true; _errorText = null; });
    final valid = await SupabaseService.validateOrgUsername(_controller.text);
    if (!valid) {
      if (mounted) {
        setState(() {
          _saving    = false;
          _errorText = 'Username not found. Contact support to get access.';
        });
        unawaited(HapticFeedback.lightImpact());
      }
      return;
    }
    await SupabaseService.setOrgUsername(_controller.text.trim());
    if (mounted) Navigator.pop(context, true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accent;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              context.dp(24), context.dp(28), context.dp(24), context.dp(24)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: context.dp(36), height: context.dp(4),
                  decoration: BoxDecoration(
                    color: Colors.black12,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              SizedBox(height: context.dp(24)),
              Text(
                'Choose a username',
                style: TextStyle(
                  fontSize: context.sp(20),
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: context.dp(8)),
              Text(
                'Use the same username on any device to access your events.',
                style: TextStyle(
                  fontSize: context.sp(13),
                  color: AppColors.textSecondary,
                ),
              ),
              SizedBox(height: context.dp(24)),
              TextField(
                controller: _controller,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _confirm(),
                onChanged: (_) {
                  if (_errorText != null) setState(() => _errorText = null);
                },
                style: TextStyle(
                  fontSize: context.sp(16),
                  color: AppColors.textPrimary,
                ),
                decoration: InputDecoration(
                  errorText: _errorText,
                  prefixIcon: Icon(Icons.alternate_email_rounded,
                      size: context.dp(20), color: AppColors.textHint),
                  filled: true,
                  fillColor: Colors.black.withValues(alpha: 0.04),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: accent, width: 1.5),
                  ),
                  errorBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Colors.redAccent),
                  ),
                  focusedErrorBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
                  ),
                ),
              ),
              SizedBox(height: context.dp(20)),
              SizedBox(
                width: double.infinity,
                height: context.dp(52),
                child: FilledButton(
                  onPressed: _saving ? null : _confirm,
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _saving
                      ? SizedBox(
                          width: context.dp(20), height: context.dp(20),
                          child: const CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          'Continue',
                          style: TextStyle(
                            fontSize: context.sp(16),
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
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
