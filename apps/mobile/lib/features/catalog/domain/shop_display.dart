import '../../../design_system/components/mm_v2.dart' show mmAmount;

/// Réglages d'affichage de la boutique (lot F1, maquettes FP), modifiables dans la console.
/// Valeurs par défaut = celles des maquettes validées, utilisées tant que les réglages ne sont pas chargés.
class ShopDisplay {
  const ShopDisplay({
    this.discountAsAmount = true,
    this.salesBadgeMin = 0,
    this.salesOnCards = true,
    this.salesOnProduct = true,
    this.shareMessage = defaultShareMessage,
    this.appUrl = defaultAppUrl,
    this.limitToStock = true,
    this.maxQtyPerItem = 0,
    this.lowStockNote = true,
    this.promoBlink = true,
    this.imageDownload = true,
    this.returnsEnabled = true,
    this.noReturnDelay = false,
    this.returnDays = 7,
    this.returnConditions = defaultReturnConditions,
    this.proofsEnabled = true,
    this.guarantees = defaultGuarantees,
    this.reassurance = defaultReassurance,
    this.homeSections = defaultHomeSections,
    this.budgetPrice = 5000,
    this.emptyTypes = true,
    this.sellerReturnHours = 48,
    this.clientPaysReturn = true,
  });

  /// Accueil de l'application, dans l'ordre (maquette APP-Accueil) ; réglable dans la console.
  static const defaultHomeSections = [
    'order',
    'shortcuts',
    'banners',
    'flash',
    'categories',
    'again',
    'shops',
    'brands',
    'guarantees',
    'reco',
  ];

  static const defaultReturnConditions = 'Article non porté, non lavé, avec ses étiquettes.';
  static const defaultGuarantees = [
    (icon: 'cash', text: 'Paiement à la livraison', enabled: true),
    (icon: 'return', text: 'Retour sous {jours_retour} jours', enabled: true),
    (icon: 'truck', text: 'Livré en 6 à 24 h', enabled: true),
  ];
  static const defaultReassurance = [
    (
      title: 'Paiement rapide et sécurisé par mobile money',
      subtitle: 'Payez par Orange Money ou Moov Money en toute sécurité',
    ),
    (
      title: 'Retour et échange sous {jours_retour} jours accepté',
      subtitle: 'Si l’article n’a pas été utilisé, ouvert, porté ou consommé',
    ),
    (
      title: 'Votre achat est protégé',
      subtitle: 'Si votre article n’est pas conforme à la description, demandez un échange ou un remboursement',
    ),
  ];

