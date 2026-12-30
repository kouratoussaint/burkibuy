import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../presentation/public_shop_page.dart' show ShopBanner;
import '../../../core/format/date_time.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_pinned_search.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_setting_row.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../admin/data/console_repository.dart' show consoleHeaderProvider;
import '../../orders/presentation/order_parts.dart' show mmF;
import '../../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import '../presentation/shop_widgets.dart';
import '../shops.dart';
import 'admin_badges_pages.dart';
import 'admin_reports_pages.dart';
import 'market_admin.dart';
import 'shop_sheet.dart';
import 'market_widgets.dart';

MmStatusPill shopStatusPill(String status, {bool debtBlocked = false}) => switch (status) {
  'suspended' when debtBlocked => const MmStatusPill(label: 'Bloquée', kind: MmPillKind.bad),
  'suspended' => const MmStatusPill(label: 'Suspendue', kind: MmPillKind.bad),
  'closed' => const MmStatusPill(label: 'Fermée'),
  _ => const MmStatusPill(label: 'Ouverte', kind: MmPillKind.ok),
};

/// Vendeurs (maquette V1-A-Vendeurs).
class AdminShopsPage extends ConsumerStatefulWidget {
  const AdminShopsPage({super.key});

  static const route = '/admin/vendeurs';

  @override
  ConsumerState<AdminShopsPage> createState() => _AdminShopsPageState();
}

class _AdminShopsPageState extends ConsumerState<AdminShopsPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _filter = 'all';
  int _page = 0;
  bool _loading = true;
  bool _hasMore = false;
  Object? _error;
  List<AdminShop> _items = const [];
  Map<String, int> _counts = const {};

  /// Numéro de la dernière demande : une réponse en retard ne remplace pas la bonne liste.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    if (ref.read(myPermissionsProvider).value?.contains('shops.read') ?? true) _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final request = ++_request;
    setState(() {
      _page = more ? _page + 1 : 0;
      _loading = true;
      _error = null;
    });
    try {
      final r = await ref
          .read(marketAdminRepositoryProvider)
          .shops(filter: _filter, search: _search.text.trim(), page: _page);
      if (!mounted || request != _request) return;
      setState(() {
        _items = more ? [..._items, ...r.items] : r.items;
        _counts = r.counts;
        _hasMore = r.items.length == MarketAdminRepository.pageSize;
      });
    } catch (e) {
      if (mounted && request == _request) setState(() => _error = e);
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _open(AdminShop s) async {
    await context.push(AdminShopPage.routeFor(s.id));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    return MarketGate(
      title: 'Boutiques',
      right: 'Voir les boutiques et les signalements',
      allowed: perms.contains('shops.read'),
      child: Scaffold(
        appBar: AppBar(title: const Text('Boutiques')),
        body: MmPinnedSearch(
          search: TextField(
            key: const ValueKey('shops-search'),
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Boutique, vendeur, ville, WhatsApp…',
              prefixIcon: Icon(Icons.search, color: MmColors.inkMuted),
            ),
            onChanged: (_) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 400), _load);
            },
          ),
          child: RefreshIndicator(
            color: MmColors.primary,
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(MmSizes.pageGutter),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (id, label) in shopFilters)
                      if (id == 'all' || id == 'open' || id == _filter || (_counts[id] ?? 0) > 0)
                        MarketChip(
                          key: ValueKey('shops-$id'),
                          label: _counts[id] == null ? label : '$label ${_counts[id]}',
                          selected: _filter == id,
                          onSelected: () {
                            _filter = id;
                            _load();
                          },
                        ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_error != null)
                  MmErrorState(message: mmErrorMessage(_error!, 'Chargement impossible.'), onRetry: _load)
                else if (_loading && _items.isEmpty)
                  const MmListSkeleton(rows: 5, padding: EdgeInsets.zero)
                else if (_items.isEmpty)
                  const MmEmptyState(icon: Icons.storefront_outlined, title: 'Aucune boutique ne correspond.')
                else ...[
                  for (final s in _items) ...[_ShopCard(shop: s, onTap: () => _open(s)), const SizedBox(height: 10)],
                  if (_hasMore)
                    MmButton(
                      label: 'Charger plus',
                      variant: MmButtonVariant.secondary,
                      loading: _loading,
                      onPressed: () => _load(more: true),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShopCard extends StatelessWidget {
  const _ShopCard({required this.shop, required this.onTap});

  final AdminShop shop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MarketCard(
    key: ValueKey('shop-${shop.id}'),
    onTap: onTap,
    leading: ShopLogo(name: shop.name, path: shop.logoPath),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(shop.name, style: const TextStyle(fontWeight: FontWeight.w700)),
        Text(
          '${shop.isPlatform ? 'Boutique de la plateforme' : shop.ownerName ?? 'Propriétaire sans nom'}, ${shop.city}',
          style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            shopStatusPill(shop.status, debtBlocked: shop.debtBlocked),
            if (shop.verified) const MmStatusPill(label: 'Vérifiée', kind: MmPillKind.ok),
            if (shop.badgePending) const MmStatusPill(label: 'Vérification demandée', kind: MmPillKind.warn),
            if (shop.openReports > 0)
              MmStatusPill(
                label: '${shop.openReports} signalement${shop.openReports > 1 ? 's' : ''}',
                kind: MmPillKind.bad,
              ),
          ],
        ),
      ],
    ),
  );
}

