import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../loyalty/data/loyalty_repository.dart';
import '../../../loyalty/presentation/staff_loyalty_picker.dart';
import '../../../pricing/data/pricing_repository.dart' show fcfa;
import '../../../profile/presentation/profile_providers.dart';
import '../../data/admin_orders_repository.dart';
import '../../data/orders_repository.dart' show PaymentMethod;
import 'admin_order_page.dart';
import 'admin_orders_page.dart';
import 'article_picker.dart';

/// Commandes › Nouvelle commande (lot C1) : vente reçue par WhatsApp, par téléphone ou en boutique.
/// Prix et stock calculés par le serveur, comme pour une commande passée dans l'application.
class AdminNewOrderPage extends ConsumerStatefulWidget {
  const AdminNewOrderPage({super.key});

  static const route = '/admin/commandes/nouvelle';

  @override
  ConsumerState<AdminNewOrderPage> createState() => _AdminNewOrderPageState();
}

class _AdminNewOrderPageState extends ConsumerState<AdminNewOrderPage> {
  NewOrderDraft _d = const NewOrderDraft();
  FoundCustomer? _found;
  bool _looked = false;
  String? _error;
  bool _saving = false;
  final _phone = TextEditingController();
  final _fee = TextEditingController();

  @override
  void dispose() {
    _phone.dispose();
    _fee.dispose();
    super.dispose();
  }

  AdminOrdersRepository get _repo => ref.read(adminOrdersRepositoryProvider);

  /// Brouillon avec la réduction des points (lot FI-2) : la récompense suit les articles de la commande.
  NewOrderDraft _effective(LoyaltyConfig? cfg) {
    final r = _d.reward;
    final line = r == null ? null : _d.lines.where((l) => l.variantId == r.variantId).firstOrNull;
    if (cfg == null || !cfg.enabled || line == null || _found == null) {
      return _d.copyWith(reward: () => null, pointsOff: 0);
    }
    final off = staffRewardDiscount(cfg, line.totalFcfa ~/ (line.quantity < 1 ? 1 : line.quantity), r);
    return _d.copyWith(pointsOff: off > _d.itemsTotal ? _d.itemsTotal : off);
  }

  Future<void> _lookup() async {
    final phone = normalizePhone(_phone.text);
    if (phone == null) return;
    try {
      final c = await _repo.findCustomer(phone);
      if (!mounted) return;
      setState(() {
        _found = c;
        _looked = true;
        _d = _d.copyWith(customerId: () => c?.id, reward: () => null);
      });
    } catch (_) {
      // recherche facultative : la saisie du nom reste possible
    }
  }

  Future<void> _addLine(PickedArticle a) async {
    final same = _d.lines.where((l) => l.variantId == a.variantId).firstOrNull;
    final qty = (same?.quantity ?? 0) + a.quantity;
    final total = await _repo.quoteLine(a.productId, a.variantId, qty);
    final line = NewOrderLine(
      productId: a.productId,
      productName: a.productName,
      variantId: a.variantId,
      color: a.color,
      size: a.size,
      quantity: qty,
      totalFcfa: total,
    );
    if (!mounted) return;
    setState(() {
      _d = _d.copyWith(
        lines: same == null ? [..._d.lines, line] : [for (final l in _d.lines) l.variantId == a.variantId ? line : l],
      );
    });
  }

