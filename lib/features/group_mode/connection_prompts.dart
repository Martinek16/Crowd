import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../common/crowd_confirm.dart';
import '../../core/app_health_diagnostics.dart';
import '../../core/connectivity_checker.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../platform/channels/device_state_channel.dart';
import 'connection_plan.dart';

/// issue-110: the plain-words dialogs behind `app_conn_guidance_enabled`.
///
/// The owner's brief (2026-12-12): people do not tell Wi-Fi, internet and
/// "connected" apart, so the dialogs name what to do, not the radio. Where
/// the system lets the app do it, one button does it; where it does not,
/// one sentence says where to tap.

/// Show the one step [fix] asks for. Returns once the dialog is closed.
Future<void> showConnectionFixDialog(BuildContext context, ConnFix fix) async {
  if (fix == ConnFix.none || !context.mounted) return;
  final l10n = AppLocalizations.of(context);
  switch (fix) {
    case ConnFix.none:
      return;
    case ConnFix.turnOnWifi:
      if (!Platform.isAndroid) return;
      final ok = await CrowdConfirm.show(
        context,
        title: l10n.connFixRadioTitle,
        body: l10n.connFixRadioBody,
        confirmLabel: l10n.connFixRadioAction,
        cancelLabel: l10n.actionNotNow,
      );
      if (ok) await ConnectivityChecker.turnOnWifi();
    case ConnFix.joinSameNetwork:
      await CrowdConfirm.show(
        context,
        title: l10n.connFixSameTitle,
        body: Platform.isIOS ? l10n.connFixSameBodyIos : l10n.connFixSameBody,
        confirmLabel: l10n.actionGotIt,
        cancelLabel: null,
      );
  }
}

/// Before a show: ask once for Do Not Disturb, so calls and notifications do
/// not cover the lights.
///
/// Strictly separated by platform:
/// - **Android:** asks once for system DND access so [DeviceStateChannel.muteForVisualizer]
///   can silence calls and notifications during the show and restore them on exit.
/// - **iOS:** routed to [_maybeAskDoNotDisturbIos] (clean placeholder for a
///   future iOS-specific Focus / interruption solution).
///
/// [prefs] and [channel] are injected; [isIos] defaults to the platform.
Future<void> maybeAskDoNotDisturb(
  BuildContext context, {
  required SharedPreferences prefs,
  required DeviceStateChannel channel,
  bool? isIos,
}) async {
  if (!AppHealthDiagnostics.instance.connGuidanceEnabled) return;
  if (!shouldAskDnd(prefs)) return;
  final ios = isIos ?? Platform.isIOS;
  if (ios) {
    await _maybeAskDoNotDisturbIos(context, prefs: prefs);
    return;
  }
  await _maybeAskDoNotDisturbAndroid(context, prefs: prefs, channel: channel);
}

Future<void> _maybeAskDoNotDisturbAndroid(
  BuildContext context, {
  required SharedPreferences prefs,
  required DeviceStateChannel channel,
}) async {
  if (await channel.hasDndPermission()) {
    // Already allowed: nothing to ask, ever.
    await prefs.setBool(dndAskedKey, true);
    return;
  }
  if (!context.mounted) return;
  final l10n = AppLocalizations.of(context);
  await prefs.setBool(dndAskedKey, true);
  if (!context.mounted) return;
  final ok = await CrowdConfirm.show(
    context,
    title: l10n.dndPromptTitle,
    body: l10n.dndPromptBody,
    confirmLabel: l10n.dndPromptAllow,
    cancelLabel: l10n.actionNotNow,
  );
  if (ok) await channel.requestDndAccess();
}

/// Reserved hook for an iOS-specific interruption / Focus solution.
/// Intentionally a clean no-op until the iOS flow is implemented.
Future<void> _maybeAskDoNotDisturbIos(
  BuildContext context, {
  required SharedPreferences prefs,
}) async {
  return;
}

/// SharedPreferences key: the Do Not Disturb question was asked.
const String dndAskedKey = 'conn_dnd_asked';

/// Whether the Do Not Disturb question is still to be asked.
bool shouldAskDnd(SharedPreferences prefs) =>
    !(prefs.getBool(dndAskedKey) ?? false);
