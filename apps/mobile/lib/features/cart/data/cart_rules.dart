/// Règles du panier (lot 5) : commande minimum par boutique et livraison offerte. Le serveur les vérifie à la commande.
class CartRules {
  const CartRules({this.minShop = 0, this.freeMin, this.freeCities = const []});

  factory CartRules.fromJson(Object? j) {
    if (j is! Map) return const CartRules();
    return CartRules(
      minShop: (j['min_shop'] as num? ?? 0).toInt(),
      freeMin: (j['free_min'] as num?)?.toInt(),
      freeCities: [for (final c in j['free_cities'] as List? ?? const []) '$c'],
    );
  }

  final int minShop;

  /// null : pas de livraison offerte.
  final int? freeMin;

  /// Vide : toutes les villes.
  final List<String> freeCities;

  /// Ce qu'il manque pour la commande minimum ; 0 si elle est atteinte, ou si rien n'est commandable (en pause, épuisé).
  int missingMin(int amount) => amount > 0 && amount < minShop ? minShop - amount : 0;

  /// Ce qu'il manque pour la livraison offerte à [city] (0 : offerte) ; null si elle n'existe pas dans cette ville.
  int? missingFree(String? city, int amount) {
    final min = freeMin;
    if (min == null || amount <= 0) return null;
    String plain(String s) => s.trim().toLowerCase();
    if (freeCities.isNotEmpty && (city == null || !freeCities.any((c) => plain(c) == plain(city)))) return null;
    return amount < min ? min - amount : 0;
  }
}

/// Part d'une remise pour chaque boutique, dans l'ordre du panier : même partage que le serveur, au franc près.
/// [only] : la remise est celle de cette boutique seulement.
List<int> shareDiscount(List<int> totals, int discount, {int? only}) {
  if (only != null) return [for (var i = 0; i < totals.length; i++) i == only ? discount : 0];
  final all = totals.fold(0, (a, b) => a + b);
  var before = 0;
  return [
    for (final t in totals)
      () {
        final share = all == 0 ? 0 : discount * (before + t) ~/ all - discount * before ~/ all;
        before += t;
        return share;
      }(),
  ];
}