  static const defaultShareMessage = 'Regarde « {nom} » sur BurkiBuy : {prix}. {lien}';
  static const defaultAppUrl = 'https://play.google.com/store/apps/details?id=com.fasosoft.burkibuy';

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
    'promo.blink',
    'product.image_download',
    'returns.enabled',
    'returns.window_days',
    'returns.conditions',
    'payments.proofs_enabled',
    'home.guarantees',
    'product.reassurance',
    'app.home_sections',
    'site.budget_price',
    'site.empty_types',
    'returns.seller_hours',
    'returns.client_pays',
    'returns.no_delay',
  ];

  factory ShopDisplay.fromSettings(Map<String, Object?> v) {
    bool flag(String k, bool d) => v[k] is bool ? v[k]! as bool : d;
    int count(String k, int d) => v[k] is num ? (v[k]! as num).toInt() : d;
    String text(String k, String d) => v[k] is String && (v[k]! as String).trim().isNotEmpty ? v[k]! as String : d;
    return ShopDisplay(
      discountAsAmount: flag('shop.discount_as_amount', true),
      salesBadgeMin: count('shop.sales_badge_min', 0),
      salesOnCards: flag('shop.sales_badge_cards', true),
      salesOnProduct: flag('shop.sales_badge_product', true),
      shareMessage: text('share.message', defaultShareMessage),
      // Lien vidé dans la console : le message part sans lien.
      appUrl: v.containsKey('share.app_url') ? (v['share.app_url'] as String? ?? '') : defaultAppUrl,
      limitToStock: flag('orders.limit_qty_to_stock', true),
      maxQtyPerItem: count('orders.max_qty_per_item', 0),
      lowStockNote: flag('product.low_stock_note', true),
      promoBlink: flag('promo.blink', true),
      imageDownload: flag('product.image_download', true),
      returnsEnabled: flag('returns.enabled', true),
      noReturnDelay: flag('returns.no_delay', false),
      returnDays: count('returns.window_days', 7),
      returnConditions: text('returns.conditions', defaultReturnConditions),
      proofsEnabled: flag('payments.proofs_enabled', true),
      guarantees: v['home.guarantees'] is List
          ? [
              for (final g in (v['home.guarantees']! as List).whereType<Map<dynamic, dynamic>>())
                (icon: '${g['icon'] ?? 'shield'}', text: '${g['text'] ?? ''}', enabled: g['enabled'] != false),
            ]
          : defaultGuarantees,
      reassurance: v['product.reassurance'] is List
          ? [
              for (final r in (v['product.reassurance']! as List).whereType<Map<dynamic, dynamic>>())
                (title: '${r['title'] ?? ''}', subtitle: '${r['subtitle'] ?? ''}'),
            ]
          : defaultReassurance,
      homeSections: v['app.home_sections'] is List
          ? [for (final s in v['app.home_sections']! as List) '$s']
          : defaultHomeSections,
      budgetPrice: count('site.budget_price', 5000),
      emptyTypes: flag('site.empty_types', true),
      sellerReturnHours: count('returns.seller_hours', 48),
      clientPaysReturn: flag('returns.client_pays', true),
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

  /// « Promo » clignote ; les images d'un article se téléchargent (B98).
  final bool promoBlink;
  final bool imageDownload;

  /// Retours (lot F2) : acceptés, délai en jours après la réception, conditions montrées au client.
  final bool returnsEnabled;

  /// « Sans délai (tests) » : argent des vendeurs disponible tout de suite, aucun retour possible.
  final bool noReturnDelay;
  final int returnDays;
  final String returnConditions;

  /// Envoi de la capture d'un paiement mobile (lot F2).
  final bool proofsEnabled;

  /// Garanties de l'accueil et textes rassurants de la fiche (lot F2) ; {jours_retour} = délai de retour.
  final List<({String icon, String text, bool enabled})> guarantees;
  final List<({String title, String subtitle})> reassurance;

  /// Sections de l'accueil, dans l'ordre ; prix du raccourci « Moins de » ; types sans article montrés ou non.
  final List<String> homeSections;
  final int budgetPrice;
  final bool emptyTypes;

  /// Heures laissées au vendeur pour répondre à un retour ; transport de l'article rendu à la charge du client.
  final int sellerReturnHours;
  final bool clientPaysReturn;

  /// Texte réglé avec ses repères remplacés.
  String fill(String text) => text.replaceAll('{jours_retour}', '$returnDays');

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
    'promo.blink': promoBlink,
    'product.image_download': imageDownload,
    'returns.enabled': returnsEnabled,
    'returns.no_delay': noReturnDelay,
    'returns.window_days': returnDays,
    'returns.conditions': returnConditions.trim().isEmpty ? null : returnConditions.trim(),
    'payments.proofs_enabled': proofsEnabled,
    'home.guarantees': [
      for (final g in guarantees) {'icon': g.icon, 'text': g.text.trim(), 'enabled': g.enabled},
    ],
    'product.reassurance': [
      for (final r in reassurance) {'title': r.title.trim(), 'subtitle': r.subtitle.trim()},
    ],
  };

  ShopDisplay copyWith({
    bool? discountAsAmount,
    int? salesBadgeMin,
    bool? salesOnCards,
    bool? salesOnProduct,
    String? shareMessage,
    String? appUrl,
    bool? limitToStock,
    int? maxQtyPerItem,
    bool? lowStockNote,
    bool? promoBlink,
    bool? imageDownload,
    bool? returnsEnabled,
    bool? noReturnDelay,
    int? returnDays,
    String? returnConditions,
    bool? proofsEnabled,
    List<({String icon, String text, bool enabled})>? guarantees,
    List<({String title, String subtitle})>? reassurance,
  }) => ShopDisplay(
    discountAsAmount: discountAsAmount ?? this.discountAsAmount,
    salesBadgeMin: salesBadgeMin ?? this.salesBadgeMin,
    salesOnCards: salesOnCards ?? this.salesOnCards,
    salesOnProduct: salesOnProduct ?? this.salesOnProduct,
    shareMessage: shareMessage ?? this.shareMessage,
    appUrl: appUrl ?? this.appUrl,
    limitToStock: limitToStock ?? this.limitToStock,
    maxQtyPerItem: maxQtyPerItem ?? this.maxQtyPerItem,
    lowStockNote: lowStockNote ?? this.lowStockNote,
    promoBlink: promoBlink ?? this.promoBlink,
    imageDownload: imageDownload ?? this.imageDownload,
    returnsEnabled: returnsEnabled ?? this.returnsEnabled,
    noReturnDelay: noReturnDelay ?? this.noReturnDelay,
    returnDays: returnDays ?? this.returnDays,
    returnConditions: returnConditions ?? this.returnConditions,
    proofsEnabled: proofsEnabled ?? this.proofsEnabled,
    guarantees: guarantees ?? this.guarantees,
    reassurance: reassurance ?? this.reassurance,
    homeSections: homeSections,
    budgetPrice: budgetPrice,
    emptyTypes: emptyTypes,
    sellerReturnHours: sellerReturnHours,
    clientPaysReturn: clientPaysReturn,
  );

  /// « −1 000 F » ou « −20 % » ; null hors promotion.
  String? discountLabel(int current, int? regular) {
    if (regular == null || regular <= current) return null;
    if (discountAsAmount) return '−${mmAmount(regular - current)} F';
    return '−${((regular - current) * 100 / regular).round()} %';
  }

  /// Ventes affichées si elles atteignent le seuil (0 : toujours) ; null si le réglage les masque.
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