  Future<void> _save() async {
    final d = _effective(ref.read(loyaltyPublicConfigProvider).value).copyWith(phone: _phone.text);
    final problem = d.problem;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final o = await _repo.createOrder(d);
      if (!mounted) return;
      MmToast.show(context, 'Commande ${o.number} créée.', kind: MmBannerKind.success);
      ref.invalidate(adminOrdersProvider);
      context.pushReplacement(AdminOrderPage.routeFor(o.id));
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('orders.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Nouvelle commande')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.info,
            message: 'Cette page demande la permission « Gérer les commandes ».',
          ),
        ),
      );
    }
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final cities = ref.watch(citiesProvider).value ?? const <String>[];
    final canPay = perms.contains('payments.record');
    final cfg = ref.watch(loyaltyPublicConfigProvider).value;
    final eff = _effective(cfg);
    final showPoints = cfg != null && cfg.enabled && _found != null && _d.lines.isNotEmpty;
    final willEarn = cfg != null && cfg.enabled && _found != null
        ? cfg.pointsFor(eff.itemsTotal - eff.pointsOff, _found!.ordersCount + 1).total
        : 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Nouvelle commande')),
      bottomNavigationBar: MmActionBar(
        children: [
          Row(
            children: [
              Expanded(child: Text('Total', style: text.titleMedium)),
              Text(fcfa(eff.total), key: const ValueKey('new-order-total'), style: text.titleLarge),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: MmSpace.s2),
            MmBanner(kind: MmBannerKind.error, message: _error!),
          ],
          const SizedBox(height: MmSpace.s3),
          MmButton(
            key: const ValueKey('create-order'),
            label: 'Créer la commande',
            loading: _saving,
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          MmTile(
            title: 'Client',
            icon: Icons.person_outline,
            children: [
              TextField(
                key: const ValueKey('new-order-phone'),
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'WhatsApp du client', hintText: '70 00 00 00'),
                onChanged: (_) => setState(() {
                  _found = null;
                  _looked = false;
                  _d = _d.copyWith(customerId: () => null);
                }),
                onEditingComplete: _lookup,
                onTapOutside: (_) => _lookup(),
              ),
              const SizedBox(height: MmSpace.s3),
              if (_found != null)
                Text(
                  'Client connu : ${_found!.name.isEmpty ? 'sans nom' : _found!.name} · '
                  '${_found!.ordersCount} commande${_found!.ordersCount > 1 ? 's' : ''}'
                  '${_found!.isGuest ? ' · sans compte' : ''}'
                  '${cfg != null && cfg.enabled ? ' · ${_found!.loyaltyBalance} points' : ''}',
                  key: const ValueKey('known-customer'),
                  style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                )
              else ...[
                if (_looked) Text('Nouveau client : une fiche sera créée avec ce numéro.', style: muted),
                TextField(
                  key: const ValueKey('new-order-last'),
                  decoration: const InputDecoration(labelText: 'Nom'),
                  onChanged: (v) => _d = _d.copyWith(lastName: v),
                ),
                const SizedBox(height: MmSpace.s2),
                TextField(
                  key: const ValueKey('new-order-first'),
                  decoration: const InputDecoration(labelText: 'Prénom'),
                  onChanged: (v) => _d = _d.copyWith(firstName: v),
                ),
              ],
              if (_found?.email case final e?)
                Text('E-mail : $e', key: const ValueKey('known-email'), style: muted)
              else ...[
                const SizedBox(height: MmSpace.s2),
                TextField(
                  key: const ValueKey('new-order-email'),
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'E-mail (facultatif)',
                    helperText: 'Le client recevra les e-mails de sa commande. Les promotions restent coupées.',
                    helperMaxLines: 2,
                  ),
                  onChanged: (v) => _d = _d.copyWith(email: v),
                ),
              ],
              const SizedBox(height: MmSpace.s3),
              DropdownButtonFormField<String>(
                initialValue: _d.channel,
                decoration: const InputDecoration(labelText: 'Reçue par'),
                items: [for (final e in orderChannels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _d = _d.copyWith(channel: v)),
              ),
            ],
          ),
          const SizedBox(height: MmSpace.s3),
          MmTile(
            title: 'Articles',
            icon: Icons.shopping_bag_outlined,
            children: [
              for (final l in _d.lines)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.productName),
                  subtitle: Text(l.detail),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(fcfa(l.totalFcfa)),
                      IconButton(
                        tooltip: 'Retirer ${l.productName}',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(
                          () => _d = _d.copyWith(lines: _d.lines.where((x) => x.variantId != l.variantId).toList()),
                        ),
                      ),
                    ],
                  ),
                ),
              ArticlePicker(onAdd: _addLine),
            ],
          ),
          if (showPoints) ...[
            const SizedBox(height: MmSpace.s3),
            StaffLoyaltyPicker(
              config: cfg,
              available: _found!.loyaltyBalance,
              customer: _found!.name.isEmpty ? 'Le client' : _found!.name,
              lines: [
                for (final l in _d.lines)
                  (
                    variantId: l.variantId,
                    name: l.productName,
                    detail: [?l.color, ?l.size].join(' · '),
                    unit: l.totalFcfa ~/ (l.quantity < 1 ? 1 : l.quantity),
                  ),
              ],
              value: eff.reward,
              onChanged: (r) => setState(() => _d = _d.copyWith(reward: () => r)),
            ),
            const SizedBox(height: MmSpace.s3),
            MmTile(
              key: const ValueKey('new-order-recap'),
              children: [
                _row(text, 'Articles', fcfa(eff.itemsTotal)),
                if (eff.delivery) _row(text, 'Livraison', fcfa(eff.fee)),
                if (eff.pointsOff > 0)
                  _row(text, 'Points (${eff.reward!.points})', '−${fcfa(eff.pointsOff)}', color: MmColors.error),
                _row(text, 'Total', fcfa(eff.total), bold: true),
                if (willEarn > 0)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0xFFEDE9FE), borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      'Rapportera $willEarn points une fois ${eff.delivery ? 'livrée' : 'retirée'} et payée.',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: MmSpace.s3),
          MmTile(
            title: 'Remise',
            icon: Icons.local_shipping_outlined,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Retrait')),
                  ButtonSegment(value: true, label: Text('Livraison')),
                ],
                selected: {_d.delivery},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _d = _d.copyWith(delivery: s.first)),
              ),
              if (_d.delivery) ...[
                const SizedBox(height: MmSpace.s3),
                DropdownButtonFormField<String>(
                  initialValue: _d.city.isEmpty ? null : _d.city,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Ville'),
                  items: [for (final c in cities) DropdownMenuItem(value: c, child: Text(c))],
                  onChanged: (v) async {
                    if (v == null) return;
                    setState(() => _d = _d.copyWith(city: v));
                    final fee = await _repo.deliveryFee(v);
                    if (!mounted) return;
                    _fee.text = fee?.toString() ?? '';
                    setState(() => _d = _d.copyWith(deliveryFee: () => fee));
                  },
                ),
                const SizedBox(height: MmSpace.s2),
                TextField(
                  key: const ValueKey('new-order-fee'),
                  controller: _fee,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Frais de livraison (FCFA)'),
                  onChanged: (v) => setState(() => _d = _d.copyWith(deliveryFee: () => int.tryParse(v))),
                ),
                const SizedBox(height: MmSpace.s2),
                TextField(
                  decoration: const InputDecoration(labelText: 'Quartier'),
                  onChanged: (v) => _d = _d.copyWith(district: v),
                ),
                const SizedBox(height: MmSpace.s2),
                TextField(
                  decoration: const InputDecoration(labelText: 'Repère'),
                  onChanged: (v) => _d = _d.copyWith(landmark: v),
                ),
              ],
              const SizedBox(height: MmSpace.s3),
              TextField(
                maxLength: 500,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Note sur la commande'),
                onChanged: (v) => _d = _d.copyWith(note: v),
              ),
            ],
          ),
          const SizedBox(height: MmSpace.s3),
          MmTile(
            title: 'Confirmation et paiement',
            icon: Icons.payments_outlined,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Confirmer la commande tout de suite'),
                value: _d.confirm,
                onChanged: (v) => setState(() => _d = _d.copyWith(confirm: v)),
              ),
              if (canPay) ...[
                TextField(
                  key: const ValueKey('new-order-paid'),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Déjà payé (FCFA)', hintText: '0'),
                  onChanged: (v) => _d = _d.copyWith(paymentAmount: int.tryParse(v.replaceAll(' ', '')) ?? 0),
                ),
                const SizedBox(height: MmSpace.s2),
                DropdownButtonFormField<String>(
                  initialValue: _d.paymentMethod,
                  decoration: const InputDecoration(labelText: 'Moyen'),
                  items: [
                    for (final m in PaymentMethod.selectable) DropdownMenuItem(value: m.code, child: Text(m.label)),
                  ],
                  onChanged: (v) => setState(() => _d = _d.copyWith(paymentMethod: v)),
                ),
              ],
              const SizedBox(height: MmSpace.s2),
              Text(
                'Articles ${fcfa(_d.itemsTotal)}${_d.delivery ? ' · livraison ${_d.deliveryFee == null ? 'à indiquer' : fcfa(_d.fee)}' : ''}',
                style: muted,
              ),
            ],
          ),
        ],
      ),
    );
  }

  static Widget _row(TextTheme text, String label, String value, {bool bold = false, Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: bold ? text.titleSmall : text.bodyMedium?.copyWith(color: color)),
        ),
        Text(value, style: bold ? text.titleMedium : text.bodyMedium?.copyWith(color: color)),
      ],
    ),
  );
}
