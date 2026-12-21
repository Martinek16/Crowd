import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../app/di.dart';
import '../../../common/crowd_confirm.dart';
import '../../../common/crowd_tokens.dart';
import '../../../common/models.dart';
import '../../../core/analytics.dart';
import '../../../core/app_info.dart';
import '../../../core/beta_telemetry_service.dart';
import '../../../core/consent_record.dart';
import '../../../core/crash_reporter.dart';
import '../../../core/supabase_service.dart';
import 'home_pages.dart';
import 'home_palette.dart';
import 'home_tiles.dart';

/// Settings: plain rows on the bare ground in two sections (how the show
/// behaves, then the app in general), in the colours of the palette picked
/// in "Your show". One card only, for the one thing here that asks something of
/// the user: helping to improve the app.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  /// Each language's own name for itself, so the row reads right whichever
  /// language the app is in. Not translated on purpose.
  static const _languageNames = {
    'de': 'Deutsch',
    'en': 'English',
    'es': 'Español',
    'fr': 'Français',
    'hr': 'Hrvatski',
    'id': 'Bahasa Indonesia',
    'it': 'Italiano',
    'pt': 'Português',
    'sl': 'Slovenščina',
  };

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  void _setPref(String key, bool value) {
    unawaited(ref.read(sharedPreferencesProvider).setBool(key, value));
    setState(() {});
  }

  Future<void> _setOptIn(bool enabled) async {
    final l10n = AppLocalizations.of(context);
    if (!enabled) {
      final confirmed = await CrowdConfirm.show(
        context,
        title: l10n.betaConfirmDisableTitle,
        body: l10n.betaConfirmDisableBody,
        confirmLabel: l10n.betaConfirmDisableCta,
        cancelLabel: l10n.actionCancel,
        destructive: true,
      );
      if (!confirmed || !mounted) return;
    }

    await ref
        .read(sharedPreferencesProvider)
        .setBool('analytics_opt_in', enabled);
    await ConsentRecord.record(
      ref.read(sharedPreferencesProvider),
      granted: enabled,
      appVersion: '${AppInfo.version}+${AppInfo.buildNumber}',
      nowUtc: DateTime.now().toUtc(),
    );
    if (!mounted) return;
    ref.read(analyticsOptInProvider.notifier).state = enabled;
    Analytics.setOptIn(enabled);
    BetaTelemetryService.setOptIn(enabled);
    SupabaseService.setTelemetryOptIn(enabled);
    unawaited(CrashReporter.setOptIn(enabled));
    if (enabled) {
      unawaited(SupabaseService.upsertBetaTester(appVersion: AppInfo.version));
    }
  }

  bool _deletingData = false;

  /// A sheet with every language the app ships, each in its own name. Until
  /// one is picked the app follows the phone, and the phone's language is the
  /// one ticked (owner, 2026-09-30: no separate "phone language" entry). The
  /// pick applies at once, app-wide, and is kept across launches.
  Future<void> _pickLanguage() async {
    final t = CrowdTokens.of(context);
    final current = Localizations.localeOf(context).languageCode;
    // Null is a dismissed sheet.
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: t.surface,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: CrowdTokens.maxSheetWidth),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r16),
        ),
      ),
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: CrowdTokens.s12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final MapEntry(key: code, value: name)
                  in SettingsPage._languageNames.entries)
                InkWell(
                  onTap: () => Navigator.pop(context, code),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(
                      horizontal: CrowdTokens.gutter,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            style: CrowdTokens.body.copyWith(
                              color: HomePalette.ink,
                            ),
                          ),
                        ),
                        if (current == code)
                          const Icon(
                            Icons.check_rounded,
                            size: 24,
                            color: HomePalette.ink,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await ref.read(sharedPreferencesProvider).setString(appLocaleKey, picked);
    if (!mounted) return;
    ref.read(appLocaleProvider.notifier).state = Locale(picked);
  }

  /// Permanently erase server-side anonymous device records and local
  /// telemetry identifiers (GDPR Art. 17). Never fakes success when offline or
  /// if the server RPC fails.
  Future<void> _requestDeletion() async {
    if (_deletingData) return;
    final l10n = AppLocalizations.of(context);
    final go = await CrowdConfirm.show(
      context,
      title: l10n.settingsDeleteData,
      body: l10n.settingsDeleteBody,
      confirmLabel: l10n.settingsDeleteConfirmCta,
      cancelLabel: l10n.actionCancel,
      destructive: true,
    );
    if (!go || !mounted) return;

    _deletingData = true;
    final bool deleted;
    try {
      deleted = await SupabaseService.deleteAllDeviceData();
    } finally {
      _deletingData = false;
    }
    if (!mounted) return;
    if (deleted) {
      ref.read(analyticsOptInProvider.notifier).state = false;
      BetaTelemetryService.setOptIn(false);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          deleted ? l10n.settingsDeleteSuccess : l10n.settingsDeleteFailed,
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = HomePalette.of(
      resolveColors(ref.watch(appStateProvider.select((s) => s.settings))),
    );
    final expanded =
        CrowdTokens.sizeClassOf(context) == CrowdSizeClass.expanded;

    final brightness = ref.watch(musicBrightnessProvider);
    final torch = ref.watch(torchAllowedProvider);
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SubpageSection(l10n.settingsSectionShow),
        _Row(
          palette: palette,
          label: l10n.settingsMusicBrightness,
          value: brightness,
          onTap: () {
            _setPref(musicBrightnessKey, !brightness);
            ref.read(musicBrightnessProvider.notifier).state = !brightness;
          },
        ),
        _Row(
          palette: palette,
          label: l10n.settingsTorch,
          value: torch,
          last: true,
          onTap: () {
            _setPref(torchAllowedKey, !torch);
            ref.read(torchAllowedProvider.notifier).state = !torch;
          },
        ),
        const SizedBox(height: CrowdTokens.s24),
        SubpageSection(l10n.settingsSectionGeneral),
        _Row(
          palette: palette,
          label: l10n.settingsLanguage,
          detail: SettingsPage
              ._languageNames[Localizations.localeOf(context).languageCode],
          onTap: _pickLanguage,
        ),
        _Row(
          palette: palette,
          label: l10n.settingsAbout,
          detail: AppInfo.versionLabel,
          last: true,
          onTap: () => openHomePage(context, HomePage.about),
        ),
      ],
    );

    final improve = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BetaTile(
          palette: palette,
          title: l10n.settingsBetaTitle,
          body: l10n.settingsBetaBody,
          note: l10n.settingsBetaNote,
          enableLabel: l10n.betaConfirmEnableCta,
          disableLabel: l10n.betaConfirmDisableCta,
          value: ref.watch(analyticsOptInProvider),
          onChanged: _setOptIn,
        ),
        const SizedBox(height: CrowdTokens.s8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _requestDeletion,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: CrowdTokens.s4,
                  vertical: CrowdTokens.s12,
                ),
                child: Text(
                  l10n.settingsDeleteData,
                  style: CrowdTokens.tileMeta.copyWith(
                    color: HomePalette.ink.withValues(alpha: 0.65),
                    decoration: TextDecoration.underline,
                    decorationColor: HomePalette.ink.withValues(alpha: 0.45),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return CrowdSubpage(
      title: l10n.homeTileSettings,
      maxWidth: expanded
          ? CrowdTokens.maxExpandedWidth
          : CrowdTokens.maxPageWidth,
      alignFooterToGestureBar: true,
      children: [
        if (expanded)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: rows),
              const SizedBox(width: CrowdTokens.s24),
              Expanded(child: improve),
            ],
          )
        else ...[
          rows,
          const SizedBox(height: CrowdTokens.s24),
          improve,
        ],
      ],
    );
  }
}

