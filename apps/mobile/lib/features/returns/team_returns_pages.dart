import '../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/date_time.dart';
import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_button.dart';
import '../../design_system/components/mm_tile.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../admin/presentation/peek_panels.dart';
import '../orders/presentation/order_parts.dart' show mmF;
import '../shops/admin/market_widgets.dart' show MarketChip, MarketGate, MarketLine, marketPhone;
import 'return_widgets.dart';
import 'returns.dart';

/// Console : retours à trancher, chez les vendeurs, à rembourser (maquette A-Retours).
class AdminReturnsPage extends ConsumerStatefulWidget {
  const AdminReturnsPage({super.key});

  static const route = '/admin/retours';

  @override
  ConsumerState<AdminReturnsPage> createState() => _AdminReturnsPageState();
}

class _AdminReturnsPageState extends ConsumerState<AdminReturnsPage> {
  String _tab = 'all';

  static const _tabs = [
    ('all', 'Tous', 'Aucun retour'),
    ('to_decide', 'À trancher', 'Aucun retour à trancher'),
    ('at_shops', 'Chez les vendeurs', 'Aucun retour chez les vendeurs'),
    ('to_finish', 'À rembourser', 'Aucun client à rembourser'),
    ('done', 'Terminés', 'Aucun retour terminé'),
  ];

