import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../loyalty/presentation/staff_loyalty_picker.dart';
import '../../../pricing/data/pricing_repository.dart' show fcfa;
import '../../data/admin_orders_repository.dart';
import '../../data/orders_repository.dart' show Fulfillment;
import 'admin_order_page.dart';
import 'admin_orders_page.dart';
import 'article_picker.dart';
import '../../../../design_system/components/mm_v2.dart';

/// Lot C2 : modifier une commande avant sa préparation (articles, quantités, frais de livraison, remise).
/// Les prix sont recalculés par le serveur à l'enregistrement ; le client est prévenu.
class AdminOrderEditPage extends ConsumerStatefulWidget {
  const AdminOrderEditPage({required this.orderId, super.key});

  final String orderId;

  static const route = '/admin/commandes/:id/modifier';
  static String routeFor(String id) => '/admin/commandes/$id/modifier';

  @override
  ConsumerState<AdminOrderEditPage> createState() => _AdminOrderEditPageState();
}

class _AdminOrderEditPageState extends ConsumerState<AdminOrderEditPage> {
  List<NewOrderLine>? _lines;
  final _fee = TextEditingController();
  final _discount = TextEditingController();
  final _reason = TextEditingController();
  String? _error;
  bool _saving = false;
  // Lot FI-2 : récompense choisie (null = sans points) et prix d'une unité des articles ajoutés.
  StaffReward? _reward;
  bool _rewardSet = false;
  final _units = <String, int>{};

  @override
  void dispose() {
    _fee.dispose();
    _discount.dispose();
    _reason.dispose();
    super.dispose();
  }

  static String _key(List<NewOrderLine> ls) =>
      (ls.map((l) => '${l.variantId}:${l.quantity}').toList()..sort()).join(',');

