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
