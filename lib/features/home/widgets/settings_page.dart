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
import '../../../common/crowd_sheet.dart';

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
    final current = Localizations.localeOf(context).languageCode;
    // Null is a dismissed sheet.
    final picked = await showCrowdSheet<String>(
      context: context,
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
    // As Home and app.dart build it: the UI twins, main colour as the accent.
    final settings = ref.watch(appStateProvider.select((s) => s.settings));
    final palette = HomePalette.of(
      resolveUiColors(settings),
      accentOverride: curatedPaletteSpecs[settings.palette]?.uiAccentStart,
    );
    final expanded =
        CrowdTokens.sizeClassOf(context) == CrowdSizeClass.expanded;

    final brightness = ref.watch(musicBrightnessProvider);
    final optIn = ref.watch(analyticsOptInProvider);
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SubpageSection(l10n.settingsSectionShow),
        SettingsRow(
          palette: palette,
          icon: Icons.brightness_6_rounded,
          label: l10n.settingsMusicBrightness,
          value: brightness,
          onTap: () {
            _setPref(musicBrightnessKey, !brightness);
            ref.read(musicBrightnessProvider.notifier).state = !brightness;
          },
        ),
        SettingsRow(
          palette: palette,
          icon: Icons.health_and_safety_rounded,
          label: l10n.settingsSafety,
          last: true,
          chevron: true,
          onTap: () => openHomePage(context, HomePage.safety),
        ),
        const SizedBox(height: CrowdTokens.s16),
        SubpageSection(l10n.settingsSectionGeneral),
        SettingsRow(
          palette: palette,
          icon: Icons.language_rounded,
          label: l10n.settingsLanguage,
          detail: SettingsPage
              ._languageNames[Localizations.localeOf(context).languageCode],
          chevron: true,
          onTap: _pickLanguage,
        ),
        SettingsRow(
          palette: palette,
          icon: Icons.delete_outline_rounded,
          label: l10n.settingsDeleteData,
          chevron: true,
          onTap: _requestDeletion,
        ),
        SettingsRow(
          palette: palette,
          icon: Icons.info_outline_rounded,
          label: l10n.settingsAbout,
          last: true,
          chevron: true,
          onTap: () => openHomePage(context, HomePage.about),
        ),
      ],
    );

    // Last on the page, under the settings: the one thing here that asks
    // something of the user.
    final improve = BetaTile(
      palette: palette,
      title: l10n.settingsBetaTitle,
      body: l10n.settingsBetaBody,
      points: [
        l10n.settingsBetaPoint1,
        l10n.settingsBetaPoint2,
        l10n.settingsBetaPoint3,
      ],
      never: l10n.settingsBetaNever,
      value: optIn,
      onChanged: _setOptIn,
    );

    return CrowdSubpage(
      title: l10n.homeTileSettings,
      maxWidth: expanded
          ? CrowdTokens.maxExpandedWidth
          : CrowdTokens.maxPageWidth,
      alignFooterToGestureBar: true,
      contentGap: CrowdTokens.s8,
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
          const SizedBox(height: CrowdTokens.s16),
          improve,
        ],
      ],
    );
  }
}

/// One setting on one line: its name (and, under it, a few words if needed),
/// then a switch or what is picked now.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.palette,
    required this.label,
    required this.onTap,
    required this.icon,
    this.value,
    this.detail,
    this.body,
    this.chevron = false,
    this.last = false,
  });

  final HomePalette palette;
  final IconData icon;
  final String label;

  /// A row that opens something shows an arrow on its right.
  final bool chevron;
  final VoidCallback onTap;
  final bool? value;
  final String? detail;

  /// What the setting does, on its own line under the name.
  final String? body;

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
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(vertical: CrowdTokens.s4),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: HomePalette.ink.withValues(alpha: last ? 0 : 0.1),
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 22,
                  color: HomePalette.ink.withValues(alpha: 0.8),
                ),
                const SizedBox(width: CrowdTokens.s16),
                Expanded(
                  // The detail drops under the label when both do not fit.
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: CrowdTokens.s16,
                    children: [
                      if (body case final b?)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: style),
                            Text(
                              b,
                              style: style.copyWith(
                                fontSize: 12,
                                height: 16 / 12,
                                fontWeight: FontWeight.w400,
                                color: HomePalette.ink.withValues(alpha: 0.65),
                              ),
                            ),
                          ],
                        )
                      else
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
                  CrowdToggle(value: on),
                ],
                if (chevron) ...[
                  const SizedBox(width: CrowdTokens.s8),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 22,
                    color: HomePalette.ink.withValues(alpha: 0.5),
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
