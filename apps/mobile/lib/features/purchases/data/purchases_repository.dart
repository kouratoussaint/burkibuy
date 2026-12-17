import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../catalog/data/catalog_repository.dart';

/// Lot P2-B (D101) : prix d'achat et marge (C8), fournisseurs et réceptions (C10). Coûts lisibles avec
/// « Statistiques financières » seulement ; fournisseurs avec « Stock ».
const financeBucket = 'finance-docs';

int? _int(Object? v) => (v as num?)?.toInt();

/// Marge d'un prix de vente au prix d'achat : montant et pourcentage arrondi.
({int amount, int pct})? marginOf(int? price, int? cost) {
  if (price == null || cost == null || price <= 0) return null;
  return (amount: price - cost, pct: ((price - cost) / price * 100).round());
}

/// Coût moyen pondéré après une réception (même calcul que le serveur, arrondi au franc).
int weightedCost(int stockBefore, int? costBefore, int qty, int unitCost) {
  final before = max(0, stockBefore);
  if (costBefore == null || before == 0) return unitCost;
  return ((before * costBefore + qty * unitCost) / (before + qty)).round();
}

class ProductCosts {
  const ProductCosts({
    required this.productId,
    required this.canEdit,
    required this.onHand,
    required this.sizes,
    required this.unknownSold,
    required this.receipts,
    this.price,
    this.promoPrice,
    this.cost,
  });

  factory ProductCosts.fromJson(Map<String, dynamic> j) => ProductCosts(
    productId: j['product_id'] as String,
    price: _int(j['price_fcfa']),
    promoPrice: _int(j['promo_price_fcfa']),
    cost: _int(j['cost_fcfa']),
    canEdit: j['can_edit'] as bool? ?? false,
    onHand: _int(j['on_hand']) ?? 0,
    unknownSold: _int(j['unknown_sold']) ?? 0,
    sizes: [
      for (final s in (j['sizes'] as List? ?? const []).cast<Map<String, dynamic>>())
        (size: s['size'] as String, price: _int(s['price_fcfa']), cost: _int(s['cost_fcfa'])),
    ],
    receipts: [
      for (final r in (j['receipts'] as List? ?? const []).cast<Map<String, dynamic>>())
        (
          at: DateTime.parse(r['created_at'] as String),
          quantity: _int(r['quantity']) ?? 0,
          unitCost: _int(r['unit_cost_fcfa']),
          supplier: r['supplier'] as String?,
        ),
    ],
  );

  final String productId;
  final int? price;
  final int? promoPrice;
  final int? cost;
  final bool canEdit;
  final int onHand;
  final List<({String size, int? price, int? cost})> sizes;
  final int unknownSold;
  final List<({DateTime at, int quantity, int? unitCost, String? supplier})> receipts;
}

class Supplier {
  const Supplier({
    required this.id,
    required this.name,
    required this.active,
    required this.receipts,
    this.phone,
    this.city,
    this.note,
    this.lastAt,
    this.total,
  });

  factory Supplier.fromJson(Map<String, dynamic> j) => Supplier(
    id: j['id'] as String,
    name: j['name'] as String,
    phone: j['phone'] as String?,
    city: j['city'] as String?,
    note: j['note'] as String?,
    active: j['active'] as bool? ?? true,
    receipts: _int(j['receipts']) ?? 0,
    lastAt: DateTime.tryParse(j['last_at'] as String? ?? ''),
    total: _int(j['total_fcfa']),
  );

  final String id;
  final String name;
  final String? phone;
  final String? city;
  final String? note;
  final bool active;
  final int receipts;
  final DateTime? lastAt;

  /// Total acheté (null sans « Statistiques financières »).
  final int? total;
}

typedef Suppliers = ({bool canManage, bool canFinance, List<Supplier> items});

class Purchase {
  const Purchase({
    required this.id,
    required this.at,
    required this.productId,
    required this.productName,
    required this.quantity,
    this.thumb,
    this.supplierName,
    this.invoiceRef,
    this.invoicePath,
    this.unitCost,
    this.total,
  });

  factory Purchase.fromJson(Map<String, dynamic> j) => Purchase(
    id: j['id'] as String,
    at: DateTime.parse(j['created_at'] as String),
    productId: j['product_id'] as String,
    productName: j['product_name'] as String,
    thumb: j['thumb'] as String?,
    supplierName: j['supplier_name'] as String?,
    quantity: _int(j['quantity']) ?? 0,
    invoiceRef: j['invoice_ref'] as String?,
    invoicePath: j['invoice_path'] as String?,
    unitCost: _int(j['unit_cost_fcfa']),
    total: _int(j['total_fcfa']),
  );

  final String id;
  final DateTime at;
  final String productId;
  final String productName;
  final String? thumb;
  final String? supplierName;
  final int quantity;
  final String? invoiceRef;
  final String? invoicePath;
  final int? unitCost;
  final int? total;
}

