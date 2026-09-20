import 'dart:async';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../app/di.dart';
import '../../../audio/latency_calibration.dart';
import '../../../common/app_colors.dart';
import '../../../common/responsive.dart';
import '../../../core/analytics.dart';
import '../../../core/app_info.dart';
import '../../../core/beta_telemetry_service.dart';
import '../../../core/device_param_store.dart';
import '../../../core/dsp_params.dart';
import '../../../core/logger.dart';
import '../../../core/permissions_service.dart';
import '../../../core/supabase_service.dart';
import 'feedback_sheet.dart';
import 'privacy_sheet.dart';

enum _Page { main, privacy, feedback, reset, calibration }

/// App settings + privacy entry point. All secondary items (feedback, reset,
/// privacy text) are rendered as in-sheet sub-pages reached via the header back
/// arrow — never as a second stacked modal.
class SettingsSheet extends ConsumerStatefulWidget {
  const SettingsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => const SettingsSheet(),
    );
  }

  @override
  ConsumerState<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends ConsumerState<SettingsSheet> {
  static const _subtitleColor = Color(0xFF5E6B73);

  _Page _page = _Page.main;
  bool _resetting = false;
  bool _resetConfirm = false;

  // Audio-learning status, read once when the sheet opens. `_hasLearned` is
  // true when this phone has accumulated any tuning overrides; `_learnedSessions`
  // is how many shows fed the learner. Both refresh to 0/false after a reset.
  bool _hasLearned = false;
  int _learnedSessions = 0;
  // How many DSP parameters currently deviate from their defaults (i.e. how
  // many distinct tweaks the learner has dialled in), and how well the last
  // shows tracked the beat (1 − searching share) — both surfaced in the status
  // card so the numbers mean something to the user.
  int _learnedAdjustments = 0;
  double? _beatMatch;

  // Persisted loopback-latency correction (ms), 0 when never measured.
  double _calOffsetMs = 0;
  // Live state of the calibration page: the last measurement, whether a pass is
  // in flight, and the platform error text if the native side refused.
  LatencyCalibrationStats? _calStats;
  bool _calRunning = false;
  String? _calError;
  /// Progress line of the §17.1 sweep (debug builds only), null when idle.
  String? _sweepStatus;

  @override
  void initState() {
    super.initState();
    _loadLearningStatus();
  }

  Future<void> _loadLearningStatus() async {
    final stats = await DeviceParamStore.loadStats();
    final calOffset = await LatencyCalibrationStore.loadOffsetMs();
    if (!mounted) return;
    setState(() {
      _calOffsetMs = calOffset;
      final overrides = DspParams.learnedOverrides();
      _hasLearned = overrides.isNotEmpty;
      _learnedAdjustments = overrides.length;
      _learnedSessions = (stats['session_count'] as int?) ?? 0;
      final searching = (stats['searching_pct'] as num?)?.toDouble();
      _beatMatch = searching == null ? null : (1.0 - searching).clamp(0.0, 1.0);
    });
  }

  String _titleFor(AppLocalizations l10n) {
    switch (_page) {
      case _Page.main:
        return l10n.settingsAndPrivacy;
      case _Page.privacy:
        return l10n.privacyPolicy;
      case _Page.feedback:
        return l10n.privacyFeedbackButton;
      case _Page.reset:
        return l10n.audioLearningTitle;
      case _Page.calibration:
        return l10n.latencyCalTitle;
    }
  }

  void _goBack() {
    if (_page == _Page.main) {
      Navigator.pop(context);
    } else {
      setState(() {
        _page = _Page.main;
        _resetConfirm = false;
        _calStats = null;
        _calError = null;
      });
    }
  }

  Future<void> _doReset() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _resetting = true);
    await DeviceParamStore.reset();
    if (!mounted) return;
    setState(() {
      _resetting = false;
      _resetConfirm = false;
      _hasLearned = false;
      _learnedSessions = 0;
      _learnedAdjustments = 0;
      _beatMatch = null;
      _page = _Page.main;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.privacyResetDone)),
    );
  }

  /// Loopback self-calibration: plays test tones and measures how late this
  /// phone hears its own speaker. The measured offset is the only correction
  /// the goff closed loop cannot find on its own (grid and onsets shift
  /// together), so it is worth exposing to everyone, not just testers.
  Future<void> _runLatencyCalibration() async {
    final micOk = await PermissionsService.ensureMic(
      context: mounted ? context : null,
    );
    if (!micOk || !mounted) return;
    setState(() {
      _calRunning = true;
      _calStats = null;
      _calError = null;
    });
    try {
      final s = await LatencyCalibrator.run();
      if (!mounted) return;
      setState(() => _calStats = s);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _calError = e.message ?? e.code);
    } catch (e) {
      // `calibrateLatency` exists only in the Android plugin, so on iOS the
      // channel answers FlutterMethodNotImplemented and Dart throws
      // MissingPluginException — which is NOT a PlatformException. The typed
      // catch above let it escape: the spinner stopped, both error branches
      // stayed null, and the button showed nothing at all. A silent failure in
      // shipped UI costs one clause; leaving it typed-only costs the report.
      if (!mounted) return;
      setState(() => _calError = e.toString());
    } finally {
      if (mounted) setState(() => _calRunning = false);
    }
  }

  /// The §17.1 sweep: A0 -> delta choice -> gate -> buffer/format sweep, run by
  /// the phone on itself. Debug builds only — it takes minutes, it is not a
  /// user feature, and gating it on [kDebugMode] is also why it needs no ARB
  /// string. The report goes to the log, which is where the owner can copy it
  /// from; nothing about it is persisted and it never writes the store.
  Future<void> _runLatencySweep() async {
    final micOk = await PermissionsService.ensureMic(
      context: mounted ? context : null,
    );
    if (!micOk || !mounted) return;
    setState(() {
      _calRunning = true;
      _calStats = null;
      _calError = null;
      _sweepStatus = 'starting';
    });
    try {
      final report = await LatencySweep.run(
        onProgress: (s) {
          if (mounted) setState(() => _sweepStatus = s);
        },
      );
      AppLogger.i('LatencySweep', '\n$report');
      if (!mounted) return;
      setState(() => _calError = report);
    } catch (e) {
      if (!mounted) return;
      setState(() => _calError = 'sweep failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _calRunning = false;
          _sweepStatus = null;
        });
      }
    }
  }

  Future<void> _saveCalibration(LatencyCalibrationStats s) async {
    await LatencyCalibrationStore.save(s);
    final offset = await LatencyCalibrationStore.loadOffsetMs();
    if (!mounted) return;
    setState(() {
      _calOffsetMs = offset;
      _calStats = null;
    });
  }

  Widget _calibrationPage(BuildContext context, AppLocalizations l10n) {
    const mutedColor = Color(0xFF9EABB2);
    final navBarInset = MediaQuery.of(context).viewPadding.bottom;
    final s = _calStats;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(context.dp(20), context.dp(8),
          context.dp(20), context.dp(28) + navBarInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.latencyCalBody,
            style: TextStyle(
              fontSize: context.sp(12.5),
              height: 1.45,
              color: _subtitleColor,
            ),
          ),
          if (_calOffsetMs != 0) ...[
            SizedBox(height: context.dp(12)),
            Text(
              l10n.latencyCalStored(_calOffsetMs.round()),
              style: TextStyle(
                fontSize: context.sp(12),
                fontWeight: FontWeight.w600,
                color: AppColors.brand,
              ),
            ),
          ],
          SizedBox(height: context.dp(18)),
          if (_calRunning) ...[
            Row(
              children: [
                SizedBox(
                  width: context.dp(18),
                  height: context.dp(18),
                  child: const CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: context.dp(12)),
                Expanded(
                  child: Text(
                    _sweepStatus ?? l10n.latencyCalRunning,
                    style: TextStyle(
                      fontSize: context.sp(12.5),
                      color: _subtitleColor,
                    ),
                  ),
                ),
              ],
            ),
          ] else if (_calError != null) ...[
            Text(l10n.latencyCalFailed,
                style: TextStyle(fontSize: context.sp(12.5), height: 1.45)),
            SizedBox(height: context.dp(8)),
            Text(_calError!,
                style: TextStyle(fontSize: context.sp(10), color: mutedColor)),
          ] else if (s != null && !s.ok && !s.spreadOnlyFailure) ...[
            Text(l10n.latencyCalFailed,
                style: TextStyle(fontSize: context.sp(12.5), height: 1.45)),
            SizedBox(height: context.dp(8)),
            Text(
              '${s.reason} · HAL '
              '${s.halLatencyMs < 0 ? 'n/a' : s.halLatencyMs.toStringAsFixed(1)}'
              '\n${s.debug}',
              style: TextStyle(fontSize: context.sp(10), color: mutedColor),
            ),
          ] else if (s != null) ...[
            Text(
              l10n.latencyCalResult(s.offsetMs.round()),
              style: TextStyle(
                fontSize: context.sp(16),
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            SizedBox(height: context.dp(6)),
            Text(
              s.ok ? l10n.latencyCalGood : l10n.latencyCalNoisy,
              style: TextStyle(
                fontSize: context.sp(12.5),
                height: 1.45,
                color: _subtitleColor,
              ),
            ),
            SizedBox(height: context.dp(8)),
            // Raw numbers for diagnosing a device in the field.
            Text(
              '${s.medianMs.toStringAsFixed(1)} ±${s.spreadMs.toStringAsFixed(1)}'
              ' · HAL ${s.halLatencyMs < 0 ? 'n/a' : s.halLatencyMs.toStringAsFixed(1)}'
              ' · ${s.kept}/${s.played}'
              '${s.ok ? '' : '\n${s.debug}'}',
              style: TextStyle(fontSize: context.sp(10), color: mutedColor),
            ),
            SizedBox(height: context.dp(14)),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => _saveCalibration(s),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                  backgroundColor: AppColors.brand,
                ),
                child: Text(
                    s.ok ? l10n.latencyCalSave : l10n.latencyCalSaveAnyway),
              ),
            ),
          ],
          SizedBox(height: context.dp(14)),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _calRunning ? null : _runLatencyCalibration,
              icon: Icon(Icons.speaker_phone_rounded, size: context.dp(18)),
              label: Text(l10n.latencyCalCta),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(double.infinity, 50),
              ),
            ),
          ),
          // §17.1 sweep — debug builds only, hence the unlocalised label.
          if (kDebugMode)
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: _calRunning ? null : _runLatencySweep,
                child: const Text('Run §17.1 sweep (dev, ~6 min)'),
              ),
            ),
          if (_calOffsetMs != 0 && !_calRunning)
            TextButton(
              onPressed: () async {
                await LatencyCalibrationStore.clear();
                if (!mounted) return;
                setState(() => _calOffsetMs = 0);
              },
              child: Text(l10n.latencyCalClear),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final screenHeight = MediaQuery.of(context).size.height;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: screenHeight * 0.9),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Handle bar
          Container(
            margin: EdgeInsets.only(top: context.dp(12)),
            width: context.dp(36),
            height: context.dp(4),
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          // Header bar — back arrow + title
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(4), context.dp(8), context.dp(4), context.dp(4)),
            child: Row(
              children: [
                IconButton(
                  onPressed: _goBack,
                  icon: const Icon(Icons.arrow_back_ios_new_rounded),
                  color: AppColors.textBody,
                ),
                Expanded(
                  child: Text(
                    _titleFor(l10n),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: context.sp(18),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                SizedBox(width: context.dp(48)),
              ],
            ),
          ),
          Flexible(child: _buildBody(context, l10n)),
          // App version footer — only on the main page. Sub-pages (privacy,
          // feedback, reset) omit it so the version line isn't repeated on
          // every screen.
          if (_page == _Page.main)
            Padding(
              padding: EdgeInsets.fromLTRB(
                context.dp(20),
                context.dp(10),
                context.dp(20),
                context.dp(12) + MediaQuery.of(context).padding.bottom,
              ),
              child: Text(
                'Crowd v${AppInfo.version} · ${l10n.settingsVersionDate}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: context.sp(11),
                  color: const Color(0xFF9EABB2),
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.3,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, AppLocalizations l10n) {
    switch (_page) {
      case _Page.privacy:
        return const PrivacyContent();
      case _Page.feedback:
        return _feedbackPage(context);
      case _Page.reset:
        return _resetPage(context, l10n);
      case _Page.calibration:
        return _calibrationPage(context, l10n);
      case _Page.main:
        return _mainPage(context, l10n);
    }
  }

  Widget _mainPage(BuildContext context, AppLocalizations l10n) {
    final optIn = ref.watch(analyticsOptInProvider);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          context.dp(20), context.dp(4), context.dp(20), context.dp(24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Help improve toggle
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(context.dp(14)),
              border: Border.all(color: AppColors.border),
              boxShadow: const [
                BoxShadow(color: AppColors.shadowAmbient, blurRadius: 2,  offset: Offset(0, 1)),
                BoxShadow(color: AppColors.shadowKey,     blurRadius: 12, offset: Offset(0, 4)),
              ],
            ),
            padding: EdgeInsets.symmetric(
              horizontal: context.dp(16),
              vertical: context.dp(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Title + body sit in a left column; the switch is centered
                // against the WHOLE block on the right, so the text wraps around
                // and "embraces" it instead of everything sitting on one line.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: context.dp(5),
                                  vertical: context.dp(2),
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.brand.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'BETA',
                                  style: TextStyle(
                                    fontSize: context.sp(9),
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                    color: AppColors.brand,
                                  ),
                                ),
                              ),
                              SizedBox(width: context.dp(7)),
                              Expanded(
                                child: Text(
                                  l10n.privacyHelpTitle,
                                  style: TextStyle(
                                    fontSize: context.sp(13),
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: context.dp(2)),
                          Text(
                            l10n.privacyHelpBody,
                            style: TextStyle(
                              fontSize: context.sp(11),
                              height: 1.4,
                              color: _subtitleColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: context.dp(8)),
                    Transform.scale(
                      scale: 0.8,
                      child: Switch.adaptive(
                        value: optIn,
                        activeTrackColor: AppColors.brand,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        // Never flip silently: a confirm dialog gates both
                        // directions so the user can't toggle beta reporting by
                        // accident.
                        onChanged: (v) => _confirmBetaToggle(context, l10n, v),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: context.dp(12)),
                // Short taglines in the app's onboarding voice that actually
                // describe what beta is and what it stores.
                _betaPoint(context, Icons.favorite_outline_rounded,
                    l10n.betaPointHelp),
                _betaPoint(context, Icons.bug_report_outlined,
                    l10n.betaPointData),
                _betaPoint(context, Icons.lock_outline_rounded,
                    l10n.betaPointPrivate),
              ],
            ),
          ),
          SizedBox(height: context.dp(10)),
          _settingsRow(
            context,
            icon: Icons.flag_outlined,
            label: l10n.privacyFeedbackButton,
            onTap: () => setState(() => _page = _Page.feedback),
          ),
          SizedBox(height: context.dp(10)),
          _settingsRow(
            context,
            icon: Icons.graphic_eq_rounded,
            label: l10n.audioLearningTitle,
            onTap: () => setState(() {
              _page = _Page.reset;
              _resetConfirm = false;
            }),
          ),
          SizedBox(height: context.dp(10)),
          _settingsRow(
            context,
            icon: Icons.speaker_phone_rounded,
            label: l10n.latencyCalTitle,
            onTap: () => setState(() {
              _page = _Page.calibration;
              _calStats = null;
              _calError = null;
            }),
          ),
          SizedBox(height: context.dp(10)),
          _settingsRow(
            context,
            icon: Icons.shield_outlined,
            label: l10n.privacyPolicy,
            onTap: () => setState(() => _page = _Page.privacy),
          ),
        ],
      ),
    );
  }

  /// Ask before flipping the beta-reporting switch (either direction), then
  /// apply only if the user confirms. Uses the app's own dialog styling
  /// (cream surface, brand icon header, on-brand CTA) rather than a raw
  /// Material AlertDialog.
  Future<void> _confirmBetaToggle(
      BuildContext context, AppLocalizations l10n, bool enable) async {
    // Turning on is friction-free — enable immediately, no dialog.
    if (enable) {
      _applyBetaOptIn(true);
      return;
    }
    // Turning off asks for confirmation so it isn't switched off by accident.
    // Full-screen page: the system nav/back bar dismisses it (returns null).
    final confirmed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (ctx) => _BetaConfirmDialog(
          icon: Icons.pause_circle_outline_rounded,
          title: l10n.betaConfirmDisableTitle,
          body: l10n.betaConfirmDisableBody,
          confirmLabel: l10n.betaConfirmDisableCta,
          cancelLabel: l10n.actionCancel,
        ),
      ),
    );
    if (confirmed == true) _applyBetaOptIn(false);
  }

  void _applyBetaOptIn(bool v) {
    unawaited(
        ref.read(sharedPreferencesProvider).setBool('analytics_opt_in', v));
    ref.read(analyticsOptInProvider.notifier).state = v;
    Analytics.setOptIn(v);
    BetaTelemetryService.setOptIn(v);
    if (v) {
      unawaited(SupabaseService.upsertBetaTester(appVersion: AppInfo.version));
    }
  }

  /// A single essence bullet inside the beta card (brand-tinted icon chip +
  /// short line).
  Widget _betaPoint(BuildContext context, IconData icon, String text) {
    // Onboarding taglines can carry a newline for the big display; flatten it
    // to a single inline line here.
    final line = text.replaceAll('\n', ' ');
    return Padding(
      padding: EdgeInsets.only(top: context.dp(8)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: context.dp(26),
            height: context.dp(26),
            decoration: BoxDecoration(
              color: AppColors.brand.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(context.dp(8)),
            ),
            child: Icon(icon, size: context.dp(15), color: AppColors.brand),
          ),
          SizedBox(width: context.dp(10)),
          Expanded(
            child: Text(
              line,
              style: TextStyle(
                fontSize: context.sp(11),
                height: 1.35,
                color: _subtitleColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _feedbackPage(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          context.dp(20), context.dp(4), context.dp(20), context.dp(20) + bottom),
      child: FeedbackForm(
        appVersion: AppInfo.version,
        sessionId: Analytics.currentSessionId.isNotEmpty
            ? Analytics.currentSessionId
            : null,
        onSent: () {
          if (mounted) setState(() => _page = _Page.main);
        },
      ),
    );
  }

  Widget _resetPage(BuildContext context, AppLocalizations l10n) {
    const warnColor = Color(0xFFB54708);
    final navBarInset = MediaQuery.of(context).viewPadding.bottom;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(context.dp(20), context.dp(8),
          context.dp(20), context.dp(28) + navBarInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // --- Status card: is learning active, and over how many sessions ---
          _learningStatusCard(context, l10n),
          SizedBox(height: context.dp(16)),

          // One line on what the learner does; the long What/How/When prose was
          // dropped because the page then needed scrolling to reach the reset.
          Text(
            l10n.audioLearningIntro,
            style: TextStyle(
              fontSize: context.sp(12.5),
              height: 1.45,
              color: _subtitleColor,
            ),
          ),

          SizedBox(height: context.dp(20)),
          const Divider(height: 1, color: AppColors.border),
          SizedBox(height: context.dp(16)),

          // --- Reset section ---
          Text(
            l10n.audioLearningResetHeader,
            style: TextStyle(
              fontSize: context.sp(10),
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              color: warnColor,
            ),
          ),
          SizedBox(height: context.dp(8)),
          if (!_resetConfirm) ...[
            // Step 1 — arm the confirmation. Clearly labelled, not destructive yet.
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => setState(() => _resetConfirm = true),
                icon: Icon(Icons.restore_rounded,
                    size: context.dp(18), color: warnColor),
                label: Text(l10n.audioLearningResetCta),
                style: OutlinedButton.styleFrom(
                  foregroundColor: warnColor,
                  side: const BorderSide(color: warnColor, width: 1.5),
                  minimumSize: const Size(double.infinity, 50),
                ),
              ),
            ),
          ] else ...[
            // Step 2 — explicit warning + Cancel / Confirm so the two-step is obvious.
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: context.dp(14),
                vertical: context.dp(12),
              ),
              decoration: BoxDecoration(
                color: warnColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(context.dp(12)),
                border: Border.all(color: warnColor.withValues(alpha: 0.35)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded,
                      size: context.dp(18), color: warnColor),
                  SizedBox(width: context.dp(10)),
                  Expanded(
                    child: Text(
                      l10n.audioLearningResetWarn,
                      style: TextStyle(
                        fontSize: context.sp(13),
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: warnColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: context.dp(12)),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _resetting
                        ? null
                        : () => setState(() => _resetConfirm = false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 50),
                    ),
                    child: Text(l10n.audioLearningCancel),
                  ),
                ),
                SizedBox(width: context.dp(10)),
                Expanded(
                  child: FilledButton(
                    onPressed: _resetting ? null : _doReset,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 50),
                      backgroundColor: warnColor,
                    ),
                    child: _resetting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : Text(l10n.audioLearningResetConfirm),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Compact status card at the top of the Audio learning page — shows whether
  /// this phone has learned anything yet and over how many sessions.
  Widget _learningStatusCard(BuildContext context, AppLocalizations l10n) {
    final active = _hasLearned;
    final accent = active ? AppColors.brand : const Color(0xFF9EABB2);
    final title = active
        ? l10n.audioLearningStatusActive
        : l10n.audioLearningStatusFresh;
    final subtitle = active
        ? l10n.audioLearningSessions(_learnedSessions)
        : l10n.audioLearningStatusFreshSub;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: context.dp(16),
        vertical: context.dp(14),
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(context.dp(14)),
        border: Border.all(color: AppColors.border),
        boxShadow: const [
          BoxShadow(color: AppColors.shadowAmbient, blurRadius: 2,  offset: Offset(0, 1)),
          BoxShadow(color: AppColors.shadowKey,     blurRadius: 12, offset: Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: context.dp(38),
                height: context.dp(38),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  active ? Icons.auto_graph_rounded : Icons.graphic_eq_rounded,
                  size: context.dp(20),
                  color: accent,
                ),
              ),
              SizedBox(width: context.dp(12)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: context.sp(14),
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    SizedBox(height: context.dp(2)),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: context.sp(12),
                        height: 1.3,
                        color: _subtitleColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          // When the learner has data, show a small stat strip.
          if (active) ...[
            SizedBox(height: context.dp(14)),
            Row(
              children: [
                Expanded(
                  child: _statTile(
                    context,
                    icon: Icons.event_repeat_rounded,
                    value: '$_learnedSessions',
                    label: l10n.audioLearningStatSessionsLabel,
                    accent: accent,
                  ),
                ),
                SizedBox(width: context.dp(8)),
                Expanded(
                  child: _statTile(
                    context,
                    icon: Icons.tune_rounded,
                    value: '$_learnedAdjustments',
                    label: l10n.audioLearningStatTweaksLabel,
                    accent: accent,
                  ),
                ),
                SizedBox(width: context.dp(8)),
                Expanded(
                  child: _statTile(
                    context,
                    icon: Icons.music_note_rounded,
                    value: _beatMatchLabel(),
                    label: l10n.audioLearningStatMatchLabel,
                    accent: accent,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// One compact metric in the status card's stat strip: a value over a caption.
  Widget _statTile(
    BuildContext context, {
    required IconData icon,
    required String value,
    required String label,
    required Color accent,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(
        vertical: context.dp(10),
        horizontal: context.dp(8),
      ),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(context.dp(10)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: context.dp(15), color: accent),
          SizedBox(height: context.dp(5)),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: context.sp(14),
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          SizedBox(height: context.dp(1)),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: context.sp(9.5),
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              color: _subtitleColor,
            ),
          ),
        ],
      ),
    );
  }

  /// Beat-match value for the stat strip: how much of the learned shows the
  /// visual stayed locked to the beat (1 − searching share), as a percentage.
  String _beatMatchLabel() {
    final m = _beatMatch;
    if (m == null) return '—';
    return '${(m * 100).round()}%';
  }

  Widget _settingsRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: context.dp(16),
            vertical: context.dp(13),
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(context.dp(14)),
            border: Border.all(color: AppColors.border),
            boxShadow: const [
              BoxShadow(color: AppColors.shadowAmbient, blurRadius: 2,  offset: Offset(0, 1)),
              BoxShadow(color: AppColors.shadowKey,     blurRadius: 12, offset: Offset(0, 4)),
            ],
          ),
          child: Row(
            children: [
              Icon(icon, size: context.dp(18), color: _subtitleColor),
              SizedBox(width: context.dp(12)),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: context.sp(13),
                    fontWeight: FontWeight.w500,
                    color: _subtitleColor,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: context.dp(18),
                color: const Color(0xFF9EABB2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// App-styled confirmation dialog for the beta-reporting toggle. Cream card,
/// brand-tinted icon header, muted body, and a Cancel / brand-filled Confirm
/// pair — matches the onboarding / settings language instead of a raw
/// Material AlertDialog. Returns true (confirm) / false (cancel) via pop.
class _BetaConfirmDialog extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  final String confirmLabel;
  final String cancelLabel;
  const _BetaConfirmDialog({
    required this.icon,
    required this.title,
    required this.body,
    required this.confirmLabel,
    required this.cancelLabel,
  });

  static const _brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [AppColors.brandDeep, AppColors.brand, AppColors.brandMid],
    stops: [0.0, 0.5, 1.0],
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            // Top nav bar: back arrow dismisses (same as cancel).
            Padding(
              padding: EdgeInsets.fromLTRB(
                  context.dp(6), context.dp(6), context.dp(6), 0),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.arrow_back_rounded,
                        color: AppColors.textPrimary, size: context.dp(24)),
                    onPressed: () => Navigator.pop(context, false),
                  ),
                ],
              ),
            ),
            // Onboarding-style body: accent bar → gradient display title →
            // tagline → a brand chip that restates what turning off means.
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: context.dp(28)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: context.dp(56),
                      height: context.dp(4),
                      decoration: BoxDecoration(
                        color: AppColors.brand,
                        borderRadius: BorderRadius.circular(context.dp(2)),
                      ),
                    ),
                    SizedBox(height: context.dp(26)),
                    ShaderMask(
                      shaderCallback: (b) => _brandGradient.createShader(b),
                      blendMode: BlendMode.srcIn,
                      child: Text(
                        title,
                        style: TextStyle(
                          fontFamily: 'Oswald',
                          fontSize: context.sp(40),
                          height: 1.05,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.8,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    SizedBox(height: context.dp(18)),
                    Text(
                      body,
                      style: TextStyle(
                        fontFamily: 'Roboto',
                        fontSize: context.sp(16),
                        height: 1.4,
                        fontWeight: FontWeight.w400,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    SizedBox(height: context.dp(28)),
                    Row(
                      children: [
                        Container(
                          width: context.dp(40),
                          height: context.dp(40),
                          decoration: BoxDecoration(
                            color: AppColors.brand.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(context.dp(12)),
                          ),
                          child: Icon(icon,
                              size: context.dp(22), color: AppColors.brand),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            // Bottom action buttons, pinned above the safe area.
            Padding(
              padding: EdgeInsets.fromLTRB(context.dp(24), 0,
                  context.dp(24), context.dp(20)),
              child: Row(
                children: [
                  Expanded(
                    child: _DialogButton(
                      label: cancelLabel,
                      filled: false,
                      onTap: () => Navigator.pop(context, false),
                    ),
                  ),
                  SizedBox(width: context.dp(12)),
                  Expanded(
                    child: _DialogButton(
                      label: confirmLabel,
                      filled: true,
                      onTap: () => Navigator.pop(context, true),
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

/// One dialog action button. `filled` → brand background (primary/confirm);
/// otherwise a bordered secondary (cancel).
class _DialogButton extends StatelessWidget {
  final String label;
  final bool filled;
  final VoidCallback onTap;
  const _DialogButton({
    required this.label,
    required this.filled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: filled ? AppColors.brand : Colors.transparent,
      borderRadius: BorderRadius.circular(context.dp(14)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(context.dp(14)),
        child: Container(
          height: context.dp(48),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(context.dp(14)),
            border: filled
                ? null
                : Border.all(color: const Color(0xFFD8D2C6)),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: context.sp(14),
              fontWeight: FontWeight.w700,
              color: filled ? Colors.white : AppColors.textBody,
            ),
          ),
        ),
      ),
    );
  }
}
