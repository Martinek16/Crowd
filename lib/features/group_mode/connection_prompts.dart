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
/// not cover the lights. Android: the app turns it on and off itself once
/// allowed (`muteForVisualizer`), so the dialog only opens the system list
/// where Crowd is switched on. iOS gives apps no switch, so the dialog says
/// where it is. Asked once per install; a "not now" is remembered too.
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
  if (!ios && await channel.hasDndPermission()) {
    // Already allowed: nothing to ask, ever.
    await prefs.setBool(dndAskedKey, true);
    return;
  }
  if (!context.mounted) return;
  final l10n = AppLocalizations.of(context);
  await prefs.setBool(dndAskedKey, true);
  if (!context.mounted) return;
  if (ios) {
    await CrowdConfirm.show(
      context,
      title: l10n.dndPromptTitle,
      body: l10n.dndPromptBodyIos,
      confirmLabel: l10n.actionGotIt,
      cancelLabel: null,
    );
    return;
  }
  final ok = await CrowdConfirm.show(
    context,
    title: l10n.dndPromptTitle,
    body: l10n.dndPromptBody,
    confirmLabel: l10n.dndPromptAllow,
    cancelLabel: l10n.actionNotNow,
  );
  if (ok) await channel.requestDndAccess();
}

/// SharedPreferences key: the Do Not Disturb question was asked.
const String dndAskedKey = 'conn_dnd_asked';

/// Whether the Do Not Disturb question is still to be asked.
bool shouldAskDnd(SharedPreferences prefs) =>
    !(prefs.getBool(dndAskedKey) ?? false);
