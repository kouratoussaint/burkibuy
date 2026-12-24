import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:burkibuy/core/format/date_time.dart';
import 'package:burkibuy/design_system/tokens.g.dart';
import 'package:burkibuy/features/loyalty/data/loyalty_repository.dart';
import 'package:burkibuy/features/orders/presentation/my_orders_section.dart';
import 'package:burkibuy/features/profile/domain/avatar_crop.dart';

/// Corrections du 19/12/2026 : heure partout, couleur des commandes, recadrage de la photo, points du premier avis.
void main() {
  test('date et heure : « 19/12/2026 à 13:20 »', () {
    final d = DateTime(2026, 12, 19, 13, 20);
    expect(mmDateTime(d), '19/12/2026 à 13:20');
    expect(mmDate(DateTime(2026, 1, 5, 7, 3)), '05/01/2026');
    expect(mmTime(DateTime(2026, 1, 5, 7, 3)), '07:03');
  });

  test('bande des commandes : verte terminée, grise annulée, orange en cours', () {
    for (final s in ['delivered', 'collected', 'closed']) {
      expect(MyOrderCard.stageColor(s), MmColors.success, reason: s);
    }
    expect(MyOrderCard.stageColor('cancelled'), MmColors.disabled);
    expect(MyOrderCard.stageColor('returned'), MmColors.disabled);
    for (final s in ['received', 'approved', 'production_preparation', 'out_for_delivery', 'delivery_failed']) {
      expect(MyOrderCard.stageColor(s), MmColors.primary, reason: s);
    }
  });

  test('photo de profil : seule la partie gardée est envoyée, en JPEG', () {
    final src = img.Image(width: 400, height: 200);
    img.fill(src, color: img.ColorRgb8(48, 110, 53));
    final png = Uint8List.fromList(img.encodePng(src));
    final out = img.decodeJpg(cropAvatar((png, 0.25, 0, 0.5, 1)))!;
    expect(out.width, 200);
    expect(out.height, 200);
  });

  test('photo de profil : 800 px au plus', () {
    final src = img.Image(width: 1600, height: 1600);
    final png = Uint8List.fromList(img.encodePng(src));
    final out = img.decodeJpg(cropAvatar((png, 0, 0, 1, 1)))!;
    expect(out.width, 800);
  });

  test('fidélité : points du premier avis lus et renvoyés (2 par défaut)', () {
    expect(const LoyaltyConfig().reviewPoints, 2);
    final c = LoyaltyConfig.fromJson({'review_on': false, 'review_points': 4});
    expect(c.reviewOn, isFalse);
    expect(c.toJson()['review_points'], 4);
  });
}