/// Fiche d'un vendeur (maquette V1-A-FicheVendeur) : commission, articles en ligne, suspension.
class AdminShopPage extends ConsumerStatefulWidget {
  const AdminShopPage({super.key, required this.shopId});

  static const route = '/admin/vendeurs/:id';
  static String routeFor(String id) => '/admin/vendeurs/$id';

  final String shopId;

  @override
  ConsumerState<AdminShopPage> createState() => _AdminShopPageState();
}

class _AdminShopPageState extends ConsumerState<AdminShopPage> {
  bool _busy = false;

  Future<void> _run(Future<void> Function(MarketAdminRepository) action, String done) async {
    setState(() => _busy = true);
    try {
      await action(ref.read(marketAdminRepositoryProvider));
      if (!mounted) return;
      ref
        ..invalidate(adminShopProvider(widget.shopId))
        ..invalidate(adminShopProductsProvider(widget.shopId))
        ..invalidate(shopReportsProvider)
        ..invalidate(consoleHeaderProvider);
      MmToast.show(context, done, kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _suspend(AdminShop s) async {
    if (s.status == 'suspended') {
      return _run((r) => r.setSuspended(s.id, suspended: false), 'Boutique rouverte ; le vendeur est prévenu.');
    }
    final reason = await askReason(
      context,
      title: 'Suspendre « ${s.name} » ?',
      message: 'Tous ses articles seront hors ligne. Le vendeur reçoit ce motif.',
      confirm: 'Suspendre',
    );
    if (reason == null) return;
    await _run(
      (r) => r.setSuspended(s.id, suspended: true, reason: reason),
      'Boutique suspendue ; le vendeur est prévenu.',
    );
  }

  Future<void> _removeBanner(AdminShop s) async {
    final reason = await askBannerReason(context);
    if (reason == null) return;
    await _run((r) => r.removeBanner(s.id, reason), 'Bannière retirée ; le vendeur est prévenu.');
    ref.invalidate(shopPageProvider(s.id));
  }

  Future<void> _withdraw(AdminShopProduct p) async {
    final reason = await askReason(
      context,
      title: 'Retirer « ${p.name} » ?',
      message: 'Le vendeur reçoit ce motif et ne peut pas remettre l’article en ligne.',
      confirm: 'Retirer',
    );
    if (reason == null) return;
    await _run((r) => r.withdrawProduct(p.id, reason), 'Article retiré ; le vendeur est prévenu.');
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final data = ref.watch(adminShopProvider(widget.shopId));
    final value = data.value;
    final s = value?.shop;
    final canManage = perms.contains('shops.manage') && s != null && !s.isPlatform && s.status != 'closed';
    return MarketGate(
      title: 'Vendeur',
      right: 'Voir les vendeurs et les signalements',
      allowed: perms.contains('shops.read'),
      child: Scaffold(
        appBar: AppBar(title: const Text('Vendeur')),
        body: data.hasError && value == null
            ? MmErrorState(
                message: mmErrorMessage(data.error!, 'Chargement impossible.'),
                onRetry: () => ref.invalidate(adminShopProvider(widget.shopId)),
              )
            : !data.hasValue
            ? const MmListSkeleton(rows: 4)
            : s == null
            ? const MmEmptyState(icon: Icons.storefront_outlined, title: 'Cette boutique n’existe plus.')
            : ListView(
                padding: const EdgeInsets.all(MmSizes.pageGutter),
                children: [
                  MarketHero(
                    leading: ShopLogo(name: s.name, path: s.logoPath),
                    title: s.name,
                    subtitle: 'Ouverte le ${mmDateTime(s.createdAt)}',
                    trailing: shopStatusPill(s.status, debtBlocked: s.debtBlocked),
                  ),
                  const SizedBox(height: 12),
                  // Lot C3 : propriétaire même sans nom, chiffres, ruptures, relevés, historique.
                  if (!s.isPlatform) ...[
                    ShopSheetSection(shopId: s.id, ownRate: s.ownRate),
                    const SizedBox(height: 12),
                  ],
                  if (s.badgePending && perms.contains('shops.verify')) ...[
                    _Alert(
                      icon: Icons.verified_outlined,
                      label: 'Vérification demandée, documents à contrôler',
                      onTap: () => context.push(AdminBadgesPage.route),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (s.openReports > 0) ...[
                    _Alert(
                      icon: Icons.outlined_flag,
                      label: '${s.openReports} signalement${s.openReports > 1 ? 's' : ''} à traiter',
                      onTap: () => context.push(AdminReportsPage.route),
                    ),
                    const SizedBox(height: 12),
                  ],
                  MmTile(
                    children: [
                      if (!s.isPlatform) MarketLine('Propriétaire', s.ownerName ?? 'Nom pas encore donné'),
                      MarketLine('Type', s.type.label),
                      MarketLine('Badge', s.verified ? 'Boutique vérifiée' : 'Sans badge'),
                      if (s.whatsapp != null) MarketLine('WhatsApp', marketPhone(s.whatsapp!)),
                      MarketLine('Adresse', s.place),
                      MarketLine('Retrait sur place', s.pickup ? 'Oui' : 'Non'),
                      if (s.debtFcfa > 0) MarketLine('Doit à BurkiBuy', mmF(s.debtFcfa)),
                      if (s.suspendedReason != null) MarketLine('Motif de la suspension', s.suspendedReason!),
                      if (s.whatsapp != null && !s.isPlatform)
                        MmButton(
                          label: 'Écrire sur WhatsApp',
                          icon: Icons.chat_outlined,
                          variant: MmButtonVariant.secondary,
                          onPressed: () => ref.read(externalLinkLauncherProvider)(
                            Uri.https('wa.me', '/${s.whatsapp!.replaceAll('+', '')}', {
                              'text': 'Bonjour, ici BurkiBuy, au sujet de votre boutique « ${s.name} ».',
                            }),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (s.bannerPath case final path?) ...[
                    MmTile(
                      key: const ValueKey('shop-banner'),
                      title: 'Bannière',
                      icon: Icons.panorama_outlined,
                      children: [
                        ShopBanner(path: path, shop: s.name),
                        if (canManage)
                          MmButton(
                            key: const ValueKey('banner-remove'),
                            label: 'Retirer la bannière',
                            icon: Icons.delete_outline,
                            variant: MmButtonVariant.danger,
                            onPressed: _busy ? null : () => _removeBanner(s),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  // Paiement à la livraison, boutique par boutique (maquette P-A-Boutique, 29/12/2026).
                  MmTile(
                    key: const ValueKey('shop-payment'),
                    title: 'Paiement',
                    icon: Icons.account_balance_wallet_outlined,
                    children: [
                      MmSettingSwitch(
                        key: const ValueKey('shop-cod'),
                        label: 'Paiement à la livraison',
                        hint: s.cod
                            ? 'En espèces ou mobile money, à la remise'
                            : 'Coupé : ses clients paient à la commande',
                        value: s.cod,
                        onChanged: (v) {
                          if (!canManage || _busy) return;
                          _run(
                            (r) => r.setCod(s.id, v),
                            v ? 'Paiement à la livraison activé.' : 'Paiement à la livraison coupé.',
                          );
                        },
                      ),
                      const MmSettingDivider(),
                      const MmSettingRow(
                        label: 'Paiement mobile à la commande',
                        hint: 'À BurkiBuy, vérifié par l’équipe',
                        child: Text('Toujours', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      const Text(
                        'Le vendeur voit ce réglage dans sa boutique, sans pouvoir le changer.',
                        style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (!s.isPlatform) ...[
                    _CommissionTile(
                      key: ValueKey('commission-${s.ownRate}'),
                      shop: s,
                      generalRate: value!.generalRate,
                      enabled: perms.contains('shops.commission') && !_busy,
                      onSave: (rate) => _run(
                        (r) => r.setCommission(rate, shopId: s.id),
                        rate == null ? 'Taux général appliqué.' : 'Taux propre enregistré.',
                      ),
                    ),
                    const SizedBox(height: 12),
                    MmTile(
                      title: 'Qui livre',
                      icon: Icons.local_shipping_outlined,
                      children: [
                        RadioGroup<String>(
                          groupValue: s.carrier ?? '',
                          onChanged: (v) {
                            if (!canManage || _busy || v == null) return;
                            _run((r) => r.setCarrier(s.id, v.isEmpty ? null : v), 'Livraison réglée.');
                          },
                          child: Column(
                            children: [
                              for (final (value, label) in const [
                                ('', 'Comme les autres (règle générale)'),
                                ('seller', 'Ce vendeur livre ses commandes'),
                                ('platform', 'BurkiBuy livre ses commandes'),
                              ])
                                RadioListTile<String>(
                                  key: ValueKey('carrier-$value'),
                                  value: value,
                                  enabled: canManage,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(label),
                                ),
                            ],
                          ),
                        ),
                        const Text(
                          'Vaut pour les prochaines commandes.',
                          style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  _Products(shopId: s.id, onWithdraw: canManage && !_busy ? _withdraw : null),
                ],
              ),
        bottomNavigationBar: canManage
            ? MmActionBar(
                children: [
                  MmButton(
                    key: const ValueKey('shop-suspend'),
                    label: s.status == 'suspended' ? 'Rouvrir la boutique' : 'Suspendre la boutique',
                    variant: s.status == 'suspended' ? MmButtonVariant.primary : MmButtonVariant.danger,
                    loading: _busy,
                    onPressed: () => _suspend(s),
                  ),
                ],
              )
            : null,
      ),
    );
  }
}

class _Alert extends StatelessWidget {
  const _Alert({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = MmPillKind.warn.foreground;
    return Material(
      color: MmPillKind.warn.background,
      borderRadius: BorderRadius.circular(MmRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(
          label,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: color),
        ),
        trailing: Icon(Icons.chevron_right, color: color),
        onTap: onTap,
      ),
    );
  }
}

class _CommissionTile extends StatefulWidget {
  const _CommissionTile({
    super.key,
    required this.shop,
    required this.generalRate,
    required this.enabled,
    required this.onSave,
  });

  final AdminShop shop;
  final num? generalRate;
  final bool enabled;
  final void Function(num? rate) onSave;

  @override
  State<_CommissionTile> createState() => _CommissionTileState();
}

class _CommissionTileState extends State<_CommissionTile> {
  late bool _own = widget.shop.ownRate != null;
  late final _rate = TextEditingController(
    text: widget.shop.ownRate == null ? '' : rateLabel(widget.shop.ownRate!).replaceAll(' %', ''),
  );
  String? _error;

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  void _save() {
    final rate = _own ? parseRate(_rate.text) : null;
    if (_own && rate == null) {
      return setState(() => _error = 'Un taux entre 0 et 100, avec deux décimales au plus.');
    }
    setState(() => _error = null);
    widget.onSave(rate);
  }

  @override
  Widget build(BuildContext context) => MmTile(
    title: 'Commission',
    icon: Icons.account_balance_wallet_outlined,
    children: [
      RadioGroup<bool>(
        groupValue: _own,
        onChanged: (v) {
          if (widget.enabled) setState(() => _own = v ?? false);
        },
        child: Column(
          children: [
            RadioListTile<bool>(
              value: false,
              enabled: widget.enabled,
              contentPadding: EdgeInsets.zero,
              title: Text(
                widget.generalRate == null
                    ? 'Taux général, à régler'
                    : 'Taux général, ${rateLabel(widget.generalRate!)}',
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: RadioListTile<bool>(
                    key: const ValueKey('own-rate'),
                    value: true,
                    enabled: widget.enabled,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Taux propre à cette boutique'),
                  ),
                ),
                SizedBox(
                  width: 92,
                  child: TextField(
                    key: const ValueKey('own-rate-value'),
                    controller: _rate,
                    enabled: widget.enabled,
                    textAlign: TextAlign.right,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(hintText: '%', suffixText: '%', isDense: true),
                    onChanged: (_) => setState(() => _own = true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
      if (widget.enabled)
        MmButton(key: const ValueKey('save-rate'), label: 'Enregistrer le taux', onPressed: _save)
      else
        const Text(
          'Changer le taux demande le droit « Régler la commission ».',
          style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
        ),
    ],
  );
}

class _Products extends ConsumerWidget {
  const _Products({required this.shopId, required this.onWithdraw});

  final String shopId;
  final void Function(AdminShopProduct)? onWithdraw;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final products = ref.watch(adminShopProductsProvider(shopId));
    return MmTile(
      title: 'Articles en ligne',
      icon: Icons.shopping_bag_outlined,
      trailing: products.hasValue
          ? Text('${products.value!.length}', style: const TextStyle(color: MmColors.inkMuted))
          : null,
      children: switch (products) {
        AsyncValue(value: final v?) when v.isEmpty => const [
          Text('Aucun article en ligne.', style: TextStyle(color: MmColors.inkMuted)),
        ],
        AsyncValue(value: final v?) => [
          for (final p in v)
            Row(
              children: [
                MarketThumb(path: p.thumbPath, size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        p.priceFcfa == null ? 'Sans prix' : '${mmAmount(p.priceFcfa!)} F',
                        style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                      ),
                    ],
                  ),
                ),
                if (onWithdraw != null)
                  TextButton(
                    key: ValueKey('withdraw-${p.id}'),
                    style: TextButton.styleFrom(foregroundColor: MmPillKind.bad.foreground),
                    onPressed: () => onWithdraw!(p),
                    child: const Text('Retirer'),
                  ),
              ],
            ),
        ],
        AsyncError(:final error) => [
          MmBanner(kind: MmBannerKind.error, message: mmErrorMessage(error, 'Chargement impossible.')),
        ],
        _ => const [MmSkeleton(height: 48, radius: 12)],
      },
    );
  }
}
