import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'supabase/providers.dart';

/// Personnalisation (éditeur, modèles, collections, 3D) : en pause depuis la réorientation boutique
/// (D20, 15/12/2026). Réglage public `features.personalization` ; faux par défaut et en cas d'erreur.
final personalizationEnabledProvider = FutureProvider<bool>((ref) async {
  try {
    final row = await ref
        .watch(supabaseClientProvider)
        .from('app_settings')
        .select('value')
        .eq('key', 'features.personalization')
        .maybeSingle();
    return row?['value'] == true;
  } catch (_) {
    return false;
  }
});

/// Lecture synchrone : tant que le réglage n'est pas chargé, la personnalisation reste masquée.
bool personalizationEnabled(WidgetRef ref) => ref.watch(personalizationEnabledProvider).value ?? false;
