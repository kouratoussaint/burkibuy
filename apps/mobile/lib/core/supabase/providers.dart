import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/data/auth_repository.dart';

/// Client Supabase (initialisé dans main.dart). Remplacé dans les tests.
final supabaseClientProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final client = ref.watch(supabaseClientProvider);
  // Version des textes juridiques en vigueur au moment de l'inscription (P2-D : publiée depuis la console).
  Future<String?> terms() async {
    final row = await client.from('app_settings').select('value').eq('key', 'legal.terms_version').maybeSingle();
    return row?['value'] as String?;
  }

  return AuthRepository(client.auth, terms);
});

/// Événements de session (connexion, invité devenu compte…). Flux vide si le client n'est pas disponible.
final authEventsProvider = StreamProvider<AuthState>((ref) {
  try {
    return ref.watch(authRepositoryProvider).changes;
  } catch (_) {
    return const Stream.empty();
  }
});

/// Identifiant de la personne connectée (null pour un visiteur sans session). Les données propres à
/// l'utilisateur (panier, profil, commandes, favoris…) le suivent : elles sont rechargées à chaque changement
/// de personne (visiteur devenu invité, connexion, déconnexion). Remplacé dans les tests.
final currentUserIdProvider = Provider<String?>((ref) {
  ref.watch(authEventsProvider);
  try {
    return ref.watch(supabaseClientProvider).auth.currentUser?.id;
  } catch (_) {
    return null;
  }
});

/// Sans compte : visiteur (aucune session) ou invité (session anonyme créée au premier panier).
/// Remplacé dans les tests.
final isGuestProvider = Provider<bool>((ref) {
  ref.watch(authEventsProvider);
  try {
    final user = ref.watch(supabaseClientProvider).auth.currentUser;
    return user == null || user.isAnonymous;
  } catch (_) {
    return false;
  }
});

/// Permissions de l'utilisateur courant, lues côté serveur (RPC my_permissions).
/// Elles servent uniquement à adapter l'interface : la sécurité reste en base.
final myPermissionsProvider = FutureProvider.autoDispose<Set<String>>((ref) async {
  ref.watch(currentUserIdProvider);
  final client = ref.watch(supabaseClientProvider);
  if (client.auth.currentSession == null) return const {};
  final rows = await client.rpc<List<dynamic>>('my_permissions');
  return rows.map((e) => e.toString()).toSet();
});

/// Adresse e-mail du compte connecté (vide sans session). Remplacée dans les tests.
final currentUserEmailProvider = Provider.autoDispose<String>(
  (ref) => ref.watch(supabaseClientProvider).auth.currentUser?.email ?? '',
);
