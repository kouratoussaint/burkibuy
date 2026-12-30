import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/supabase/providers.dart';
import '../../data/catalog_repository.dart';
import '../../data/shop_repository.dart';
import '../../domain/shop_display.dart';
import '../../domain/shop_models.dart';
import '../../../profile/presentation/profile_providers.dart' show addressesProvider, shoppingPreferencesProvider;

final shopRepositoryProvider = Provider<ShopRepository>(
  (ref) => ShopRepository(ref.watch(supabaseClientProvider), SharedPreferences.getInstance()),
);

/// Catalogue de la boutique : la dernière version conservée s'affiche tout de suite,
/// puis la version à jour la remplace. Sans réseau, la version conservée reste affichée
/// avec un bandeau « hors connexion ».
class ShopCatalogNotifier extends AsyncNotifier<ShopCatalog> {
  @override
  Future<ShopCatalog> build() async {
    final repo = ref.watch(shopRepositoryProvider);
    final cached = await repo.cachedCatalog();
    if (cached != null) {
      Future.microtask(refresh);
      return cached.withSource(fromCache: false);
    }
    return repo.fetchCatalog();
  }

  Future<void> refresh() async {
    final repo = ref.read(shopRepositoryProvider);
    try {
      state = AsyncData(await repo.fetchCatalog());
    } on CatalogFailure catch (e, st) {
      final current = state.value;
      state = current != null ? AsyncData(current.withSource(fromCache: true)) : AsyncError(e, st);
    }
  }
}

final shopCatalogProvider = AsyncNotifierProvider<ShopCatalogNotifier, ShopCatalog>(ShopCatalogNotifier.new);

/// Favoris du client : affichage immédiat depuis le téléphone, mise à jour optimiste.
class FavoritesNotifier extends AsyncNotifier<Set<String>> {
  @override
  Future<Set<String>> build() async {
    // Favoris réservés aux comptes : rien pour un visiteur ou un invité.
    if (ref.watch(isGuestProvider)) return const <String>{};
    final repo = ref.watch(shopRepositoryProvider);
    final cached = await repo.cachedFavorites();
    Future.microtask(() async {
      try {
        state = AsyncData(await repo.fetchFavorites());
      } on CatalogFailure {
        // Hors connexion : les favoris conservés restent affichés.
      }
    });
    return cached;
  }

  /// Ajoute ou retire un favori ; annule le changement et relaie l'erreur en cas d'échec.
  Future<void> toggle(String productId) async {
    final repo = ref.read(shopRepositoryProvider);
    final before = state.value ?? <String>{};
    final adding = !before.contains(productId);
    final after = {...before};
    adding ? after.add(productId) : after.remove(productId);
    state = AsyncData(after);
    try {
      await repo.setFavorite(productId, favorite: adding);
      await repo.saveFavoritesCache(after);
    } on CatalogFailure {
      state = AsyncData(before);
      rethrow;
    }
  }
}

final favoritesProvider = AsyncNotifierProvider<FavoritesNotifier, Set<String>>(FavoritesNotifier.new);

/// Filtres de la boutique (catégorie choisie depuis l'accueil, recherche, taille, couleur).
class ShopFilterNotifier extends Notifier<ShopFilter> {
  @override
  ShopFilter build() => const ShopFilter();

  void set(ShopFilter filter) => state = filter;
}

final shopFilterProvider = NotifierProvider<ShopFilterNotifier, ShopFilter>(ShopFilterNotifier.new);

/// Demande de placer le curseur dans la recherche de la Boutique (recherche de l'accueil, design A).
class ShopSearchFocusNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void request() => state++;
}

final shopSearchFocusProvider = NotifierProvider<ShopSearchFocusNotifier, int>(ShopSearchFocusNotifier.new);

/// Meilleures ventes (90 jours) ; liste vide hors connexion ou en cas d'erreur.
/// Ventes affichées sur les cartes (« 120 vendus ») ; vide hors connexion ou en cas d'erreur.
final salesCountsProvider = FutureProvider<Map<String, int>?>((ref) async {
  try {
    return await ref.watch(shopRepositoryProvider).salesCounts();
  } catch (_) {
    return null;
  }
});

/// Ventes d'un article : 0 s'il n'en a pas encore, null tant que le nombre est inconnu (chargement, hors connexion).
int? soldOf(WidgetRef ref, String productId) {
  final counts = ref.watch(salesCountsProvider).value;
  return counts == null ? null : counts[productId] ?? 0;
}

final bestSellersProvider = FutureProvider.autoDispose<List<String>>((ref) async {
  try {
    return await ref.watch(shopRepositoryProvider).bestSellers();
  } catch (_) {
    return const <String>[];
  }
});

/// Recherches récentes (téléphone).
final recentSearchesProvider = FutureProvider.autoDispose<List<String>>((ref) async {
  try {
    return await ref.watch(shopRepositoryProvider).recentSearches();
  } catch (_) {
    return const <String>[];
  }
});