  Future<void> _save(AdminOrderDetail d) async {
    final o = d.order;
    final lines = _lines!;
    final fee = int.tryParse(_fee.text.trim()) ?? o.deliveryFeeFcfa;
    final discount = int.tryParse(_discount.text.trim()) ?? 0;
    final shopDiscount = o.discountFcfa - o.loyaltyDiscountFcfa;
    final linesChanged = _key(lines) != _key(d.editLines);
    final initial = d.loyaltyReward;
    final reward = _reward != null && lines.any((l) => l.variantId == _reward!.variantId) ? _reward : null;
    final loyaltyChanged = reward != initial;
    // Article réduit retiré : le serveur rend les points de lui-même.
    final sendLoyalty = loyaltyChanged && (reward != null || lines.any((l) => l.variantId == initial?.variantId));
    if (lines.isEmpty) {
      setState(() => _error = 'Gardez au moins un article (pour tout retirer, annulez la commande).');
      return;
    }
    if (!linesChanged && fee == o.deliveryFeeFcfa && discount == shopDiscount && !loyaltyChanged) {
      setState(() => _error = 'Aucun changement à enregistrer.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final total = await ref
          .read(adminOrdersRepositoryProvider)
          .updateOrder(
            widget.orderId,
            lines: linesChanged ? lines : null,
            deliveryFee: o.fulfillment == Fulfillment.delivery && fee != o.deliveryFeeFcfa ? fee : null,
            discount: discount != shopDiscount ? discount : null,
            reason: _reason.text,
            loyalty: !sendLoyalty
                ? null
                : reward == null
                ? const {'remove': true}
                : staffRewardParam(reward),
          );
      if (!mounted) return;
      MmToast.show(context, 'Commande modifiée : ${fcfa(total)}. Le client est prévenu.', kind: MmBannerKind.success);
      context.pop(true);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _setQty(int i, int q) => setState(() {
    final ls = [..._lines!];
    if (q <= 0) {
      ls.removeAt(i);
    } else {
      final l = ls[i];
      ls[i] = NewOrderLine(
        productId: l.productId,
        productName: l.productName,
        variantId: l.variantId,
        color: l.color,
        size: l.size,
        quantity: q,
        totalFcfa: 0,
      );
    }
    _lines = ls;
  });

  Future<void> _add(PickedArticle a) async {
    if (!_units.containsKey(a.variantId)) {
      try {
        _units[a.variantId] = await ref.read(adminOrdersRepositoryProvider).quoteLine(a.productId, a.variantId, 1);
      } catch (_) {
        // prix inconnu : l'article pourra recevoir des points après l'enregistrement
      }
    }
    final ls = _lines!;
    final i = ls.indexWhere((l) => l.variantId == a.variantId);
    if (i >= 0) {
      _setQty(i, ls[i].quantity + a.quantity);
      return;
    }
    setState(
      () => _lines = [
        ...ls,
        NewOrderLine(
          productId: a.productId,
          productName: a.productName,
          variantId: a.variantId,
          color: a.color,
          size: a.size,
          quantity: a.quantity,
          totalFcfa: 0,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(adminOrderProvider(widget.orderId));
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final d = detail.value;
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Modifier la commande')),
        body: detail.hasError
            ? Padding(
                padding: const EdgeInsets.all(MmSizes.pageGutter),
                child: MmBanner(
                  kind: MmBannerKind.error,
                  message: mmErrorMessage(detail.error!, 'Chargement impossible.'),
                ),
              )
            : const Center(child: CircularProgressIndicator()),
      );
    }
    final o = d.order;
    if (_lines == null) {
      _lines = [...d.editLines];
      _fee.text = '${o.deliveryFeeFcfa}';
      _discount.text = '${o.discountFcfa - o.loyaltyDiscountFcfa}';
    }
    if (!_rewardSet) {
      _reward = d.loyaltyReward;
      _units.addAll(d.loyaltyUnits);
      _rewardSet = true;
    }
    final cfg = d.loyaltyConfig;
    final showPoints = cfg != null && cfg.enabled && d.loyaltyBalance != null;
    final lines = _lines!;
    return Scaffold(
      appBar: AppBar(title: Text('Modifier ${o.number}')),
      bottomNavigationBar: MmActionBar(
        children: [
          if (_error != null) ...[MmBanner(kind: MmBannerKind.error, message: _error!), const SizedBox(height: 8)],
          MmButton(
            key: const ValueKey('save-order-edit'),
            label: 'Enregistrer',
            loading: _saving,
            onPressed: _saving || !d.canEdit ? null : () => _save(d),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          if (!d.canEdit)
            const MmBanner(
              kind: MmBannerKind.info,
              message: 'Commande déjà en préparation : elle ne peut plus être modifiée.',
            ),
          MmTile(
            title: 'Articles',
            icon: Icons.shopping_bag_outlined,
            children: [
              for (final (i, l) in lines.indexed)
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l.productName, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text([?l.color, ?l.size].join(' · '), style: muted),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Une de moins : ${l.productName}',
                      icon: const Icon(Icons.remove),
                      onPressed: () => _setQty(i, l.quantity - 1),
                    ),
                    Text('${l.quantity}', key: ValueKey('edit-qty-${l.variantId}'), style: text.titleMedium),
                    IconButton(
                      tooltip: 'Une de plus : ${l.productName}',
                      icon: const Icon(Icons.add),
                      onPressed: () => _setQty(i, l.quantity + 1),
                    ),
                  ],
                ),
              const Divider(height: 24),
              ArticlePicker(onAdd: _add),
            ],
          ),
          if (showPoints) ...[
            const SizedBox(height: MmSpace.s3),
            StaffLoyaltyPicker(
              config: cfg,
              available: d.loyaltyBalance! + o.loyaltyPointsUsed,
              customer: d.customerName ?? 'Le client',
              lines: [
                for (final l in lines)
                  (
                    variantId: l.variantId,
                    name: l.productName,
                    detail: [?l.color, ?l.size].join(' · '),
                    unit: _units[l.variantId],
                  ),
              ],
              value: _reward != null && lines.any((l) => l.variantId == _reward!.variantId) ? _reward : null,
              onChanged: (r) => setState(() => _reward = r),
            ),
          ],
          const SizedBox(height: MmSpace.s3),
          MmTile(
            title: 'Montants',
            icon: Icons.payments_outlined,
            children: [
              if (o.fulfillment == Fulfillment.delivery) ...[
                TextField(
                  key: const ValueKey('edit-fee'),
                  controller: _fee,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Frais de livraison (FCFA)'),
                ),
                const SizedBox(height: MmSpace.s2),
              ],
              TextField(
                key: const ValueKey('edit-discount'),
                controller: _discount,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: showPoints ? 'Remise de la boutique (FCFA)' : 'Remise (FCFA)'),
              ),
              const SizedBox(height: MmSpace.s2),
              TextField(
                key: const ValueKey('edit-reason'),
                controller: _reason,
                maxLength: 300,
                decoration: const InputDecoration(
                  labelText: 'Motif (visible par le client)',
                  hintText: 'Ex. : le client a changé de taille',
                ),
              ),
              Text(
                'Les prix sont recalculés à l’enregistrement ; la réservation de stock suit les nouvelles quantités.',
                style: muted,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
