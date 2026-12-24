import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:burkibuy/design_system/tokens.g.dart';

double _luminance(Color c) {
  double channel(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double contrast(Color a, Color b) {
  final la = _luminance(a), lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  test('Palette de marque inchangée (Design System V1)', () {
    expect(MmColors.primary, const Color(0xFF306E35));
    expect(MmColors.ink, const Color(0xFF111827));
    expect(MmColors.background, const Color(0xFFF9FAFB));
    expect(MmColors.border, const Color(0xFFE5E7EB));
    expect(MmColors.success, const Color(0xFF10B981));
  });

  test('D2 : texte sur orange au niveau WCAG AA (≥ 4,5:1)', () {
    expect(contrast(MmColors.onPrimary, MmColors.primary), greaterThanOrEqualTo(4.5));
  });

  test('D2 : texte sur vert au niveau WCAG AA (≥ 4,5:1)', () {
    expect(contrast(MmColors.onSuccess, MmColors.success), greaterThanOrEqualTo(4.5));
  });

  test('Texte principal sur fond au niveau WCAG AAA (≥ 7:1)', () {
    expect(contrast(MmColors.ink, MmColors.background), greaterThanOrEqualTo(7));
  });

  test('Zone tactile minimale de 48 dp', () => expect(MmSizes.touchTarget, greaterThanOrEqualTo(48)));
}
