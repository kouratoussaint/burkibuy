import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/supabase/providers.dart';
import '../data/templates_repository.dart';

final templatesRepositoryProvider = Provider<TemplatesRepository>(
  (ref) => TemplatesRepository(ref.watch(supabaseClientProvider)),
);

/// Collections et modèles publiés (clients).
final templateCatalogProvider = FutureProvider<TemplateCatalog>(
  (ref) => ref.watch(templatesRepositoryProvider).publicCatalog(),
);

/// Tous les modèles, brouillons compris (équipe).
final adminTemplatesProvider = FutureProvider.autoDispose<List<DesignTemplate>>(
  (ref) => ref.watch(templatesRepositoryProvider).allTemplates(),
);

final adminCollectionsProvider = FutureProvider.autoDispose<List<TemplateCollection>>(
  (ref) => ref.watch(templatesRepositoryProvider).allCollections(),
);
