import '../../design_system/components/mm_rich_text.dart';
import '../catalog/presentation/shop/shop_providers.dart' show shopDisplay;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/date_time.dart';
import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_image_viewer.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../orders/presentation/admin/admin_order_page.dart';
import 'returns.dart';
import '../admin/presentation/peek_panels.dart';

/// Console · Retours (lot 10.7) : demandes en attente ou acceptées ; accepter, refuser (raison), clôturer.
class AdminReturnsPage extends ConsumerWidget {
  const AdminReturnsPage({super.key});

  static const route = '/admin/retours';

  Future<void> _decide(BuildContext context, WidgetRef ref, ReturnRequest r, String status) async {
    String? note;
    if (status != 'closed') {
      final ctrl = TextEditingController();
      note = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(status == 'accepted' ? 'Accepter le retour' : 'Refuser le retour'),
          content: TextField(
            key: const ValueKey('return-note'),
            controller: ctrl,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: status == 'accepted' ? 'Consigne au client (facultatif)' : 'Raison du refus',
              hintText: status == 'accepted' ? 'Rapportez l\'article à la boutique de Belle-ville.' : null,
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
            FilledButton(
              key: const ValueKey('return-decide'),
              onPressed: () => Navigator.pop(c, ctrl.text.trim()),
              child: const Text('Envoyer'),
            ),
          ],
        ),
      );
      Future<void>.delayed(const Duration(seconds: 1), ctrl.dispose);
      if (note == null) return;
    }
    try {
      await ref.read(returnsRepositoryProvider).decide(r.id, status, note: note);
      ref.invalidate(openReturnsProvider);
      if (context.mounted) MmToast.show(context, 'Demande mise à jour.', kind: MmBannerKind.success);
    } catch (e) {
      if (context.mounted) MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('orders.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Retours')),
        body: const MmEmptyState(icon: Icons.lock_outline, title: 'Accès réservé'),
      );
    }
    final list = ref.watch(openReturnsProvider);
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Retours')),
      body: switch (list) {
        AsyncError(:final error) when list.value == null => MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(openReturnsProvider),
        ),
        _ when list.value == null => const MmListSkeleton(rows: 3),
        _ when list.value!.isEmpty => MmEmptyState(
          icon: Icons.assignment_return_outlined,
          title: 'Aucune demande de retour',
          message: shopDisplay(ref).returnsEnabled
              ? 'Les clients demandent un retour depuis leur commande, dans les ${shopDisplay(ref).returnDays} jours '
                    'suivant la réception.'
              : 'Retours fermés (Paramètres › Commandes et livraison) : les clients ne peuvent pas en demander.',
        ),
        _ => ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final r in list.value!)
              Card(
                color: MmColors.tile,
                elevation: 0,
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                                alignment: Alignment.centerLeft,
                                foregroundColor: MmColors.ink,
                              ),
                              onPressed: () => context.push(AdminOrderPage.routeFor(r.orderId)),
                              child: Text(
                                r.orderNumber ?? 'Commande',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                          MmStatusPill(
                            label: returnStatuses[r.status] ?? r.status,
                            kind: r.status == 'accepted' ? MmPillKind.ok : MmPillKind.warn,
                          ),
                        ],
                      ),
                      Text('${returnReasons[r.reason]} · souhait : ${returnWishes[r.wish]}'),
                      Text(
                        'Demandé le ${mmDateTime(r.createdAt)}',
                        style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                      ),
                      PeekLinks(
                        key: ValueKey('peek-return-${r.id}'),
                        customerName: r.customerName ?? 'Client',
                        customerId: r.customerId,
                        orderId: r.orderId,
                        orderNumber: r.orderNumber,
                      ),
                      if (r.description != null)
                        Text('« ${r.description} »', style: const TextStyle(color: MmColors.inkMuted)),
                      if (r.photoPath != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            key: ValueKey('return-photo-${r.id}'),
                            icon: const Icon(Icons.zoom_in, size: 18),
                            label: const Text('Voir la photo jointe'),
                            onPressed: () async {
                              try {
                                final url = await ref.read(returnsRepositoryProvider).signedUrl(r.photoPath!);
                                if (context.mounted) {
                                  await showMmImageViewer(
                                    context,
                                    url: url,
                                    title: 'Photo du retour ${r.orderNumber ?? ''}',
                                  );
                                }
                              } catch (_) {
                                if (context.mounted) {
                                  MmToast.show(context, 'Photo indisponible.', kind: MmBannerKind.error);
                                }
                              }
                            },
                          ),
                        ),
                      Row(
                        spacing: 8,
                        children: [
                          if (r.status == 'pending') ...[
                            Expanded(
                              child: OutlinedButton(
                                key: ValueKey('return-reject-${r.id}'),
                                onPressed: () => _decide(context, ref, r, 'rejected'),
                                child: const Text('Refuser'),
                              ),
                            ),
                            Expanded(
                              child: FilledButton(
                                key: ValueKey('return-accept-${r.id}'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: MmColors.success,
                                  foregroundColor: MmColors.onPrimary,
                                ),
                                onPressed: () => _decide(context, ref, r, 'accepted'),
                                child: const Text('Accepter'),
                              ),
                            ),
                          ] else
                            Expanded(
                              child: FilledButton(
                                onPressed: () => _decide(context, ref, r, 'closed'),
                                child: const Text('Clôturer (article reçu, échange ou remboursement fait)'),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      },
    );
  }
}