/// One setting on one line: its name, then a switch or what is picked now.
class _Row extends StatelessWidget {
  const _Row({
    required this.palette,
    required this.label,
    required this.onTap,
    this.value,
    this.detail,
    this.last = false,
  });

  final HomePalette palette;
  final String label;
  final VoidCallback onTap;
  final bool? value;
  final String? detail;

  /// The last row of a section has no line under it.
  final bool last;

  @override
  Widget build(BuildContext context) {
    final style = CrowdTokens.body.copyWith(
      fontSize: 15,
      height: 20 / 15,
      fontWeight: FontWeight.w500,
      color: HomePalette.ink,
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        toggled: value,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: CrowdTokens.s8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: HomePalette.ink.withValues(alpha: last ? 0 : 0.1),
                ),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  // The detail drops under the label when both do not fit.
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: CrowdTokens.s16,
                    children: [
                      Text(label, style: style),
                      if (detail case final d?)
                        Text(
                          d,
                          style: style.copyWith(
                            fontSize: 13,
                            height: 20 / 13,
                            fontWeight: FontWeight.w400,
                            color: HomePalette.ink.withValues(alpha: 0.65),
                          ),
                        ),
                    ],
                  ),
                ),
                if (value case final on?) ...[
                  const SizedBox(width: CrowdTokens.s16),
                  CrowdToggle(
                    value: on,
                    foreground: on ? palette.start : HomePalette.ink,
                    knob: CrowdTokens.of(context).bg,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