typedef Purchases = ({bool canFinance, int pieces, int? total, int? avgCost, List<Purchase> items});

class PurchasesRepository {
  PurchasesRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', 'P0002', '42501'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  Future<ProductCosts> costs(String productId) => _guard(
    () async => ProductCosts.fromJson(
      await _client.rpc<Map<String, dynamic>>('product_costs_get', params: {'p_product_id': productId}),
    ),
  );

  Future<ProductCosts> saveCosts(String productId, int? cost, Map<String, String> sizeCosts) => _guard(
    () async => ProductCosts.fromJson(
      await _client.rpc<Map<String, dynamic>>(
        'product_costs_save',
        params: {'p_product_id': productId, 'p_cost': cost, 'p_size_costs': sizeCosts},
      ),
    ),
  );

  Future<Suppliers> suppliers({String search = '', bool includeInactive = false}) => _guard(() async {
    final j = await _client.rpc<Map<String, dynamic>>(
      'suppliers_list',
      params: {'p_search': search.trim().isEmpty ? null : search.trim(), 'p_include_inactive': includeInactive},
    );
    return (
      canManage: j['can_manage'] as bool? ?? false,
      canFinance: j['can_finance'] as bool? ?? false,
      items: [for (final s in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>()) Supplier.fromJson(s)],
    );
  });

  Future<String> saveSupplier({
    String? id,
    required String name,
    String? phone,
    String? city,
    String? note,
    bool active = true,
  }) => _guard(
    () async => await _client.rpc<String>(
      'supplier_save',
      params: {'p_id': id, 'p_name': name, 'p_phone': phone, 'p_city': city, 'p_note': note, 'p_active': active},
    ),
  );

  Future<Purchases> purchases({String? supplierId, String? productId, DateTime? from}) => _guard(() async {
    final j = await _client.rpc<Map<String, dynamic>>(
      'purchases_list',
      params: {
        'p_supplier_id': supplierId,
        'p_product_id': productId,
        'p_from': from?.toIso8601String().substring(0, 10),
        'p_to': null,
        'p_limit': 500,
      },
    );
    return (
      canFinance: j['can_finance'] as bool? ?? false,
      pieces: _int(j['pieces']) ?? 0,
      total: _int(j['total_fcfa']),
      avgCost: _int(j['avg_cost_fcfa']),
      items: [for (final p in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>()) Purchase.fromJson(p)],
    );
  });

  Future<void> receive({
    required String productId,
    required int quantity,
    String? supplierId,
    int? unitCost,
    String? invoiceRef,
    String? invoicePath,
  }) => _guard(
    () => _client.rpc<dynamic>(
      'stock_receive',
      params: {
        'p_product_id': productId,
        'p_quantity': quantity,
        'p_note': null,
        'p_supplier_id': supplierId,
        'p_unit_cost': unitCost,
        'p_invoice_ref': invoiceRef,
        'p_invoice_path': invoicePath,
      },
    ),
  );

  /// Dépose une photo (facture ou justificatif) dans le dossier privé ; renvoie son chemin.
  Future<String> upload(String folder, Uint8List bytes, String extension) => _guard(() async {
    final ext = const {'png', 'webp'}.contains(extension.toLowerCase()) ? extension.toLowerCase() : 'jpg';
    final id = List.generate(24, (_) => Random.secure().nextInt(16).toRadixString(16)).join();
    final path = '$folder/$id.$ext';
    await _client.storage
        .from(financeBucket)
        .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: ext == 'jpg' ? 'image/jpeg' : 'image/$ext'));
    return path;
  });

  Future<String> signedUrl(String path) => _guard(() => _client.storage.from(financeBucket).createSignedUrl(path, 300));
}

final purchasesRepositoryProvider = Provider<PurchasesRepository>(
  (ref) => PurchasesRepository(ref.watch(supabaseClientProvider)),
);

final productCostsProvider = FutureProvider.autoDispose.family<ProductCosts, String>(
  (ref, id) => ref.watch(purchasesRepositoryProvider).costs(id),
);

final suppliersProvider = FutureProvider.autoDispose.family<Suppliers, String>(
  (ref, search) => ref.watch(purchasesRepositoryProvider).suppliers(search: search, includeInactive: true),
);

final supplierPurchasesProvider = FutureProvider.autoDispose
    .family<Purchases, ({String? supplierId, String? productId, int months})>(
      (ref, k) => ref
          .watch(purchasesRepositoryProvider)
          .purchases(
            supplierId: k.supplierId,
            productId: k.productId,
            from: k.months == 0
                ? null
                : DateTime(DateTime.now().year, DateTime.now().month - k.months, DateTime.now().day),
          ),
    );
