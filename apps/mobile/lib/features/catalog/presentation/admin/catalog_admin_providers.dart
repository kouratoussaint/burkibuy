import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/supabase/providers.dart';
import '../../data/catalog_repository.dart';
import '../../domain/catalog_helpers.dart';

final catalogRepositoryProvider = Provider<CatalogRepository>(
  (ref) => CatalogRepository(ref.watch(supabaseClientProvider)),
);

/// Filtre de la liste admin : recherche + statut (null = tous).
typedef ProductFilter = ({String search, PublicationStatus? status});

final adminProductsProvider = FutureProvider.autoDispose.family<List<ProductSummary>, ProductFilter>(
  (ref, f) => ref.watch(catalogRepositoryProvider).listProducts(search: f.search, status: f.status),
);

final adminCategoriesProvider = FutureProvider.autoDispose<List<CatalogCategory>>(
  (ref) => ref.watch(catalogRepositoryProvider).listCategories(),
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
