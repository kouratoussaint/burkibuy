import '../../../design_system/components/mm_v2.dart' show mmAmount;

/// Réglages d'affichage de la boutique (lot F1, maquettes FP), modifiables dans la console.
/// Valeurs par défaut = celles des maquettes validées, utilisées tant que les réglages ne sont pas chargés.
class ShopDisplay {
  const ShopDisplay({
    this.discountAsAmount = true,
    this.salesBadgeMin = 10,
    this.salesOnCards = true,
    this.salesOnProduct = true,
    this.shareMessage = defaultShareMessage,
    this.appUrl = defaultAppUrl,
    this.limitToStock = true,
    this.maxQtyPerItem = 0,
    this.lowStockNote = true,
  });

  static const defaultShareMessage = 'Regarde « {nom} » sur MON MOOD. : {prix}. {lien}';
  static const defaultAppUrl = 'https://play.google.com/store/apps/details?id=com.fasosoft.monmood';

  static const keys = [
    'shop.discount_as_amount',
    'shop.sales_badge_min',
    'shop.sales_badge_cards',
    'shop.sales_badge_product',
    'share.message',
    'share.app_url',
    'orders.limit_qty_to_stock',
    'orders.max_qty_per_item',
    'product.low_stock_note',
  ];

  factory ShopDisplay.fromSettings(Map<String, Object?> v) {
    bool flag(String k, bool d) => v[k] is bool ? v[k]! as bool : d;
    int count(String k, int d) => v[k] is num ? (v[k]! as num).toInt() : d;
    String text(String k, String d) => v[k] is String && (v[k]! as String).trim().isNotEmpty ? v[k]! as String : d;
    return ShopDisplay(
      discountAsAmount: flag('shop.discount_as_amount', true),
      salesBadgeMin: count('shop.sales_badge_min', 10),
      salesOnCards: flag('shop.sales_badge_cards', true),
      salesOnProduct: flag('shop.sales_badge_product', true),
      shareMessage: text('share.message', defaultShareMessage),
      // Lien vidé dans la console : le message part sans lien.
      appUrl: v.containsKey('share.app_url') ? (v['share.app_url'] as String? ?? '') : defaultAppUrl,
      limitToStock: flag('orders.limit_qty_to_stock', true),
      maxQtyPerItem: count('orders.max_qty_per_item', 0),
      lowStockNote: flag('product.low_stock_note', true),
    );
  }

  final bool discountAsAmount;
  final int salesBadgeMin;
  final bool salesOnCards;
  final bool salesOnProduct;
  final String shareMessage;
  final String appUrl;
  final bool limitToStock;

  /// 0 = sans maximum.
  final int maxQtyPerItem;
  final bool lowStockNote;

  /// Valeurs enregistrées par la console (admin_update_settings).
  Map<String, dynamic> toValues() => {
    'shop.discount_as_amount': discountAsAmount,
    'shop.sales_badge_min': salesBadgeMin,
    'shop.sales_badge_cards': salesOnCards,
    'shop.sales_badge_product': salesOnProduct,
    'share.message': shareMessage.trim().isEmpty ? defaultShareMessage : shareMessage.trim(),
    'share.app_url': appUrl.trim().isEmpty ? null : appUrl.trim(),
    'orders.limit_qty_to_stock': limitToStock,
    'orders.max_qty_per_item': maxQtyPerItem,
    'product.low_stock_note': lowStockNote,
  };

  /// « −1 000 F » ou « −20 % » ; null hors promotion.
  String? discountLabel(int current, int? regular) {
    if (regular == null || regular <= current) return null;
    if (discountAsAmount) return '−${mmAmount(regular - current)} F';
    return '−${((regular - current) * 100 / regular).round()} %';
  }

  /// Ventes affichées si elles atteignent le seuil.
  int? soldShown(int? sold, {required bool product}) {
    if (sold == null || !(product ? salesOnProduct : salesOnCards)) return null;
    return sold >= salesBadgeMin ? sold : null;
  }

  /// Quantité maximale proposée sur la fiche : stock disponible (si la limite est active) et maximum par article.
  int maxQuantity(int? available) {
    var max = 999;
    if (limitToStock && available != null) max = available;
    if (maxQtyPerItem > 0 && maxQtyPerItem < max) max = maxQtyPerItem;
    return max;
  }

  /// Message du partage : repères {nom}, {prix}, {ancien_prix}, {lien} remplacés ; espaces en trop retirés.
  String shareText({required String name, required String price, String? oldPrice}) {
    final link = appUrl.trim();
    return shareMessage
        .replaceAll('{nom}', name)
        .replaceAll('{prix}', price)
        .replaceAll('{ancien_prix}', oldPrice ?? '')
        .replaceAll('{lien}', link)
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim()
        .replaceAllMapped(RegExp(r'\s+([.,;!?])$'), (m) => m[1]!);
  }
}
