import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../app/di.dart';
import '../../../common/crowd_confirm.dart';
import '../../../common/crowd_tokens.dart';
import '../../../common/models.dart';
import '../../../core/analytics.dart';
import '../../../core/app_info.dart';
import '../../../core/beta_telemetry_service.dart';
import '../../../core/crash_reporter.dart';
import '../../../core/supabase_service.dart';
import '../home_screen.dart' show homeGap;
import 'home_pages.dart';
import 'home_palette.dart';
import 'home_tiles.dart';

/// Settings, on Home's own grid: one card per setting, in the colours of the
/// palette picked in "Your show". Switches light up while they are on.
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
    final palette = HomePalette.of(
      resolveColors(ref.read(appStateProvider).settings),
    );
    final current = Localizations.localeOf(context).languageCode;
    // Null is a dismissed sheet.
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: palette.surface,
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
    final scaler = MediaQuery.textScalerOf(context);
    final expanded =
        CrowdTokens.sizeClassOf(context) == CrowdSizeClass.expanded;
    const gap = SizedBox(width: homeGap, height: homeGap);
    Widget pair(Widget a, Widget b) => Row(
      children: [
        Expanded(child: a),
        gap,
        Expanded(child: b),
      ],
    );

    final brightness = ref.watch(musicBrightnessProvider);
    final torch = ref.watch(torchAllowedProvider);
    final cards = Column(
      children: [
        pair(
          SettingTile(
            palette: palette,
            icon: Icons.brightness_6_outlined,
            label: l10n.settingsMusicBrightness,
            value: brightness,
            onTap: () {
              _setPref(musicBrightnessKey, !brightness);
              ref.read(musicBrightnessProvider.notifier).state = !brightness;
            },
          ),
          SettingTile(
            palette: palette,
            icon: Icons.flashlight_on_outlined,
            label: l10n.settingsTorch,
            value: torch,
            onTap: () {
              _setPref(torchAllowedKey, !torch);
              ref.read(torchAllowedProvider.notifier).state = !torch;
            },
          ),
        ),
        gap,
        pair(
          SettingTile(
            palette: palette,
            icon: Icons.language_rounded,
            label: l10n.settingsLanguage,
            detail: SettingsPage
                ._languageNames[Localizations.localeOf(context).languageCode],
            onTap: _pickLanguage,
          ),
          SettingTile(
            palette: palette,
            icon: Icons.info_outline_rounded,
            label: l10n.settingsAbout,
            detail: AppInfo.versionLabel,
            onTap: () => openHomePage(context, HomePage.about),
          ),
        ),
      ],
    );

    final data = Column(
      children: [
        BetaTile(
          palette: palette,
          title: l10n.settingsBetaTitle,
          body: l10n.settingsBetaBody,
          getTitle: l10n.settingsBetaGet,
          getList: l10n.settingsBetaGetList,
          neverTitle: l10n.settingsBetaNever,
          neverList: l10n.settingsBetaNeverList,
          value: ref.watch(analyticsOptInProvider),
          onChanged: _setOptIn,
        ),
        gap,
        CrowdTile(
          color: palette.surface,
          // Room for a second line once large text needs one.
          height: 32 + scaler.scale(scaler.scale(1) >= 1.5 ? 46 : 24),
          semanticLabel: l10n.settingsDeleteData,
          onTap: _requestDeletion,
          padding: const EdgeInsets.symmetric(horizontal: CrowdTokens.s16),
          child: Row(
            children: [
              Expanded(
                child: WordSafeText(
                  l10n.settingsDeleteData,
                  style: CrowdTokens.body.copyWith(
                    fontSize: 16,
                    color: HomePalette.ink,
                  ),
                ),
              ),
              const Icon(
                Icons.delete_outline_rounded,
                size: 24,
                color: HomePalette.ink,
              ),
            ],
          ),
        ),
      ],
    );

    return CrowdSubpage(
      title: l10n.homeTileSettings,
      background: palette.bg,
      maxWidth: expanded
          ? CrowdTokens.maxExpandedWidth
          : CrowdTokens.maxPageWidth,
      alignFooterToGestureBar: true,
      children: [
        if (expanded)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: cards),
              gap,
              Expanded(child: data),
            ],
          )
        else ...[
          cards,
          gap,
          data,
        ],
      ],
    );
  }
}