/// Recherches tendances (anonymes, serveur) ; vide hors connexion.
final trendingSearchesProvider = FutureProvider.autoDispose<List<String>>((ref) async {
  try {
    return await ref.watch(shopRepositoryProvider).trendingSearches();
  } catch (_) {
    return const <String>[];
  }
});

/// Articles vus récemment (téléphone), du plus récent au plus ancien.
final recentlyViewedProvider = FutureProvider.autoDispose<List<String>>((ref) async {
  try {
    return await ref.watch(shopRepositoryProvider).recentlyViewed();
  } catch (_) {
    return const <String>[];
  }
});

/// Bannières de l'accueil ; vide hors connexion.
final homeBannersProvider = FutureProvider.autoDispose<List<HomeBanner>>((ref) async {
  try {
    return await ref.watch(shopRepositoryProvider).banners();
  } catch (_) {
    return const <HomeBanner>[];
  }
});

/// Guides des tailles (petite table, chargée une fois).
final sizeGuidesProvider = FutureProvider<List<SizeGuide>>((ref) async {
  try {
    return await ref.watch(shopRepositoryProvider).sizeGuides();
  } catch (_) {
    return const <SizeGuide>[];
  }
});

/// Stock faible d'un article (variante → restant).
final lowStockProvider = FutureProvider.autoDispose.family<Map<String, int>, String>((ref, productId) async {
  try {
    return await ref.watch(shopRepositoryProvider).lowStock(productId);
  } catch (_) {
    return const <String, int>{};
  }
});

/// Alertes de retour en stock et de prix de l'utilisateur.
final myAlertsProvider = FutureProvider<Set<String>>((ref) async {
  if (ref.watch(isGuestProvider)) return const <String>{};
  try {
    return await ref.watch(shopRepositoryProvider).myAlerts();
  } catch (_) {
    return const <String>{};
  }
});

/// Délais de livraison publics.
final deliveryLeadProvider = FutureProvider<({Map<String, int> byCity, int fallback})>((ref) async {
  try {
    return await ref.watch(shopRepositoryProvider).deliveryLeadHours();
  } catch (_) {
    return (byCity: const <String, int>{'Ouagadougou': 6}, fallback: 24);
  }
});

/// Frais de livraison de la ville du client (fiche article) ; null : ville inconnue, non livrée ou hors connexion.
final cityFeeProvider = FutureProvider.autoDispose<int?>((ref) async {
  final city = ref.watch(deliveryCityProvider);
  if (city == null) return null;
  try {
    return await ref.watch(shopRepositoryProvider).deliveryFee(city);
  } catch (_) {
    return null;
  }
});

/// Réglages d'affichage de la boutique (lot F1) ; valeurs des maquettes en attendant ou hors connexion.
final shopDisplayProvider = FutureProvider<ShopDisplay>((ref) async {
  try {
    return await ref.watch(shopRepositoryProvider).display();
  } catch (_) {
    return const ShopDisplay();
  }
});

/// Commande en cours et articles déjà achetés (accueil) ; vide sans session ou hors connexion.
final homeInfoProvider = FutureProvider.autoDispose<HomeInfo>((ref) async {
  const none = (order: null, again: <String>[]);
  if (ref.watch(currentUserIdProvider) == null) return none;
  try {
    return await ref.watch(shopRepositoryProvider).home();
  } catch (_) {
    return none;
  }
});

/// Boutiques avec un article en vente.
final shopsListProvider = FutureProvider.autoDispose<List<ShopCardInfo>>(
  (ref) => ref.watch(shopRepositoryProvider).shops(),
  retry: (_, _) => null,
);

/// Ville de livraison du client : son adresse principale ; null sans adresse.
final deliveryCityProvider = Provider.autoDispose<String?>((ref) {
  if (ref.watch(currentUserIdProvider) == null) return null;
  // Ville choisie dans « Mes préférences », sinon celle de l'adresse par défaut.
  if (ref.watch(shoppingPreferencesProvider).value?.city case final city? when city.isNotEmpty) return city;
  final a = ref.watch(addressesProvider).value ?? const [];
  return a.isEmpty ? null : (a.where((x) => x.isDefault).firstOrNull ?? a.first).city;
});

/// Lecture synchrone des réglages d'affichage.
ShopDisplay shopDisplay(WidgetRef ref) => ref.watch(shopDisplayProvider).value ?? const ShopDisplay();

/// Stock disponible d'un article (fiche) ; null si inconnu (hors connexion) : la quantité n'est alors pas plafonnée,
/// le serveur refusera un dépassement à la commande.
final availableStockProvider = FutureProvider.autoDispose.family<int?, String>((ref, productId) async {
  try {
    return await ref.watch(shopRepositoryProvider).availableStock(productId);
  } catch (_) {
    return null;
  }
});