  @override
  Widget build(BuildContext context) {
    final allowed = ref.watch(myPermissionsProvider).value?.contains('orders.manage') ?? false;
    final list = allowed ? ref.watch(teamReturnsProvider(_tab)) : null;
    return MarketGate(
      title: 'Retours',
      right: 'Gérer les commandes',
      allowed: allowed,
      child: Scaffold(
        appBar: AppBar(title: const Text('Retours')),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final (id, label, _) in _tabs)
                    MarketChip(
                      key: ValueKey('tab-$id'),
                      label: list?.value == null
                          ? label
                          : '$label ${id == 'all' ? list!.value!.total : list!.value!.count(id)}',
                      selected: _tab == id,
                      onSelected: () => setState(() => _tab = id),
                    ),
                ],
              ),
            ),
            Expanded(
              child: switch (list) {
                AsyncValue(value: final l?) => RefreshIndicator(
                  color: MmColors.primary,
                  onRefresh: () => ref.refresh(teamReturnsProvider(_tab).future).then((_) {}, onError: (_) {}),
                  child: ListView(
                    padding: const EdgeInsets.all(MmSizes.pageGutter),
                    children: [
                      if (l.items.isEmpty)
                        MmEmptyState(
                          icon: Icons.assignment_return_outlined,
                          title: _tabs.firstWhere((t) => t.$1 == _tab).$3,
                        ),
                      for (final r in l.items)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: ReturnRow(
                            r,
                            side: PeekSide.team,
                            status: teamStatus(r, l.sellerHours),
                            subtitle: '${r.shopName}, ${r.orderNumber}',
                            detail: '${mmF(r.totalFcfa)}, ${r.customer ?? 'Client'}',
                            onTap: () async {
                              await Navigator.of(context)
                                  .push(MaterialPageRoute<void>(builder: (_) => AdminReturnPage(r: r)));
                              ref.invalidate(teamReturnsProvider);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                AsyncError(:final error) => MmErrorState(
                  message: mmErrorMessage(error, 'Chargement impossible.'),
                  offline: mmIsOffline(error),
                  onRetry: () => ref.invalidate(teamReturnsProvider(_tab)),
                ),
                _ => const MmListSkeleton(rows: 3),
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// « Trancher » (maquette A-Retour), puis rembourser ou terminer un retour accepté.
class AdminReturnPage extends ConsumerStatefulWidget {
  const AdminReturnPage({super.key, required this.r});

  final ReturnInfo r;

  @override
  ConsumerState<AdminReturnPage> createState() => _AdminReturnPageState();
}

class _AdminReturnPageState extends ConsumerState<AdminReturnPage> {
  final _note = TextEditingController();
  bool _accept = true;
  bool _busy = false;

  ReturnInfo get r => widget.r;
  bool get _deciding => const {ReturnStage.team, ReturnStage.shop, ReturnStage.refused}.contains(r.stage);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final note = _note.text.trim();
    if (_deciding && note.isEmpty) {
      MmToast.show(context, 'Écrivez le motif envoyé aux deux.', kind: MmBannerKind.warning);
      return;
    }
    setState(() => _busy = true);
    final repo = ref.read(returnsRepositoryProvider);
    try {
      if (_deciding) {
        await repo.decide(r.id, accept: _accept, note: note);
      } else {
        await repo.step(r.id, switch (r.stage) {
          ReturnStage.toReceive => 'received',
          ReturnStage.toRefund => 'refunded',
          _ => 'exchanged',
        }, note: note.isEmpty ? null : note);
      }
      if (!mounted) return;
      MmToast.show(
        context,
        _deciding ? 'Décision envoyée. Le client et le vendeur sont prévenus.' : 'Enregistré. Le client est prévenu.',
        kind: MmBannerKind.success,
      );
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sum = mmF(r.refundFcfa);
    return Scaffold(
      appBar: AppBar(title: Text(_deciding ? 'Trancher' : 'Retour ${r.orderNumber}')),
      bottomNavigationBar: _deciding || r.stage.active
          ? MmActionBar(
              children: [
                MmButton(
                  key: const ValueKey('decide-send'),
                  label: _deciding
                      ? 'Envoyer la décision'
                      : switch (r.stage) {
                          ReturnStage.toReceive => 'Article rendu au vendeur',
                          ReturnStage.toRefund => 'Client remboursé de $sum',
                          _ => 'Échange fait',
                        },
                  loading: _busy,
                  onPressed: _send,
                ),
              ],
            )
          : null,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            MmTile(
              children: [
                ReturnItem(r),
                const Divider(height: 1, color: MmColors.border),
                MarketLine('Vendeur', r.shopName),
                MarketLine('Motif', returnReasons[r.reason] ?? ''),
                MarketLine('Il demande', r.refund ? 'Un remboursement' : 'Un échange'),
                if (r.refund) MarketLine('Payé', r.refundByShop ? 'En espèces, au vendeur' : 'Mobile money'),
                if (r.deliveredAt != null) MarketLine('Livrée', mmDateTime(r.deliveredAt!)),
                if (r.phone != null) MarketLine('Téléphone', marketPhone(r.phone!)),
                if (r.refundRef != null) MarketLine('Remboursement', r.refundRef!),
                PeekLinks(
                  customerName: r.customer ?? 'Client',
                  customerId: r.customerId,
                  orderId: r.orderId,
                  orderNumber: r.orderNumber,
                ),
              ],
            ),
            if (r.thread.isNotEmpty)
              MmTile(
                title: 'Ce que chacun dit',
                icon: Icons.chat_outlined,
                children: [
                  ReturnThread(r.thread, names: {'shop': r.shopName}),
                ],
              ),
            if (r.stage.active || r.stage == ReturnStage.closed)
              MmTile(title: 'Suivi', icon: Icons.assignment_return_outlined, children: [ReturnSteps(r)]),
            if (_deciding)
              MmTile(
                title: 'Votre décision',
                icon: Icons.flag_outlined,
                children: [
                  if (r.stage == ReturnStage.shop && r.dueAt != null)
                    Text(
                      'Le vendeur a jusqu’au ${mmDateTime(r.dueAt!)} pour répondre. Vous pouvez décider dès maintenant.',
                      style: const TextStyle(color: MmColors.inkMuted),
                    ),
                  ReturnChoice(
                    accept: _accept,
                    onChanged: (v) => setState(() => _accept = v),
                    yes: (
                      'Accepter le retour',
                      !r.refund
                          ? 'L’article est rendu, puis échangé'
                          : r.refundByShop
                          ? 'Le vendeur rend $sum au client'
                          : 'Le client est remboursé de $sum',
                    ),
                    no: ('Refuser le retour', 'L’argent revient au vendeur'),
                  ),
                  const Text('Motif envoyé aux deux', style: TextStyle(fontWeight: FontWeight.w600)),
                  TextField(
                    key: const ValueKey('decide-note'),
                    controller: _note,
                    minLines: 5,
                    maxLines: 8,
                    maxLength: 500,
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: _accept
                          ? 'Dites aussi où rendre l’article.'
                          : 'Ex. La photo montre que l’article a été porté.',
                    ),
                  ),
                ],
              ),
            if (r.stage == ReturnStage.toRefund)
              MmTile(
                children: [
                  TextField(
                    key: const ValueKey('refund-ref'),
                    controller: _note,
                    maxLength: 60,
                    decoration: const InputDecoration(
                      counterText: '',
                      labelText: 'Référence de la transaction (facultatif)',
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
