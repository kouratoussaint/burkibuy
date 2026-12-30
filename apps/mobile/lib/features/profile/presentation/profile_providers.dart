import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/supabase/providers.dart';
import '../data/profile_repository.dart';

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(ref.watch(supabaseClientProvider)),
);

final profileProvider = FutureProvider.autoDispose<Profile>((ref) {
  ref.watch(currentUserIdProvider);
  return ref.watch(profileRepositoryProvider).fetchProfile();
});

/// Lien signé (1 h) de la photo de profil ; null sans photo. Rechargé quand le profil change (nouvelle photo).
final myAvatarUrlProvider = FutureProvider.autoDispose<String?>((ref) async {
  final path = (await ref.watch(profileProvider.future)).avatarPath;
  return ref.read(profileRepositoryProvider).avatarUrl(path);
});

final currentTermsVersionProvider = FutureProvider<String?>(
  (ref) => ref.watch(profileRepositoryProvider).currentTermsVersion(),
);

final addressesProvider = FutureProvider.autoDispose<List<Address>>((ref) {
  ref.watch(currentUserIdProvider);
  return ref.watch(profileRepositoryProvider).listAddresses();
});

final citiesProvider = FutureProvider<List<String>>((ref) => ref.watch(profileRepositoryProvider).cities());

/// « Plus tard » : le rappel de complétion du profil n'est plus proposé
/// jusqu'au prochain lancement de l'application.
class ProfileReminderDismissed extends Notifier<bool> {
  @override
  bool build() => false;

  void dismiss() => state = true;
}

final profileReminderDismissedProvider = NotifierProvider<ProfileReminderDismissed, bool>(ProfileReminderDismissed.new);

/// Paiement préféré et ville du client (lot 5) ; l'adresse par défaut est celle de « Mes adresses ».
typedef ShoppingPreferences = ({String payment, String? city});

ShoppingPreferences _parse(Map<String, dynamic> j) =>
    (payment: j['payment'] as String? ?? 'ask', city: j['city'] as String?);

class ShoppingPreferencesNotifier extends AsyncNotifier<ShoppingPreferences> {
  static const none = (payment: 'ask', city: null);

  @override
  Future<ShoppingPreferences> build() async {
    // Sans compte : rien à relire.
    if (ref.watch(isGuestProvider)) return none;
    return _parse(await ref.watch(supabaseClientProvider).rpc<Map<String, dynamic>>('my_shopping_preferences'));
  }

  Future<void> set({String? payment, String? city}) async {
    final r = await ref
        .read(supabaseClientProvider)
        .rpc<Map<String, dynamic>>('set_my_shopping_preferences', params: {'p_payment': ?payment, 'p_city': ?city});
    if (ref.mounted) state = AsyncData(_parse(r));
  }
}

final shoppingPreferencesProvider = AsyncNotifierProvider<ShoppingPreferencesNotifier, ShoppingPreferences>(
  ShoppingPreferencesNotifier.new,
  retry: (_, _) => null,
);
