/// Vendeur d'une partie du panier ou de la commande (lot V2).
class OrderShop {
  const OrderShop({
    required this.id,
    required this.name,
    this.city = '',
    this.district,
    this.logoPath,
    this.verified = false,
    this.isPlatform = false,
    this.pickup = false,
    this.cod = true,
  });

  factory OrderShop.fromJson(Map<String, dynamic> j) => OrderShop(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    city: j['city'] as String? ?? '',
    district: j['district'] as String?,
    logoPath: j['logo_path'] as String?,
    verified: j['verified'] as bool? ?? false,
    isPlatform: j['is_platform'] as bool? ?? false,
    pickup: j['pickup'] as bool? ?? false,
    cod: j['cod'] as bool? ?? true,
  );

  static OrderShop parse(Object? json) => json is Map ? OrderShop.fromJson(Map<String, dynamic>.from(json)) : burkibuy;

  /// Boutique de BurkiBuy : ventes de la plateforme elle-même.
  static const burkibuy = OrderShop(
    id: '00000000-0000-4000-8000-000000000001',
    name: 'BurkiBuy',
    city: 'Ouagadougou',
    verified: true,
    isPlatform: true,
    pickup: true,
  );

  final String id;
  final String name;
  final String city;
  final String? district;
  final String? logoPath;
  final bool verified;
  final bool isPlatform;

  /// Le client peut retirer sa commande sur place.
  final bool pickup;

  /// Paiement à la livraison accepté (réglé par BurkiBuy, boutique par boutique) ; sinon payé à la commande.
  final bool cod;
}
