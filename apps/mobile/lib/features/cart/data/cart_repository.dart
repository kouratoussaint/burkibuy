import 'package:supabase_flutter/supabase_flutter.dart';

import '../../catalog/data/catalog_repository.dart';
import '../../orders/data/order_shop.dart';
import '../../pricing/data/quote_repository.dart';

/// Quantité d'une variante dans une ligne du panier (répartition par tailles, M3).
class CartLine {
  const CartLine({
    required this.variantId,
    required this.quantity,
    this.size,
    this.colorName,
    this.colorHex,
    this.choiceLabel,
  });

  factory CartLine.fromJson(Map<String, dynamic> j) => CartLine(
    variantId: j['variant_id'] as String,
    quantity: (j['quantity'] as num).toInt(),
    size: j['size'] as String?,
    colorName: j['color_name'] as String?,
    colorHex: j['color_hex'] as String?,
    choiceLabel: j['label'] as String?,
  );

  final String variantId;
  final int quantity;
  final String? size;
  final String? colorName;
  final String? colorHex;

  /// Libellé de la combinaison (« 512 Go · 12 Go · Noir », B72).
  final String? choiceLabel;

  String get label {
    if (choiceLabel != null && choiceLabel!.isNotEmpty) return choiceLabel!;
    final parts = [size, colorName].whereType<String>().where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? 'Article' : parts.join(' · ');
  }
}

/// Zone imprimée d'une ligne et techniques possibles (M1).
class CartZone {
  const CartZone({required this.zoneCode, required this.zoneName, required this.techniques});

  factory CartZone.fromJson(Map<String, dynamic> j) => CartZone(
    zoneCode: j['zone_code'] as String,
    zoneName: j['zone_name'] as String? ?? j['zone_code'] as String,
    techniques: [
      for (final t in (j['techniques'] as List? ?? const []).cast<Map<String, dynamic>>())
        (code: t['code'] as String, name: t['name'] as String),
    ],
  );

  final String zoneCode;
  final String zoneName;
  final List<({String code, String name})> techniques;
}

class CartItem {
  const CartItem({
    required this.id,
    required this.productId,
    required this.productName,
    required this.title,
    required this.lines,
    this.creationVersionId,
    this.templateVersionId,
    this.techniques = const {},
    this.zones = const [],
    this.quote,
    this.error,
    this.shop = OrderShop.burkibuy,
  });

  factory CartItem.fromJson(Map<String, dynamic> j) => CartItem(
    id: j['id'] as String,
    productId: j['product_id'] as String,
    productName: j['product_name'] as String? ?? '',
    title: j['title'] as String,
    creationVersionId: j['creation_version_id'] as String?,
    templateVersionId: j['template_version_id'] as String?,
    techniques: Map<String, String>.from(j['techniques'] as Map? ?? const {}),
    lines: [for (final l in (j['lines'] as List? ?? const []).cast<Map<String, dynamic>>()) CartLine.fromJson(l)],
    zones: [for (final z in (j['zones'] as List? ?? const []).cast<Map<String, dynamic>>()) CartZone.fromJson(z)],
    quote: j['quote'] == null ? null : Quote.fromJson(Map<String, dynamic>.from(j['quote'] as Map)),
    error: j['error'] as String?,
    shop: OrderShop.parse(j['shop']),
  );

  final String id;
  final String productId;
  final String productName;
  final String title;
  final String? creationVersionId;
  final String? templateVersionId;

  /// Technique retenue par code de zone.
  final Map<String, String> techniques;
  final List<CartLine> lines;
  final List<CartZone> zones;

  /// Devis recalculé par le serveur ; null avec [error] quand la ligne ne peut pas être chiffrée.
  final Quote? quote;
  final String? error;

  /// Vendeur de l'article.
  final OrderShop shop;

  int get quantity => lines.fold(0, (n, l) => n + l.quantity);
}

