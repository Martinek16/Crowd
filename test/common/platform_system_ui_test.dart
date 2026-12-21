import 'package:crowd/common/platform_system_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('platformOverlayStyle', () {
    test('Android sets only Android status/nav bar fields, never iOS statusBarBrightness', () {
      final style = platformOverlayStyle(
        iconBrightness: Brightness.light,
        isAndroidOverride: true,
        isIosOverride: false,
      );
      expect(style.statusBarColor, Colors.transparent);
      expect(style.statusBarIconBrightness, Brightness.light);
      expect(style.systemNavigationBarColor, Colors.transparent);
      expect(style.systemNavigationBarIconBrightness, Brightness.light);
      expect(style.statusBarBrightness, isNull);
    });

    test('iOS sets only iOS statusBarBrightness, never Android nav bar fields', () {
      final lightIcons = platformOverlayStyle(
        iconBrightness: Brightness.light,
        isAndroidOverride: false,
        isIosOverride: true,
      );
      expect(lightIcons.statusBarBrightness, Brightness.dark);
      expect(lightIcons.statusBarColor, isNull);
      expect(lightIcons.statusBarIconBrightness, isNull);
      expect(lightIcons.systemNavigationBarColor, isNull);
      expect(lightIcons.systemNavigationBarIconBrightness, isNull);

      final darkIcons = platformOverlayStyle(
        iconBrightness: Brightness.dark,
        isAndroidOverride: false,
        isIosOverride: true,
      );
      expect(darkIcons.statusBarBrightness, Brightness.light);
    });
  });

  group('isLicencePackageAllowedForPlatform', () {
    test('Android build excludes iOS, Apple, Foundation, desktop, and web packages', () {
      expect(
        isLicencePackageAllowedForPlatform(
          'permission_handler_apple',
          isAndroidOverride: true,
          isIosOverride: false,
        ),
        isFalse,
      );
      expect(
        isLicencePackageAllowedForPlatform(
          'url_launcher_ios',
          isAndroidOverride: true,
          isIosOverride: false,
        ),
        isFalse,
      );
      expect(
        isLicencePackageAllowedForPlatform(
          'path_provider_foundation',
          isAndroidOverride: true,
          isIosOverride: false,
        ),
        isFalse,
      );
      expect(
        isLicencePackageAllowedForPlatform(
          'screen_brightness_macos',
          isAndroidOverride: true,
          isIosOverride: false,
        ),
        isFalse,
      );
      expect(
        isLicencePackageAllowedForPlatform(
          'win32',
          isAndroidOverride: true,
          isIosOverride: false,
        ),
        isFalse,
      );
      expect(
        isLicencePackageAllowedForPlatform(
          'path_provider_android',
          isAndroidOverride: true,
          isIosOverride: false,
        ),
        isTrue,
      );
      expect(
        isLicencePackageAllowedForPlatform(
          'flutter_displaymode',
          isAndroidOverride: true,
          isIosOverride: false,
        ),
        isTrue,
      );
      expect(
        isLicencePackageAllowedForPlatform(
          'Geist',
          isAndroidOverride: true,
          isIosOverride: false,
        ),
        isTrue,
      );
    });

    test('iOS build excludes Android, desktop, and web packages', () {
      expect(
        isLicencePackageAllowedForPlatform(
          'path_provider_android',
          isAndroidOverride: false,
          isIosOverride: true,
        ),
        isFalse,
      );
      expect(
        isLicencePackageAllowedForPlatform(
          'flutter_displaymode',
          isAndroidOverride: false,
          isIosOverride: true,
        ),
        isFalse,
      );
      expect(
        isLicencePackageAllowedForPlatform(
          'url_launcher_windows',
          isAndroidOverride: false,
          isIosOverride: true,
        ),
        isFalse,
      );
      expect(
        isLicencePackageAllowedForPlatform(
          'url_launcher_ios',
          isAndroidOverride: false,
          isIosOverride: true,
        ),
        isTrue,
      );
      expect(
        isLicencePackageAllowedForPlatform(
          'permission_handler_apple',
          isAndroidOverride: false,
          isIosOverride: true,
        ),
        isTrue,
      );
    });
  });
}
