import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/supabase/providers.dart';
import '../../data/models_3d.dart';
import 'model_3d_view.dart';

/// Modèles 3D embarqués (assets/models_3d/models_3d.json).
final model3dCatalogProvider = FutureProvider<Model3dCatalog>((ref) => Model3dCatalog.load(rootBundle));

final product3dRepositoryProvider = Provider<Product3dRepository>(
  (ref) => Product3dRepository(ref.watch(supabaseClientProvider)),
);

/// Modèle associé au produit (admin), null : aperçu 2D.
final product3dRowProvider = FutureProvider.autoDispose.family<ProductModel3dRow?, String>(
  (ref, productId) => ref.watch(product3dRepositoryProvider).model(productId),
);

/// Modèle 3D d'un produit pour l'aperçu client : fichier de l'atelier s'il existe, sinon modèle
/// provisoire embarqué. Toute erreur (hors ligne, type inconnu de cette version de l'application)
/// donne null : l'aperçu reste en 2D.
final productModel3dProvider = FutureProvider.autoDispose.family<Model3d?, String>((ref, productId) async {
  try {
    final row = await ref.watch(product3dRowProvider(productId).future);
    final catalog = await ref.watch(model3dCatalogProvider.future);
    final base = catalog.byKey(row?.key);
    if (row == null || base == null || !row.isUploaded) return base;
    return base.uploaded(
      url: ref.read(product3dRepositoryProvider).publicUrl(row.storagePath!),
      fileName: row.fileName ?? '',
      layout: row.layout,
    );
  } on Object {
    return null;
  }
});

/// Vue 3D (remplacée dans les tests : la WebView n'existe pas hors appareil).
typedef Model3dViewBuilder = Widget Function({
  required String src,
  required Uint8List? texture,
  required ValueChanged<Object> onError,
});

final model3dViewBuilderProvider = Provider<Model3dViewBuilder>(
  (ref) =>
      ({required src, required texture, required onError}) => Model3dView(src: src, texture: texture, onError: onError),
);
