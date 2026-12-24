import 'package:flutter_test/flutter_test.dart';
import 'package:burkibuy/features/catalog/data/catalog_repository.dart';
import 'package:burkibuy/features/catalog/domain/catalog_helpers.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/admin/admin_product_editor_page.dart' show parseFcfa;

/// Mêmes cas que le test de la base 18 (private.variant_price).
void main() {
  final now = DateTime(2026, 12, 15, 12);
  ShopProduct product({int? price = 5000, int? promo, DateTime? start, DateTime? end}) => ShopProduct.fromJson({
    'id': 'p',
    'slug': 'tshirt-burkina',
    'name': 'T-shirt Burkina',
    'price_fcfa': price,
    'promo_price_fcfa': promo,
    'promo_starts_at': start?.toIso8601String(),
    'promo_ends_at': end?.toIso8601String(),
    'product_variants': [
      {'id': 'm', 'sku': 'TB-M', 'size': 'M', 'availability': 'available', 'position': 1},
      {
        'id': 'xxl',
        'sku': 'TB-XXL',
        'size': 'XXL',
        'availability': 'available',
        'position': 2,
        'price_fcfa': 5500,
        'promo_price_fcfa': 5000,
      },
    ],
  });

  test('prix de l’article et prix propre à la variante', () {
    final p = product();
    expect(p.priceOf(p.variants[0], now), (regular: 5000, current: 5000, onPromo: false));
    expect(p.priceOf(p.variants[1], now), (regular: 5500, current: 5000, onPromo: true));
    expect(p.fromPrice(now), (regular: 5000, current: 5000, onPromo: false));
    expect(p.hasVariablePrice, isTrue);
  });

  test('promotion : fenêtre de dates et réduction', () {
    final p = product(promo: 4000, start: now.subtract(const Duration(days: 1)), end: now.add(const Duration(days: 7)));
    final m = p.priceOf(p.variants[0], now)!;
    expect(m, (regular: 5000, current: 4000, onPromo: true));
    expect(m.discountPercent, 20);
    expect(p.priceOf(p.variants[0], now.add(const Duration(days: 8)))!.onPromo, isFalse);
    expect(p.priceOf(p.variants[0], now.subtract(const Duration(days: 2)))!.onPromo, isFalse);
  });

  test('article sans prix : pas en vente', () {
    final p = ShopProduct.fromJson({
      'id': 'p',
      'slug': 'polo',
      'name': 'Polo',
      'product_variants': [
        {'id': 'm', 'sku': 'PO-M', 'availability': 'available'},
      ],
    });
    expect(p.isForSale, isFalse);
    expect(p.fromPrice(now), isNull);
  });

  test('cache hors ligne : les prix sont conservés', () {
    final p = product(promo: 4000, end: now);
    final again = ShopProduct.fromJson(p.toJson());
    expect((again.priceFcfa, again.promoPriceFcfa, again.promoEndsAt), (5000, 4000, now));
    expect(again.variants[1].priceFcfa, 5500);
  });

  test('saisie admin : montant en FCFA, ligne envoyée', () {
    expect(parseFcfa('5 000'), 5000);
    expect(parseFcfa('5 000'), 5000);
    expect(parseFcfa('abc'), isNull);
    expect(parseFcfa(''), isNull);
    const d = ProductDetail(
      id: 'p',
      slug: 'tshirt',
      name: 'T-shirt',
      status: PublicationStatus.draft,
      priceFcfa: 5000,
      promoPriceFcfa: 4000,
    );
    expect(d.toRow(), containsPair('price_fcfa', 5000));
    expect(d.toRow(), containsPair('promo_price_fcfa', 4000));
    const v = ProductVariant(productId: 'p', sku: 'T-XXL', priceFcfa: 5500);
    expect(
      v.withAvailability(false).toRow(),
      allOf(containsPair('price_fcfa', 5500), containsPair('availability', 'unavailable')),
    );
  });

  test('boutique : articles sans prix masqués, tri par prix (sans prix en dernier), promotions', () {
    ShopProduct p(String id, int? price, {int? promo, String? published}) => ShopProduct.fromJson({
      'id': id,
      'slug': id,
      'name': id,
      'price_fcfa': price,
      'promo_price_fcfa': promo,
      'published_at': published,
      'product_variants': [
        {'id': '$id-v', 'sku': id.toUpperCase(), 'availability': 'available'},
      ],
    });
    final catalog = ShopCatalog(
      categories: const [],
      products: [
        p('a', 5000, published: '2026-12-01T00:00:00Z'),
        p('b', null),
        p('c', 3000, promo: 2500, published: '2026-12-10T00:00:00Z'),
      ],
      fetchedAt: now,
    );
    List<String> ids(ShopFilter f, {bool forSale = false}) => [
      for (final x in f.apply(catalog, now: now, forSaleOnly: forSale)) x.id,
    ];
    expect(ids(const ShopFilter(), forSale: true), ['a', 'c']);
    expect(ids(const ShopFilter(sort: ShopSort.priceAsc)), ['c', 'a', 'b']);
    expect(ids(const ShopFilter(sort: ShopSort.priceDesc)), ['a', 'c', 'b']);
    expect(ids(const ShopFilter(sort: ShopSort.newest), forSale: true), ['c', 'a']);
    expect(ids(const ShopFilter(promoOnly: true)), ['c']);
  });
}
