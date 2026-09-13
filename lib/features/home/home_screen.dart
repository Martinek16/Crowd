import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../app/di.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../common/responsive.dart';
import '../../core/analytics.dart';
import '../../core/app_info.dart';
import '../../core/beta_telemetry_service.dart';
import '../../core/device/device_checker.dart';
import '../../core/supabase_service.dart';
import '../group_mode/group_mode_screen.dart';
import '../org_event/my_events_screen.dart';
import '../settings/settings_screen.dart';
import 'widgets/home_header.dart';
import 'widgets/settings_sheet.dart';
import 'widgets/start_button.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  // Org events are not shipped yet — the hidden 10-tap entry is disabled so
  // users cannot reach MyEventsScreen. Flip back to true to re-enable.
  static const bool _orgEntryEnabled = false;

  int _tapCount = 0;
  Timer? _tapResetTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowBetaPrompt());
  }

  Future<void> _maybeShowBetaPrompt() async {
    if (!mounted) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('demo_prompt_done') ?? false) return;
    await prefs.setBool('demo_prompt_done', true);

    if (!mounted) return;
    final accepted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (_) => const _DemoPromptSheet(),
    );

    if (accepted == true && mounted) {
      final p = ref.read(sharedPreferencesProvider);
      await p.setBool('analytics_opt_in', true);
      ref.read(analyticsOptInProvider.notifier).state = true;
      Analytics.setOptIn(true);
      Analytics.betaPromptAccepted();
      BetaTelemetryService.setOptIn(true);
      unawaited(SupabaseService.upsertBetaTester(appVersion: AppInfo.version));
      if (!(p.getBool('analytics_first_open_done') ?? false)) {
        await p.setBool('analytics_first_open_done', true);
        final identity = await DeviceChecker.loadDeviceIdentity();
        Analytics.appFirstOpen(
          osVersion: identity['os_version'] ?? Platform.operatingSystemVersion,
          deviceModel: identity['model'] ?? (Platform.isAndroid ? 'android' : 'ios'),
          appVersion: AppInfo.version,
        );
      }
    }
  }

  @override
  void dispose() {
    _tapResetTimer?.cancel();
    super.dispose();
  }

  void _onHeaderTap() {
    if (!_orgEntryEnabled) return;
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
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: AppColors.surface,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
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
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: RichText(
                          textAlign: TextAlign.center,
                          text: TextSpan(
                            style: TextStyle(
                              fontFamily: 'Roboto',
                              fontSize: context.sp(17),
                              fontWeight: FontWeight.w400,
                              letterSpacing: 0.2,
                              height: 1.4,
                              color: AppColors.textSecondary,
                            ),
                            children: [
                              TextSpan(text: l10n.homeTaglinePrefix),
                              TextSpan(
                                text: l10n.homeTaglineHighlight,
                                style: const TextStyle(
                                  color: AppColors.brand,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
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
                      const _JoinGroupButton(),
                      const Spacer(flex: 1),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.only(bottom: context.dp(18)),
                child: Column(
                  children: [
                    // §15.31: an empty credential is silence, not an error.
                    // A build without --dart-define-from-file runs perfectly,
                    // reads no remote config and uploads no telemetry, and
                    // 1.6.0+42 shipped that way and lost a field session before
                    // anyone noticed. A correctly built APK never renders this.
                    if (!SupabaseService.isInitialized) ...[
                      Container(
                        width: double.infinity,
                        margin: EdgeInsets.only(bottom: context.dp(10)),
                        padding: EdgeInsets.symmetric(
                            horizontal: context.dp(12), vertical: context.dp(8)),
                        decoration: BoxDecoration(
                          color: const Color(0xFFB3261E),
                          borderRadius: BorderRadius.circular(context.dp(8)),
                        ),
                        child: Text(
                          l10n.homeMisbuildNoBackend,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: context.sp(11),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.offline_pin_rounded,
                            size: context.dp(14),
                            color: AppColors.textSecondary,
                          ),
                          SizedBox(width: context.dp(6)),
                          Text(
                            l10n.homeWorksOffline,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: context.sp(11),
                              letterSpacing: 1.4,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(width: context.dp(12)),
                          Icon(
                            Icons.no_accounts_rounded,
                            size: context.dp(14),
                            color: AppColors.textSecondary,
                          ),
                          SizedBox(width: context.dp(6)),
                          Text(
                            l10n.homeNoLogin,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: context.sp(11),
                              letterSpacing: 1.4,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => SettingsSheet.show(context),
                      child: Text(
                        l10n.settingsAndPrivacy,
                        style: TextStyle(
                          color: AppColors.brandDark,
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

  String? _localValidate(String value, AppLocalizations l10n) {
    final v = value.trim();
    if (v.length < 3)             return l10n.usernameErrMin;
    if (v.length > 20)            return l10n.usernameErrMax;
    if (!_validChars.hasMatch(v)) return l10n.usernameErrChars;
    return null;
  }

  Future<void> _confirm() async {
    final l10n = AppLocalizations.of(context);
    final localError = _localValidate(_controller.text, l10n);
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
          _errorText = l10n.usernameErrNotFound;
        });
        unawaited(HapticFeedback.lightImpact());
      }
      return;
    }
    final trimmed = _controller.text.trim();
    await SupabaseService.setOrgUsername(trimmed);
    unawaited(Analytics.identifyUser(trimmed));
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
    final l10n = AppLocalizations.of(context);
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
                l10n.usernameChooseTitle,
                style: TextStyle(
                  fontSize: context.sp(20),
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              SizedBox(height: context.dp(8)),
              Text(
                l10n.usernameChooseSubtitle,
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
                          l10n.actionContinue,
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
  const _JoinGroupButton();

  @override
  State<_JoinGroupButton> createState() => _JoinGroupButtonState();
}

class _JoinGroupButtonState extends State<_JoinGroupButton> {
  double _scale = 1.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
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
                        color: AppColors.brand.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(context.dp(12)),
                      ),
                      child: Icon(
                        Icons.groups_rounded,
                        color: AppColors.brand,
                        size: context.dp(24),
                      ),
                    ),
                    SizedBox(width: context.dp(14)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.joinGroupTitle,
                          style: TextStyle(
                            fontFamily: 'Roboto',
                            color: AppColors.brandDark,
                            fontSize: context.sp(18),
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: context.dp(1)),
                        Text(
                          l10n.joinGroupSubtitle,
                          style: TextStyle(
                            fontFamily: 'Roboto',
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

// ── Beta opt-in prompt ────────────────────────────────────────────────────────

class _DemoPromptSheet extends StatelessWidget {
  const _DemoPromptSheet();

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final l10n = AppLocalizations.of(context);

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(24, 20, 24, 28 + bottomPad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36, height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            l10n.betaTitle,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
              height: 1.2,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Text(
            l10n.betaBody,
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textSecondary,
              height: 1.5,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                _InfoRow(icon: Icons.devices_rounded,      text: l10n.betaInfoDevice),
                _InfoRow(icon: Icons.network_wifi_rounded, text: l10n.betaInfoNetwork),
                _InfoRow(icon: Icons.bar_chart_rounded,    text: l10n.betaInfoPerformance),
                _InfoRow(icon: Icons.block_rounded,        text: l10n.betaInfoNoPersonal),
              ],
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
              child: Text(l10n.betaJoin, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.betaSkip, style: const TextStyle(fontSize: 15, color: AppColors.textSecondary)),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String text;
  const _InfoRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(icon, size: 15, color: AppColors.brand),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 13, color: AppColors.textBody)),
          ),
        ],
      ),
    );
  }
}