/// Articles d'un même vendeur : une partie de la commande, avec sa propre livraison (B10).
class CartGroup {
  const CartGroup(this.shop, this.items);

  final OrderShop shop;
  final List<CartItem> items;

  int get quantity => items.fold(0, (n, i) => n + i.quantity);
  int get totalFcfa => items.fold(0, (n, i) => n + (i.quote?.totalFcfa ?? 0));
}

class Cart {
  const Cart({required this.items, required this.totalFcfa, required this.isSample, required this.complete});

  factory Cart.fromJson(Map<String, dynamic> j) => Cart(
    items: [for (final i in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>()) CartItem.fromJson(i)],
    totalFcfa: (j['total_fcfa'] as num? ?? 0).toInt(),
    isSample: j['is_sample'] as bool? ?? false,
    complete: j['complete'] as bool? ?? false,
  );

  static const empty = Cart(items: [], totalFcfa: 0, isSample: false, complete: false);

  final List<CartItem> items;

  /// Un groupe par vendeur, dans l'ordre des ajouts.
  List<CartGroup> get groups {
    final byShop = <String, CartGroup>{};
    for (final i in items) {
      (byShop[i.shop.id] ??= CartGroup(i.shop, [])).items.add(i);
    }
    return byShop.values.toList();
  }

  final int totalFcfa;
  final bool isSample;

  /// Toutes les lignes sont chiffrées.
  final bool complete;
}

/// Panier (lot 6.3) : écriture par RPC seulement, chaque modification est validée par le devis serveur.
class CartRepository {
  CartRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002', '55000'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      throw mapCatalogError(e);
    }
  }

  static List<Map<String, dynamic>> _lines(List<QuoteLine> lines) => [
    for (final l in lines) {'variant_id': l.variantId, 'quantity': l.quantity},
  ];

  /// Visiteur sans session : panier vide (la session invitée naît au premier ajout).
  Future<Cart> get() => _guard(() async {
    if (_client.auth.currentSession == null) return Cart.empty;
    return Cart.fromJson(await _client.rpc<Map<String, dynamic>>('get_cart'));
  });

  /// Premier ajout au panier d'un visiteur : ouverture de la session invitée (commande sans compte). Aucun
  /// compte n'est créé ; la personne reste invitée tant qu'elle ne demande pas à en créer un.
  Future<void> _ensureSession() async {
    if (_client.auth.currentSession == null) await _client.auth.signInAnonymously();
  }

  /// Ajoute la dernière version enregistrée d'une création.
  Future<void> addCreation({required String productId, required String creationId, required List<QuoteLine> lines}) =>
      _guard(() async {
        await _ensureSession();
        await _client.rpc<dynamic>(
          'add_to_cart',
          params: {'p_product_id': productId, 'p_lines': _lines(lines), 'p_creation_id': creationId},
        );
      });

  /// Ajoute un article de la boutique (D20), vendu tel quel à son prix.
  Future<void> addArticle({required String productId, required List<QuoteLine> lines}) => _guard(() async {
    await _ensureSession();
    await _client.rpc<dynamic>('add_to_cart', params: {'p_product_id': productId, 'p_lines': _lines(lines)});
  });

  /// Ajoute un modèle publié tel quel (D12 « Commander »).
  Future<void> addTemplate({
    required String productId,
    required String templateVersionId,
    required List<QuoteLine> lines,
  }) => _guard(() async {
    await _ensureSession();
    await _client.rpc<dynamic>(
      'add_to_cart',
      params: {'p_product_id': productId, 'p_lines': _lines(lines), 'p_template_version_id': templateVersionId},
    );
  });

  Future<void> update(String id, {required List<QuoteLine> lines, Map<String, String>? techniques}) => _guard(
    () async => _client.rpc<dynamic>(
      'update_cart_item',
      params: {'p_id': id, 'p_lines': _lines(lines), 'p_techniques': techniques},
    ),
  );

  Future<void> remove(String id) => _guard(() async => _client.from('cart_items').delete().eq('id', id));
}
