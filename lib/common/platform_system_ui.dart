import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Builds a strictly platform-scoped [SystemUiOverlayStyle].
///
/// Android receives only Android status/navigation bar properties; iOS
/// receives only iOS [SystemUiOverlayStyle.statusBarBrightness].
SystemUiOverlayStyle platformOverlayStyle({
  required Brightness iconBrightness,
  Color androidNavBarColor = Colors.transparent,
  bool androidNavBarContrastEnforced = false,
  bool? isAndroidOverride,
  bool? isIosOverride,
}) {
  final isAndroid = isAndroidOverride ?? Platform.isAndroid;
  final isIos = isIosOverride ?? Platform.isIOS;

  if (isIos) {
    // On iOS, statusBarBrightness describes the background behind the icons:
    // dark background -> light icons; light background -> dark icons.
    return SystemUiOverlayStyle(
      statusBarBrightness: iconBrightness == Brightness.light
          ? Brightness.dark
          : Brightness.light,
    );
  }

  if (isAndroid) {
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: iconBrightness,
      systemNavigationBarColor: androidNavBarColor,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: androidNavBarContrastEnforced,
      systemNavigationBarIconBrightness: iconBrightness,
    );
  }

  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: iconBrightness,
  );
}

/// Suffixes / exact names of desktop & web federated packages that never ship
/// on mobile builds and should not clutter mobile open-source licence screens.
const Set<String> _nonMobileExactPackages = {
  'flutter_web_plugins',
  'win32',
  'xdg_directories',
  'gtk',
  'dbus',
  'web',
};

const List<String> _nonMobileSuffixes = [
  '_linux',
  '_windows',
  '_macos',
  '_web',
  '_ohos',
  '_html',
];

const Set<String> _androidOnlyExactPackages = {
  'flutter_displaymode',
};

const Set<String> _iosOnlyExactPackages = {
  'objective_c',
  'cupertino_icons',
};

/// Returns true if [packageName] belongs on the active mobile platform's
/// open-source licences screen.
///
/// - Android builds exclude iOS/Apple/Foundation and desktop/web packages.
/// - iOS builds exclude Android-only and desktop/web packages.
bool isLicencePackageAllowedForPlatform(
  String packageName, {
  bool? isAndroidOverride,
  bool? isIosOverride,
}) {
  final name = packageName.trim().toLowerCase();
  if (name.isEmpty) return false;

  if (_nonMobileExactPackages.contains(name)) return false;
  for (final suffix in _nonMobileSuffixes) {
    if (name.endsWith(suffix)) return false;
  }

  final isAndroid = isAndroidOverride ?? Platform.isAndroid;
  final isIos = isIosOverride ?? Platform.isIOS;

  if (isAndroid) {
    if (_iosOnlyExactPackages.contains(name)) return false;
    if (name.endsWith('_ios') ||
        name.endsWith('_apple') ||
        name.endsWith('_darwin') ||
        name.endsWith('_foundation')) {
      return false;
    }
  } else if (isIos) {
    if (_androidOnlyExactPackages.contains(name)) return false;
    if (name.endsWith('_android')) {
      return false;
    }
  }

  return true;
}