/// Console · Questions fréquentes du centre d'aide (lot 10.7).
class AdminFaqPage extends ConsumerStatefulWidget {
  const AdminFaqPage({super.key});

  static const route = '/admin/faq';

  @override
  ConsumerState<AdminFaqPage> createState() => _AdminFaqPageState();
}

class _AdminFaqPageState extends ConsumerState<AdminFaqPage> {
  List<({TextEditingController q, TextEditingController a})>? _rows;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final r in _rows ?? const <({TextEditingController q, TextEditingController a})>[]) {
      r.q.dispose();
      r.a.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final entries = [
      for (final r in _rows!)
        if (r.q.text.trim().isNotEmpty && r.a.text.trim().isNotEmpty) (q: r.q.text.trim(), a: r.a.text.trim()),
    ];
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(returnsRepositoryProvider).saveFaq(entries);
      ref.invalidate(faqProvider);
      if (mounted) MmToast.show(context, 'Questions enregistrées.', kind: MmBannerKind.success);
    } catch (e) {
      setState(() => _error = mmErrorMessage(e, 'Enregistrement impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('settings.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Questions fréquentes')),
        body: const MmEmptyState(icon: Icons.lock_outline, title: 'Accès réservé'),
      );
    }
    final faq = ref.watch(faqProvider).value;
    if (faq != null && _rows == null) {
      _rows = [for (final e in faq) (q: TextEditingController(text: e.q), a: TextEditingController(text: e.a))];
    }
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Questions fréquentes')),
      body: _rows == null
          ? const MmListSkeleton(rows: 3, thumbnail: false)
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (var i = 0; i < _rows!.length; i++)
                  Card(
                    color: MmColors.tile,
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        spacing: 8,
                        children: [
                          TextField(
                            controller: _rows![i].q,
                            decoration: InputDecoration(
                              labelText: 'Question ${i + 1}',
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                tooltip: 'Supprimer',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => setState(() => _rows!.removeAt(i)),
                              ),
                            ),
                          ),
                          MmRichTextField(controller: _rows![i].a, label: 'Réponse', maxLength: 1500, minLines: 2),
                        ],
                      ),
                    ),
                  ),
                TextButton.icon(
                  onPressed: () => setState(() => _rows!.add((q: TextEditingController(), a: TextEditingController()))),
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter une question'),
                ),
                if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: MmColors.primary,
                    foregroundColor: MmColors.onPrimary,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: _busy ? null : _save,
                  child: const Text('Enregistrer', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
    );
  }
}
