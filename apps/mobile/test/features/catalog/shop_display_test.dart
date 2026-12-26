import 'package:flutter_test/flutter_test.dart';
import 'package:burkibuy/features/catalog/domain/shop_display.dart';
import 'package:burkibuy/features/exports/receipt_pdf.dart' show receiptShopLines;

String _sp(String s) => s.replaceAll(RegExp(r'[\u00a0\u202f]'), ' ');

void main() {
  group('Réglages d\'affichage de la boutique (lot F1)', () {
    test('valeurs des maquettes par défaut ; réglages lus de la console', () {
      const d = ShopDisplay();
      expect(d.discountAsAmount, isTrue);
      expect(d.salesBadgeMin, 0);
      final s = ShopDisplay.fromSettings({
        'shop.discount_as_amount': false,
        'shop.sales_badge_min': 5,
        'shop.sales_badge_cards': false,
        'orders.max_qty_per_item': 4,
        'share.app_url': null,
      });
      expect(s.discountAsAmount, isFalse);
      expect(s.salesBadgeMin, 5);
      expect(s.salesOnCards, isFalse);
      expect(s.salesOnProduct, isTrue);
      expect(s.maxQtyPerItem, 4);
      expect(s.appUrl, '', reason: 'lien vidé dans la console : message sans lien');
    });

    test('remise en montant ou en pourcentage', () {
      expect(_sp(const ShopDisplay().discountLabel(4000, 5000)!), '−1 000 F');
      expect(const ShopDisplay(discountAsAmount: false).discountLabel(4000, 5000), '−20 %');
      expect(const ShopDisplay().discountLabel(5000, 5000), isNull);
      expect(const ShopDisplay().discountLabel(5000, null), isNull);
    });

    test('« N vendus » : seuil et emplacements', () {
      const d = ShopDisplay(salesBadgeMin: 10, salesOnCards: false);
      expect(d.soldShown(12, product: true), 12);
      expect(d.soldShown(9, product: true), isNull);
      expect(d.soldShown(120, product: false), isNull, reason: 'pas sur les cartes');
      expect(const ShopDisplay().soldShown(0, product: true), 0, reason: 'seuil 0 : toujours affiché');
      expect(const ShopDisplay().soldShown(null, product: true), isNull, reason: 'nombre inconnu');
    });

    test('quantité maximale : stock disponible et maximum par article', () {
      expect(const ShopDisplay().maxQuantity(3), 3);
      expect(const ShopDisplay().maxQuantity(null), 999, reason: 'stock inconnu : le serveur contrôle');
      expect(const ShopDisplay(limitToStock: false).maxQuantity(3), 999);
      expect(const ShopDisplay(maxQtyPerItem: 2).maxQuantity(30), 2);
    });

    test('message du partage avec le lien de l\'application', () {
      const d = ShopDisplay();
      expect(
        d.shareText(name: 'T-shirt Burkina Fière', price: '4 000 FCFA'),
        'Regarde « T-shirt Burkina Fière » sur BurkiBuy : 4 000 FCFA. '
        'https://play.google.com/store/apps/details?id=com.fasosoft.burkibuy',
      );
      const sansLien = ShopDisplay(appUrl: '', shareMessage: '{nom} : {prix} au lieu de {ancien_prix} {lien}');
      expect(
        sansLien.shareText(name: 'Mug', price: '3 000 FCFA', oldPrice: '3 500 FCFA'),
        'Mug : 3 000 FCFA au lieu de 3 500 FCFA',
      );
    });

    test('lot F2 : retours, garanties et textes de la fiche réglés dans la console', () {
      final d = ShopDisplay.fromSettings({
        'returns.window_days': 10,
        'returns.enabled': false,
        'payments.proofs_enabled': false,
        'home.guarantees': [
          {'icon': 'gift', 'text': 'Emballage offert', 'enabled': true},
          {'icon': 'return', 'text': 'Retour sous {jours_retour} jours', 'enabled': false},
        ],
      });
      expect(d.returnDays, 10);
      expect(d.returnsEnabled, isFalse);
      expect(d.proofsEnabled, isFalse);
      expect(d.guarantees.first.icon, 'gift');
      expect(d.fill(d.guarantees.last.text), 'Retour sous 10 jours');
      expect(d.reassurance, ShopDisplay.defaultReassurance, reason: 'non réglé : textes d’origine');
      expect(d.toValues()['returns.window_days'], 10);
    });

    test('lot F2 : en-tête du reçu, champs vides omis', () {
      expect(receiptShopLines({'name': 'BurkiBuy', 'whatsapp': '+22667402044'}), ['BurkiBuy · WhatsApp +22667402044']);
      expect(receiptShopLines({'name': 'BurkiBuy', 'city': 'Ouagadougou', 'rccm': 'BF-1', 'ifu': '00X'}), [
        'BurkiBuy',
        'Ouagadougou',
        'RCCM BF-1 · IFU 00X',
      ]);
    });
  });
}
