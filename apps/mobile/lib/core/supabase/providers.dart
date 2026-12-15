import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/auth/data/auth_repository.dart';

/// Client Supabase (initialisé dans main.dart). Remplacé dans les tests.
final supabaseClientProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(ref.watch(supabaseClientProvider).auth),
);

/// Permissions de l'utilisateur courant, lues côté serveur (RPC my_permissions).
/// Elles servent uniquement à adapter l'interface : la sécurité reste en base.
final myPermissionsProvider = FutureProvider.autoDispose<Set<String>>((ref) async {
  final client = ref.watch(supabaseClientProvider);
  if (client.auth.currentSession == null) return const {};
  final rows = await client.rpc<List<dynamic>>('my_permissions');
  return rows.map((e) => e.toString()).toSet();
});

/// Adresse e-mail du compte connecté (vide sans session). Remplacée dans les tests.
final currentUserEmailProvider = Provider.autoDispose<String>(
  (ref) => ref.watch(supabaseClientProvider).auth.currentUser?.email ?? '',
);
