import 'package:attendance_tracker/core/design/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ConvocationColors', () {
    test('light and dark presets expose every role', () {
      const light = ConvocationColors.light;
      const dark = ConvocationColors.dark;

      expect(light.bg, isNot(dark.bg));
      expect(light.ink, isNot(dark.ink));
      expect(light.present, AppColors.primary);
      expect(light.absent, AppColors.coral);
    });

    test('absentInk is the readable coral ink, independent of danger', () {
      expect(ConvocationColors.light.absentInk, AppColors.coralInk);
      expect(ConvocationColors.dark.absentInk, AppColors.darkAbsent);
      expect(ConvocationColors.light.absentInk, isNot(AppColors.lightDanger));
      expect(ConvocationColors.light.absentInk, isNot(AppColors.coral));
    });

    test('coralInk clears WCAG AA 4.5:1 on the light surface ladder', () {
      double contrastRatio(Color a, Color b) {
        final la = a.computeLuminance();
        final lb = b.computeLuminance();
        final lighter = la > lb ? la : lb;
        final darker = la > lb ? lb : la;
        return (lighter + 0.05) / (darker + 0.05);
      }

      // The surfaces where absent labels actually sit: the page and the card.
      for (final surface in [AppColors.lightBg, AppColors.lightCard]) {
        expect(
          contrastRatio(AppColors.coralInk, surface),
          greaterThanOrEqualTo(4.5),
        );
      }
    });

    test('copyWith overrides only the supplied roles', () {
      final override = ConvocationColors.light.copyWith(
        bg: const Color(0xFFAABBCC),
        ink: const Color(0xFF112233),
      );

      expect(override.bg, const Color(0xFFAABBCC));
      expect(override.ink, const Color(0xFF112233));
      expect(override.present, ConvocationColors.light.present);
      expect(override.cardSoft, ConvocationColors.light.cardSoft);
      expect(override.absentInk, ConvocationColors.light.absentInk);
    });

    test('copyWith can override absentInk', () {
      final override =
          ConvocationColors.light.copyWith(absentInk: const Color(0xFF102030));
      expect(override.absentInk, const Color(0xFF102030));
      expect(override.absent, ConvocationColors.light.absent);
    });

    test('lerp interpolates between two ConvocationColors', () {
      final mid = ConvocationColors.light.lerp(ConvocationColors.dark, 0.5);
      expect(mid, isA<ConvocationColors>());
      expect(mid.bg, isNot(ConvocationColors.light.bg));
      expect(mid.bg, isNot(ConvocationColors.dark.bg));
      expect(mid.absentInk, isNot(ConvocationColors.light.absentInk));
      expect(mid.absentInk, isNot(ConvocationColors.dark.absentInk));
    });

    test('lerp falls back to self when other is null', () {
      final result = ConvocationColors.light.lerp(null, 0.5);
      expect(result, same(ConvocationColors.light));
    });

    test('darkInk3 clears WCAG AA 4.5:1 on every dark surface', () {
      double contrastRatio(Color a, Color b) {
        final double light = a.computeLuminance();
        final double dark = b.computeLuminance();
        final double lighter = light > dark ? light : dark;
        final double darker = light > dark ? dark : light;
        return (lighter + 0.05) / (darker + 0.05);
      }

      const surfaces = <String, Color>{
        'darkBg': AppColors.darkBg,
        'darkBg2': AppColors.darkBg2,
        'darkBg3': AppColors.darkBg3,
        'darkCard': AppColors.darkCard,
        'darkCardSoft': AppColors.darkCardSoft,
      };

      for (final entry in surfaces.entries) {
        expect(
          contrastRatio(AppColors.darkInk3, entry.value),
          greaterThanOrEqualTo(4.5),
          reason: 'darkInk3 on ${entry.key}',
        );
      }
    });

    test('darkInk3 stays below darkInk2 in the hierarchy', () {
      expect(
        AppColors.darkInk3.computeLuminance(),
        lessThan(AppColors.darkInk2.computeLuminance()),
      );
    });
  });
}
