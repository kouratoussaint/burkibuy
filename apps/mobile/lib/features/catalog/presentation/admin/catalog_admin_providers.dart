import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/supabase/providers.dart';
import '../../data/catalog_repository.dart';
import '../../domain/catalog_helpers.dart';

final catalogRepositoryProvider = Provider<CatalogRepository>(
  (ref) => CatalogRepository(ref.watch(supabaseClientProvider)),
);

/// Filtre de la liste admin : recherche, statut (null = tous), tri ; `platform` : seulement les articles de BurkiBuy
/// (choix d'un article à vendre, à mettre en promotion ou à annoncer).
typedef ProductFilter = ({String search, PublicationStatus? status, String sort, bool platform});

final adminProductsProvider = FutureProvider.autoDispose.family<List<ProductSummary>, ProductFilter>(
  (ref, f) => ref
      .watch(catalogRepositoryProvider)
      .listProducts(search: f.search, status: f.status, sort: f.sort, platform: f.platform),
);

final adminCategoriesProvider = FutureProvider.autoDispose<List<CatalogCategory>>(
  (ref) => ref.watch(catalogRepositoryProvider).listCategories(),
);

/// Marques proposées dans la fiche article (vendeur et équipe).
final brandChoicesProvider = FutureProvider.autoDispose<List<Brand>>(
  (ref) => ref.watch(catalogRepositoryProvider).listBrands(),
);

final adminBrandsProvider = FutureProvider.autoDispose<List<Brand>>(
  (ref) => ref.watch(catalogRepositoryProvider).adminBrands(),
);

final adminProductProvider = FutureProvider.autoDispose.family<ProductDetail, String>(
  (ref, id) => ref.watch(catalogRepositoryProvider).getProduct(id),
);

final adminVariantsProvider = FutureProvider.autoDispose.family<List<ProductVariant>, String>(
  (ref, productId) => ref.watch(catalogRepositoryProvider).listVariants(productId),
);

final adminMediaProvider = FutureProvider.autoDispose.family<List<ProductMedia>, String>(
  (ref, productId) => ref.watch(catalogRepositoryProvider).listMedia(productId),
);

final stockRepositoryProvider = Provider<StockRepository>((ref) => StockRepository(ref.watch(supabaseClientProvider)));

typedef StockFilter = ({String search, bool alertOnly});

final stockOverviewProvider = FutureProvider.autoDispose.family<List<StockRow>, StockFilter>(
  (ref, f) => ref.watch(stockRepositoryProvider).overview(search: f.search, alertOnly: f.alertOnly),
);

final stockHistoryProvider = FutureProvider.autoDispose.family<List<StockMovement>, String>(
  (ref, variantId) => ref.watch(stockRepositoryProvider).history(variantId),
);

/// Couleurs, tailles, prix par taille et stock d'un article (D73).
final adminOptionsProvider = FutureProvider.autoDispose.family<ProductOptions, String>(
  (ref, productId) => ref.watch(catalogRepositoryProvider).productOptions(productId),
);

/// Modèle d'un type de produit (choix et caractéristiques proposés, B72).
final categoryTemplateProvider = FutureProvider.autoDispose.family<TypeTemplate, String>(
  (ref, categoryId) => ref.watch(catalogRepositoryProvider).categoryTemplate(categoryId),
);
