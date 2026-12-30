import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/push/push_service.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/supabase/providers.dart';
import '../../../../design_system/tokens.g.dart';
import 'account_rows.dart' show accountRed;

/// « Se déconnecter ? » (maquette CB-8) : vrai si la personne confirme.
Future<bool> confirmSignOut(BuildContext context) async =>
    await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: MmColors.tile,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Se déconnecter ?',
                style: TextStyle(fontFamily: MmFonts.heading, fontSize: 19, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'Votre panier, vos favoris et vos commandes restent sur votre compte. '
                'Ce téléphone ne recevra plus vos notifications.',
                style: TextStyle(fontSize: 15, height: 1.4),
              ),
              const SizedBox(height: 24),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('sign-out-cancel'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: MmColors.ink,
                        side: const BorderSide(color: MmColors.inkMuted),
                        minimumSize: const Size.fromHeight(50),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => Navigator.pop(c, false),
                      child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Rester connecté')),
                    ),
                  ),
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey('sign-out-confirm'),
                      style: FilledButton.styleFrom(
                        backgroundColor: accountRed,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(50),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: () => Navigator.pop(c, true),
                      child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Se déconnecter')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ) ??
    false;

/// Demande confirmation, déconnecte, puis revient à l'accueil en visiteur.
Future<void> signOutAndGoHome(BuildContext context, WidgetRef ref) async {
  if (!await confirmSignOut(context) || !context.mounted) return;
  await ref.read(pushServiceProvider).beforeSignOut();
  await ref.read(authRepositoryProvider).signOut();
  if (context.mounted) context.go(Routes.home);
}
