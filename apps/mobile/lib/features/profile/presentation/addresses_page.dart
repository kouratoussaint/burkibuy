import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../../../design_system/components/mm_toast.dart';
import '../data/profile_repository.dart';
import '../domain/phone.dart';
import 'address_form_page.dart';
import 'profile_providers.dart';

/// « Mes adresses » (maquette validée) : une tuile par adresse, l'adresse par
/// défaut est mise en avant ; suppression toujours confirmée.
class AddressesPage extends ConsumerWidget {
  const AddressesPage({super.key});

  Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function() action) async {
    try {
      await action();
      ref.invalidate(addressesProvider);
    } on ProfileFailure catch (e) {
      if (context.mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    }
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref, Address a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Supprimer l\'adresse « ${a.label} » ?'),
        content: const Text('Les commandes déjà passées gardent l\'adresse utilisée au moment de la commande.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: MmColors.error),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await _run(context, ref, () => ref.read(profileRepositoryProvider).deleteAddress(a.id!));
    }
  }

  void _openForm(BuildContext context, [Address? address]) => context.push(AddressFormPage.route, extra: address);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final addresses = ref.watch(addressesProvider);
    final repo = ref.read(profileRepositoryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Mes adresses')),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.refresh(addressesProvider.future),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 4, MmSizes.pageGutter, MmSpace.s6),
          children: [
            Text(
              'L\'adresse par défaut est proposée automatiquement lors de vos commandes.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: MmColors.inkMuted),
            ),
            const SizedBox(height: MmSpace.s3),
            ...switch (addresses) {
              AsyncData(:final value) when value.isEmpty => [
                const MmTile(
                  title: 'Aucune adresse',
                  icon: Icons.location_off_outlined,
                  children: [Text('Ajoutez une adresse pour faciliter vos prochaines livraisons.')],
                ),
              ],
              AsyncData(:final value) => [
                for (final a in value) ...[
                  _AddressTile(
                    address: a,
                    onEdit: () => _openForm(context, a),
                    onDelete: () => _confirmDelete(context, ref, a),
                    onMakeDefault: () => _run(context, ref, () => repo.setDefaultAddress(a.id!)),
                  ),
                  const SizedBox(height: MmSpace.s3),
                ],
              ],
              AsyncError(:final error) => [
                MmBanner(
                  kind: MmBannerKind.error,
                  message: error is ProfileFailure ? error.message : 'Chargement impossible.',
                ),
              ],
              _ => [const MmListSkeleton()],
            },
          ],
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [MmButton(label: 'Ajouter une adresse', icon: Icons.add, onPressed: () => _openForm(context))],
      ),
    );
  }
}

class _AddressTile extends StatelessWidget {
  const _AddressTile({
    required this.address,
    required this.onEdit,
    required this.onDelete,
    required this.onMakeDefault,
  });

  final Address address;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onMakeDefault;

  IconData get _icon => switch (address.label) {
    'Maison' => Icons.home_outlined,
    'Bureau' => Icons.work_outline,
    _ => Icons.location_on_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return MmTile(
      title: address.label,
      icon: _icon,
      highlighted: address.isDefault,
      trailing: address.isDefault
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2, vertical: 3),
              decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(999)),
              child: const Text(
                'Par défaut',
                style: TextStyle(color: MmColors.onPrimary, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            )
          : TextButton(
              onPressed: onMakeDefault,
              style: TextButton.styleFrom(
                foregroundColor: MmColors.ink,
                padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                ),
              ),
              child: const Text('Définir par défaut', textAlign: TextAlign.end),
            ),
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              address.summary,
              style: const TextStyle(fontWeight: FontWeight.w500, color: MmColors.ink),
            ),
            if (address.landmark != null) ...[
              const SizedBox(height: 4),
              Text('Repère : ${address.landmark}', style: small),
            ],
            if (address.phone != null) ...[
              const SizedBox(height: 2),
              Text('Contact sur place : ${_formatPhone(address.phone!)}', style: small),
            ],
          ],
        ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Modifier'),
              ),
            ),
            const SizedBox(width: MmSpace.s2),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onDelete,
                style: OutlinedButton.styleFrom(foregroundColor: MmColors.error),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Supprimer'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  static String _formatPhone(String e164) {
    final (dial, local) = splitE164(e164);
    return '${dial.label} $local';
  }
}
