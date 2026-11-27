import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/common/app_colors.dart';
import 'package:crowd/common/app_input_decoration.dart';
import 'package:crowd/common/crowd_tokens.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  group('AppColors Brand & Anti-Slop verification', () {
    test('brand color harmonizes with CrowdTokens.accentStart (terracotta)', () {
      expect(AppColors.brand, equals(CrowdTokens.light.accentStart));
      expect(AppColors.brand, equals(const Color(0xFFC4472F)));
      expect(AppColors.accent, equals(CrowdTokens.light.accentStart));
    });

    test('amber harmonizes with CrowdTokens.accentQr', () {
      expect(AppColors.amber, equals(CrowdTokens.light.accentQr));
      expect(AppColors.amber, equals(const Color(0xFFC06F1E)));
    });

    test('dark and light backdrop tokens harmonize with CrowdTokens', () {
      expect(AppColors.brandDark, equals(CrowdTokens.dark.heroBg));
      expect(AppColors.brandDeep, equals(CrowdTokens.dark.bg));
      expect(AppColors.brandLight, equals(CrowdTokens.light.bg));
    });

    test('switch active color is Deep Teal matching CrowdTokens.accentJoin', () {
      expect(AppColors.switchActive, equals(CrowdTokens.light.accentJoin));
      expect(AppColors.switchActive, equals(const Color(0xFF0F7C85)));
    });

    test('anti-slop: legacy AI purples/fuchsias are completely purged', () {
      const legacySlopPurples = [
        Color(0xFF8B5CF6), // Tailwind violet
        Color(0xFFD946EF), // Tailwind fuchsia
        Color(0xFF7C3AED), // Tailwind purple
        Color(0xFF2E1065), // Dark violet
        Color(0xFFDDD6FE), // Lavender mist
      ];

      for (final slop in legacySlopPurples) {
        expect(AppColors.brand, isNot(equals(slop)));
        expect(AppColors.accent, isNot(equals(slop)));
        expect(AppColors.brandDark, isNot(equals(slop)));
        expect(AppColors.brandLight, isNot(equals(slop)));
        expect(AppColors.brandMuted, isNot(equals(slop)));
      }
    });

    test('readability: primary text meets high contrast on canvas', () {
      final contrast = _contrast(AppColors.surface, AppColors.textPrimary);
      expect(contrast, greaterThanOrEqualTo(7.0)); // WCAG AAA
    });

    test('readability: body text meets WCAG AA on canvas', () {
      final contrast = _contrast(AppColors.surface, AppColors.textBody);
      expect(contrast, greaterThanOrEqualTo(4.5));
    });

    test('appInputDecoration uses unified Geist font and clean medium radius', () {
      final decoration = appInputDecoration(
        hintText: 'Search',
        focusColor: AppColors.brand,
      );
      expect(decoration.hintStyle?.fontFamily, equals('Geist'));
      expect(decoration.fillColor, equals(AppColors.surfaceAlt));
      final border = decoration.border as OutlineInputBorder;
      expect(border.borderRadius, equals(BorderRadius.circular(AppRadius.medium)));
    });
  });
}
