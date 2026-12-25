import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../data/account_deletion_repository.dart';

final accountDeletionRepositoryProvider = Provider<AccountDeletionRepository>(
  (ref) => AccountDeletionRepository(ref.watch(supabaseClientProvider)),
);

final deletionPreviewProvider = FutureProvider.autoDispose<DeletionPreview>(
  (ref) => ref.watch(accountDeletionRepositoryProvider).preview(),
);

String _n(int n, String one, String many) => '$n ${n > 1 ? many : one}';

/// Compte → Supprimer mon compte (lot 9.2).
class DeleteAccountPage extends ConsumerStatefulWidget {
  const DeleteAccountPage({required this.afterDeletion, super.key});

  /// Route ouverte une fois le compte supprimé (écran de connexion).
  final String afterDeletion;

  static const route = '/profil/supprimer';

  @override
  ConsumerState<DeleteAccountPage> createState() => _DeleteAccountPageState();
}

class _DeleteAccountPageState extends ConsumerState<DeleteAccountPage> {
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(accountDeletionRepositoryProvider).deleteMyAccount(_confirm.text);
      if (!mounted) return;
      context.go(widget.afterDeletion);
      MmToast.show(context, 'Votre compte a été supprimé.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final preview = ref.watch(deletionPreviewProvider);
    final ready = _confirm.text.trim() == AccountDeletionRepository.confirmationWord;
    return Scaffold(
      appBar: AppBar(title: const Text('Supprimer mon compte')),
      body: switch (preview) {
        AsyncError(:final error) => Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.error,
            message: error is CatalogFailure ? error.message : 'Chargement impossible.',
          ),
        ),
        AsyncData(value: final p) when p.isStaff => const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.info,
            message:
                'Ce compte fait partie de l’équipe : il ne se supprime pas depuis l’application. '
                'Demandez à un administrateur de retirer vos rôles.',
          ),
        ),
        AsyncData(value: final p) => ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            MmTile(
              title: 'Ce qui sera effacé',
              icon: Icons.delete_outline,
              children: [
                const Text(
                  'Votre compte et vos informations, vos adresses, vos favoris, votre panier, vos notifications'
                  ' et votre photo de profil.',
                ),
                if (p.reviews > 0) Text('Vos avis : ${_n(p.reviews, 'avis', 'avis')}.'),
              ],
            ),
            const SizedBox(height: MmSpace.s3),
            MmTile(
              title: 'Ce qui est gardé',
              icon: Icons.receipt_long_outlined,
              children: [
                if (p.openOrders > 0)
                  Text(
                    'Vos commandes en cours (${p.openOrders}) seront menées à leur terme : la boutique garde votre'
                    ' téléphone et votre adresse le temps de vous les remettre, puis les efface. Vous ne pourrez plus'
                    ' les suivre dans l’application.',
                    key: const ValueKey('open-orders'),
                    style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                Text(
                  p.keptOrders > 0
                      ? 'Vos ${_n(p.keptOrders, 'commande terminée', 'commandes terminées')} et leurs paiements restent'
                            ' dans la comptabilité de BurkiBuy et des vendeurs, sans votre nom, votre téléphone ni votre adresse.'
                      : 'Les commandes terminées et leurs paiements restent dans la comptabilité de BurkiBuy et des vendeurs,'
                            ' sans votre nom, votre téléphone ni votre adresse.',
                ),
              ],
            ),
            const SizedBox(height: MmSpace.s3),
            const MmBanner(kind: MmBannerKind.warning, message: 'La suppression est définitive.'),
            const SizedBox(height: MmSpace.s3),
            TextField(
              key: const ValueKey('delete-confirm'),
              controller: _confirm,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Tapez SUPPRIMER pour confirmer'),
              onChanged: (_) => setState(() {}),
            ),
            if (_error != null) ...[
              const SizedBox(height: MmSpace.s3),
              MmBanner(kind: MmBannerKind.error, message: _error!),
            ],
            const SizedBox(height: MmSpace.s4),
            MmButton(
              label: 'Supprimer mon compte',
              variant: MmButtonVariant.danger,
              icon: Icons.delete_forever_outlined,
              loading: _busy,
              onPressed: ready && !_busy ? _delete : null,
            ),
          ],
        ),
        _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      },
    );
  }
}
