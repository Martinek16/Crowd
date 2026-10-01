import 'dart:ui';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
class AppStateNotifier extends StateNotifier<AppStateData> {
  AppStateNotifier()
      : super(AppStateData(
          settings: VisualizerSettings(
            palette: ColorPalette.monochrome,
            style: EffectStyle.basic,
          ),
        ));

  void setPalette(ColorPalette palette) {
    state = state.copyWith(
      settings: state.settings.copyWith(palette: palette),
    );
  }

  /// Manually pick an effect style. Automatically disables auto-effect so
  /// the user's explicit choice isn't overridden on the next audio frame.
  void setStyle(EffectStyle style) {
    state = state.copyWith(
      settings: state.settings.copyWith(style: style, autoEffect: false),
    );
  }

  /// Toggle auto-effect picking (audio-driven effect selection).
  void setAutoEffect(bool enabled) {
    state = state.copyWith(
      settings: state.settings.copyWith(autoEffect: enabled),
    );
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
  }

  void setAutoBrightness(bool enabled) {
    state = state.copyWith(
      settings: state.settings.copyWith(autoBrightness: enabled),
    );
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
