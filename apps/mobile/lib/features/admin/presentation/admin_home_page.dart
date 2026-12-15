import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/features.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/tokens.g.dart';
import '../domain/admin_modules.dart';

/// Accueil du module admin Android (décision D3) : modules filtrés par permissions.
class AdminHomePage extends ConsumerWidget {
  const AdminHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final permissions = ref.watch(myPermissionsProvider);
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: Text('Administration', style: text.titleLarge)),
      body: permissions.when(
        loading: () => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
        error: (_, _) => const Padding(
          padding: EdgeInsets.all(MmSpace.s6),
          child: MmBanner(kind: MmBannerKind.error, message: 'Impossible de charger vos droits. Réessayez.'),
        ),
        data: (perms) {
          final modules = visibleAdminModules(perms, personalization: personalizationEnabled(ref));
          if (modules.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(MmSpace.s6),
              child: MmBanner(kind: MmBannerKind.info, message: 'Ce compte n\'a aucun rôle d\'administration.'),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            itemCount: modules.length,
            separatorBuilder: (_, _) => const SizedBox(height: MmSpace.s3),
            itemBuilder: (_, i) {
              final m = modules[i];
              // Règle UI-01 : chaque module sur une tuile blanche.
              return DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(MmRadius.tile),
                  boxShadow: MmShadows.light,
                ),
                child: Material(
                  color: MmColors.tile,
                  borderRadius: BorderRadius.circular(MmRadius.tile),
                  child: ListTile(
                    minTileHeight: MmSizes.touchTarget + 8,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.tile)),
                    title: Text(m.label, style: text.titleMedium),
                    subtitle: m.available ? null : Text('Disponible au jalon ${m.milestone}', style: text.bodySmall),
                    trailing: Icon(
                      m.available ? Icons.chevron_right : Icons.schedule,
                      color: m.available ? MmColors.ink : MmColors.disabled,
                    ),
                    enabled: m.available,
                    onTap: m.available ? () => context.push(m.route) : null,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
