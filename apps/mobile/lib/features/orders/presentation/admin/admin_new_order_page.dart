import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../../catalog/domain/catalog_helpers.dart';
import '../../../catalog/presentation/admin/catalog_admin_providers.dart';
import '../../../pricing/data/pricing_repository.dart' show fcfa;
import '../../../profile/presentation/profile_providers.dart';
import '../../data/admin_orders_repository.dart';
import '../../data/orders_repository.dart' show PaymentMethod;
import 'admin_order_page.dart';
import 'admin_orders_page.dart';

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
  String? _productId;
  String? _color;
  String? _size;
  int _qty = 1;
  String? _lineError;
  String? _error;
  bool _adding = false;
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

  Future<void> _lookup() async {
    final phone = normalizePhone(_phone.text);
    if (phone == null) return;
    try {
      final c = await _repo.findCustomer(phone);
      if (!mounted) return;
      setState(() {
        _found = c;
        _looked = true;
        _d = _d.copyWith(customerId: () => c?.id);
      });
    } catch (_) {
      // recherche facultative : la saisie du nom reste possible
    }
  }

  Future<void> _addLine(List<ProductSummary> products, ProductVariant v) async {
    setState(() {
      _adding = true;
      _lineError = null;
    });
    try {
      final same = _d.lines.where((l) => l.variantId == v.id).firstOrNull;
      final qty = (same?.quantity ?? 0) + _qty;
      final total = await _repo.quoteLine(_productId!, v.id!, qty);
      final line = NewOrderLine(
        productId: _productId!,
        productName: products.firstWhere((p) => p.id == _productId).name,
        variantId: v.id!,
        color: v.colorName,
        size: v.size,
        quantity: qty,
        totalFcfa: total,
      );
      setState(() {
        _d = _d.copyWith(
          lines: same == null ? [..._d.lines, line] : [for (final l in _d.lines) l.variantId == v.id ? line : l],
        );
        _color = null;
        _size = null;
        _qty = 1;
      });
    } catch (e) {
      setState(() => _lineError = e.toString());
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _save() async {
    final d = _d.copyWith(phone: _phone.text);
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
    final products =
        (ref.watch(adminProductsProvider((search: '', status: PublicationStatus.published))).value ??
        const <ProductSummary>[]);
    final variants = _productId == null
        ? const <ProductVariant>[]
        : (ref.watch(adminVariantsProvider(_productId!)).value ?? const <ProductVariant>[])
              .where((v) => v.available)
              .toList();
    final colors = {for (final v in variants) v.colorName ?? ''}.toList();
    final sizes = {for (final v in variants.where((v) => (v.colorName ?? '') == _color)) v.size ?? ''}.toList();
    final variant = variants.where((v) => (v.colorName ?? '') == _color && (v.size ?? '') == _size).firstOrNull;
    final cities = ref.watch(citiesProvider).value ?? const <String>[];
    final canPay = perms.contains('payments.record');

    return Scaffold(
      appBar: AppBar(title: const Text('Nouvelle commande')),
      bottomNavigationBar: MmActionBar(
        children: [
          Row(
            children: [
              Expanded(child: Text('Total', style: text.titleMedium)),
              Text(fcfa(_d.total), key: const ValueKey('new-order-total'), style: text.titleLarge),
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
                  '${_found!.isGuest ? ' · sans compte' : ''}',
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
            icon: Icons.checkroom_outlined,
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
              DropdownButtonFormField<String>(
                key: const ValueKey('pick-product'),
                initialValue: _productId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Article'),
                items: [for (final p in products) DropdownMenuItem(value: p.id, child: Text(p.name))],
                onChanged: (v) => setState(() {
                  _productId = v;
                  _color = null;
                  _size = null;
                }),
              ),
              if (_productId != null) ...[
                const SizedBox(height: MmSpace.s2),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('pick-color-$_productId'),
                        initialValue: _color,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Couleur'),
                        items: [
                          for (final c in colors) DropdownMenuItem(value: c, child: Text(c.isEmpty ? 'Unique' : c)),
                        ],
                        onChanged: (v) => setState(() {
                          _color = v;
                          _size = null;
                        }),
                      ),
                    ),
                    const SizedBox(width: MmSpace.s2),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('pick-size-$_productId-$_color'),
                        initialValue: _size,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Taille'),
                        items: [
                          for (final s in sizes) DropdownMenuItem(value: s, child: Text(s.isEmpty ? 'Unique' : s)),
                        ],
                        onChanged: (v) => setState(() => _size = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: MmSpace.s2),
                Row(
                  children: [
                    Text('Quantité', style: text.bodyMedium),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Une de moins',
                      icon: const Icon(Icons.remove),
                      onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
                    ),
                    Text('$_qty', key: const ValueKey('pick-qty'), style: text.titleMedium),
                    IconButton(
                      tooltip: 'Une de plus',
                      icon: const Icon(Icons.add),
                      onPressed: _qty < 99 ? () => setState(() => _qty++) : null,
                    ),
                  ],
                ),
                MmButton(
                  key: const ValueKey('add-line'),
                  label: 'Ajouter',
                  variant: MmButtonVariant.secondary,
                  loading: _adding,
                  onPressed: variant == null || _adding ? null : () => _addLine(products, variant),
                ),
              ],
              if (_lineError != null) ...[
                const SizedBox(height: MmSpace.s2),
                MmBanner(kind: MmBannerKind.error, message: _lineError!),
              ],
            ],
          ),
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
}
