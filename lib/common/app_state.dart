import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';

/// Immutable application state.
class AppStateData {
  final VisualizerSettings settings;
  final bool groupEnabled;
  final VisualizerRole groupRole;

  const AppStateData({
    required this.settings,
    this.groupEnabled = false,
    this.groupRole = VisualizerRole.host,
  });

  AppStateData copyWith({
    VisualizerSettings? settings,
    bool? groupEnabled,
    VisualizerRole? groupRole,
  }) {
    return AppStateData(
      settings: settings ?? this.settings,
      groupEnabled: groupEnabled ?? this.groupEnabled,
      groupRole: groupRole ?? this.groupRole,
    );
  }
}

/// StateNotifier that manages app-wide state (settings, group mode).
///
/// The user's own picks — palette, effect, custom colours — survive a restart:
/// they are read from [prefs] once here and written back by [setPalette],
/// [setStyle] and [setCustomColors]. Group mode is not stored.
class AppStateNotifier extends StateNotifier<AppStateData> {
  AppStateNotifier([this._prefs])
    : super(AppStateData(settings: loadShowSettings(_prefs)));

  final SharedPreferences? _prefs;

  /// [VisualizerSettings.toJson] of the last pick.
  static const showSettingsKey = 'settings_show';

  /// Teal + orange, Basic: what a new install opens on. Mono is the last tile
  /// in the grid and never the one already selected.
  static VisualizerSettings get defaultSettings =>
      VisualizerSettings(palette: ColorPalette.nature, style: EffectStyle.basic);

  /// The stored pick, or [defaultSettings] when there is none or it does not
  /// parse. A retired palette moves to Fire & Ice, and so does a Custom pick
  /// without both colours — it would otherwise draw white on white.
  static VisualizerSettings loadShowSettings(SharedPreferences? prefs) {
    try {
      // Inside the try: getString throws on a value of another type.
      final raw = prefs?.getString(showSettingsKey);
      if (raw == null) return defaultSettings;
      final s = VisualizerSettings.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      final incompleteCustom =
          s.palette == ColorPalette.custom &&
          (s.customColor1 == null || s.customColor2 == null);
      return s.copyWith(
        palette: incompleteCustom
            ? ColorPalette.nature
            : migrateRetiredPalette(s.palette),
      );
    } catch (_) {
      return defaultSettings;
    }
  }

  void _save() => unawaited(
    _prefs?.setString(showSettingsKey, jsonEncode(state.settings.toJson())),
  );

  void setPalette(ColorPalette palette) {
    state = state.copyWith(settings: state.settings.copyWith(palette: palette));
    _save();
  }

  void setStyle(EffectStyle style) {
    state = state.copyWith(settings: state.settings.copyWith(style: style));
    _save();
  }

  void setCustomColors(Color color1, Color color2, Color color3) {
    state = state.copyWith(
      settings: state.settings.copyWith(
        palette: ColorPalette.custom,
        customColor1: color1,
        customColor2: color2,
        customColor3: color3,
      ),
    );
    _save();
  }

  void setGroupEnabled(bool enabled) {
    state = state.copyWith(groupEnabled: enabled);
  }

  void setGroupRole(VisualizerRole role) {
    state = state.copyWith(groupRole: role);
  }

  /// Update whole settings (used for syncing in group mode).
  void updateSettings(VisualizerSettings settings) {
    state = state.copyWith(settings: settings);
  }
}
