import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_tabs.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../banners/banner_design.dart';
import '../../catalog/data/catalog_repository.dart' show ProductSummary;
import '../../catalog/domain/catalog_helpers.dart' show PublicationStatus;
import '../../catalog/presentation/shop/product_page.dart' show ProductPage;
import '../../orders/data/admin_orders_repository.dart' show AdminOrderList;
import '../../orders/presentation/admin/admin_order_page.dart' show AdminOrderPage;
import '../../orders/presentation/admin/admin_orders_page.dart' show StaffStatusBadge, adminOrdersRepositoryProvider;
import '../../reviews/data/reviews_repository.dart' show AdminReview;
import '../../reviews/presentation/admin_reviews_page.dart' show AdminReviewsPage;
import '../../reviews/presentation/review_widgets.dart' show reviewsRepositoryProvider;
import '../presentation/public_shop_page.dart' show PublicShopPage, ShopBanner;
import 'admin_payouts_pages.dart' show AdminPayoutPage;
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

/// Une boutique (lot 3, maquette L3-14) : Résumé, Articles, Commandes, Argent, Avis, Historique, Réglages.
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
  String _period = '30d';

  /// Dernière fiche reçue : elle reste affichée pendant le chargement d'une autre période.
  ShopSheetData? _sheet;

  Future<void> _run(Future<void> Function(MarketAdminRepository) action, String done) async {
    setState(() => _busy = true);
    try {
      await action(ref.read(marketAdminRepositoryProvider));
      if (!mounted) return;
      ref
        ..invalidate(adminShopProvider(widget.shopId))
        ..invalidate(adminShopProductsProvider)
        ..invalidate(shopSheetProvider)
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

  Future<void> _withdraw(ProductSummary p) async {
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
    return MarketGate(
      title: 'Boutique',
      right: 'Voir les vendeurs et les signalements',
      allowed: perms.contains('shops.read'),
      child: s == null
          ? Scaffold(
              appBar: AppBar(title: const Text('Boutique')),
              body: data.hasError
                  ? MmErrorState(
                      message: mmErrorMessage(data.error!, 'Chargement impossible.'),
                      onRetry: () => ref.invalidate(adminShopProvider(widget.shopId)),
                    )
                  : !data.hasValue
                  ? const MmListSkeleton(rows: 4)
                  : const MmEmptyState(icon: Icons.storefront_outlined, title: 'Cette boutique n’existe plus.'),
            )
          : _page(context, perms, s, value!.generalRate),
    );
  }

  /// Fiche à onglets (lot 3, maquette L3-14).
  Widget _page(BuildContext context, Set<String> perms, AdminShop s, num? generalRate) {
    final sheet = ref.watch(shopSheetProvider((s.id, _period)));
    if (sheet.value != null) _sheet = sheet.value;
    final d = _sheet;
    String n(String label, String key, [int fallback = 0]) {
      final v = d?.counts[key] ?? fallback;
      return v > 0 ? '$label $v' : label;
    }

    Widget wait(Widget Function(ShopSheetData) child) => d == null
        ? sheet.hasError
              ? MmErrorState(
                  what: 'la fiche de la boutique',
                  message: mmErrorMessage(sheet.error!, 'Chargement impossible.'),
                  onRetry: () => ref.invalidate(shopSheetProvider((s.id, _period))),
                )
              : const MmListSkeleton(rows: 3, thumbnail: false)
        : child(d);
    final canManage = perms.contains('shops.manage') && !s.isPlatform && s.status != 'closed';
    return MmTabbedPage(
      title: 'Boutique',
      actions: [
        if (s.status == 'open')
          IconButton(
            tooltip: 'Voir la page de la boutique',
            icon: const Icon(Icons.visibility_outlined, color: MmColors.primary),
            onPressed: () => context.push(PublicShopPage.routeFor(s.id)),
          ),
        if (s.whatsapp != null && !s.isPlatform)
          IconButton(
            tooltip: 'Écrire sur WhatsApp',
            icon: const Icon(Icons.chat_outlined, color: MmColors.primary),
            onPressed: () => ref.read(externalLinkLauncherProvider)(
              Uri.https('wa.me', '/${s.whatsapp!.replaceAll('+', '')}', {
                'text': 'Bonjour, ici BurkiBuy, au sujet de votre boutique « ${s.name} ».',
              }),
            ),
          ),
      ],
      header: Row(
        children: [
          SizedBox.square(
            dimension: 58,
            child: FittedBox(
              child: ShopLogo(name: s.name, path: s.logoPath),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.name,
                  style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w700, fontSize: 18),
                ),
                Text(
                  '${s.isPlatform ? 'Boutique de la plateforme' : s.ownerName ?? 'Propriétaire sans nom'}, ${s.city}',
                  style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    shopStatusPill(s.status, debtBlocked: s.debtBlocked),
                    if (d?.pausedUntil != null) const MmStatusPill(label: 'En pause', kind: MmPillKind.warn),
                    if (s.verified) const MmStatusPill(label: 'Vérifiée', kind: MmPillKind.ok),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      tabs: [
        (label: 'Résumé', child: wait((d) => _summary(context, perms, s, d, canManage: canManage))),
        (
          label: n('Articles', 'products', s.productsOnline),
          child: _Goods(shopId: s.id, onWithdraw: canManage && !_busy ? _withdraw : null),
        ),
        if (perms.contains('orders.read')) (label: n('Commandes', 'orders'), child: _Orders(shopId: s.id)),
        if (!s.isPlatform) (label: 'Argent', child: wait((d) => ShopMoneyTab(shopId: s.id, sheet: d))),
        if (perms.contains('catalog.manage')) (label: n('Avis', 'reviews'), child: _Reviews(shopId: s.id)),
        (label: 'Historique', child: wait((d) => ShopHistoryTab(sheet: d))),
        if (s.status != 'closed')
          (label: 'Réglages', child: _settings(perms, s, generalRate, d?.bannerAt, d?.banner, canManage: canManage)),
      ],
    );
  }

  Widget _summary(BuildContext context, Set<String> perms, AdminShop s, ShopSheetData d, {required bool canManage}) {
    int m(String k) => d.money['${k}_fcfa'] ?? 0;
    String plural(int n, String one, String many) => '$n ${n > 1 ? many : one}';
    final since = d.toConfirmSince;
    return MmTabList(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 6,
            children: [
              for (final e in sheetPeriods.entries)
                ChoiceChip(
                  key: ValueKey('period-${e.key}'),
                  label: Text(e.value),
                  selected: _period == e.key,
                  onSelected: (_) => setState(() => _period = e.key),
                ),
            ],
          ),
        ),
        ShopFigures([
          (label: 'Ventes', value: mmF(d.salesFcfa), hint: plural(d.orders, 'commande livrée', 'commandes livrées')),
          if (!s.isPlatform)
            (
              label: 'Commission',
              value: mmF(d.commissionFcfa),
              hint: s.ownRate == null ? 'Taux général' : 'Taux propre, ${rateLabel(s.ownRate!)}',
            ),
          if (!s.isPlatform)
            (
              label: 'Disponible',
              value: mmF(m('available')),
              hint: m('requested') > 0 ? '${mmF(m('requested'))} en retrait' : '${mmF(m('pending'))} en attente',
            ),
          (
            label: 'Note',
            value: d.rating == null ? 'Aucune' : '${'${d.rating}'.replaceAll('.', ',')} sur 5',
            hint: '${d.reviews} avis',
          ),
        ]),
        if (d.payout case final p?)
          _Alert(
            icon: MmIcons.forSellers,
            label: 'Un retrait de ${mmF(p.amountFcfa)} attend, à envoyer avant le ${mmDateTime(p.dueAt)}.',
            onTap: perms.contains('shops.payouts') ? () => context.push(AdminPayoutPage.routeFor(p.id)) : null,
          ),
        if (d.toConfirm > 0 && !s.isPlatform)
          _Alert(
            key: const ValueKey('shop-remind'),
            icon: MmIcons.orders,
            label:
                '${plural(d.toConfirm, 'commande à confirmer', 'commandes à confirmer')}'
                '${since == null ? '' : ' depuis ${shopDelay(DateTime.now().difference(since).inMinutes)}'}.',
            action: canManage ? 'Relancer' : null,
            onTap: canManage && !_busy ? () => _run((r) => r.remindShop(s.id), 'Rappel envoyé au vendeur.') : null,
          ),
        if (s.badgePending && perms.contains('shops.verify'))
          _Alert(
            icon: Icons.verified_outlined,
            label: 'Vérification demandée, documents à contrôler',
            onTap: () => context.push(AdminBadgesPage.route),
          ),
        if (s.openReports > 0)
          _Alert(
            icon: Icons.outlined_flag,
            label: '${s.openReports} signalement${s.openReports > 1 ? 's' : ''} à traiter',
            onTap: () => context.push(AdminReportsPage.route),
          ),
        if (s.suspendedReason != null)
          _Alert(icon: Icons.lock_outline, label: 'Motif de la suspension : ${s.suspendedReason}'),
        if (d.top.isNotEmpty)
          MmPanel(
            title: 'Meilleures ventes',
            children: [
              for (final t in d.top)
                MmPanelRow(
                  leading: MarketThumb(path: t.thumb, size: 46),
                  title: Text(t.name),
                  subtitle: plural(t.sold, 'vendu', 'vendus'),
                  trailing: Text(
                    t.priceFcfa == null ? '' : mmF(t.priceFcfa!),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        if (d.stockouts.isNotEmpty)
          MmPanel(
            title: 'Ruptures de stock',
            children: [
              for (final p in d.stockouts)
                MmPanelRow(
                  title: Text(p),
                  pill: const MmStatusPill(label: 'Stock 0', kind: MmPillKind.bad),
                ),
            ],
          ),
        MmPanel(
          title: s.isPlatform ? 'Boutique' : 'Vendeur',
          children: [
            if (d.hasOwner && d.ownerIncomplete)
              MmPanelInfo(
                Icons.person_outline,
                'Propriétaire : nom pas encore donné',
                hint: [?d.ownerEmail, ?d.ownerPhone].join(', '),
              )
            else if (d.hasOwner)
              MmPanelInfo(Icons.person_outline, d.ownerName ?? s.ownerName ?? '', hint: s.type.label),
            if (s.whatsapp != null) MmPanelInfo(Icons.call_outlined, marketPhone(s.whatsapp!), hint: 'WhatsApp'),
            MmPanelInfo(
              Icons.place_outlined,
              s.place,
              hint: s.pickup ? 'Retrait sur place accepté' : 'Pas de retrait sur place',
            ),
            MmPanelInfo(
              Icons.local_shipping_outlined,
              s.isPlatform || s.carrier == 'platform'
                  ? 'BurkiBuy livre ses commandes'
                  : s.carrier == 'seller'
                  ? 'Livre ses commandes'
                  : 'Livraison : règle générale',
              hint: s.cod ? 'Paiement à la livraison accepté' : 'Paiement à la commande',
            ),
            if (d.confirmMinutes != null)
              MmPanelInfo(
                Icons.schedule_rounded,
                'Confirme en ${shopDelay(d.confirmMinutes!)}',
                hint: 'En moyenne sur 30 jours',
              ),
            if (s.debtFcfa > 0) MmPanelInfo(Icons.warning_amber_rounded, 'Doit ${mmF(s.debtFcfa)} à BurkiBuy'),
            MmPanelInfo(
              Icons.assignment_return_outlined,
              '${plural(d.cancelled, 'annulée', 'annulées')}, ${plural(d.returns, 'retour', 'retours')}',
              hint: 'Sur ${plural(d.ordersTotal, 'commande', 'commandes')}',
            ),
          ],
        ),
      ],
    );
  }

  Widget _settings(
    Set<String> perms,
    AdminShop s,
    num? generalRate,
    DateTime? bannerAt,
    BannerDesign? design, {
    required bool canManage,
  }) {
    return MmTabList(
      children: [
        if (!s.isPlatform)
          _CommissionTile(
            key: ValueKey('commission-${s.ownRate}'),
            shop: s,
            generalRate: generalRate,
            enabled: perms.contains('shops.commission') && !_busy,
            onSave: (rate) => _run(
              (r) => r.setCommission(rate, shopId: s.id),
              rate == null ? 'Taux général appliqué.' : 'Taux propre enregistré.',
            ),
          ),
        MmTile(
          key: const ValueKey('shop-payment'),
          title: 'Paiement',
          icon: Icons.account_balance_wallet_outlined,
          children: [
            MmSettingSwitch(
              key: const ValueKey('shop-cod'),
              label: 'Paiement à la livraison',
              hint: s.cod ? 'En espèces ou mobile money, à la remise' : 'Coupé : ses clients paient à la commande',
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
        if (!s.isPlatform)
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
        if (s.bannerPath != null || design != null) ...[
          MmTile(
            key: const ValueKey('shop-banner'),
            title: bannerAt == null ? 'Bannière' : 'Bannière, ajoutée le ${mmDateTime(bannerAt)}',
            icon: Icons.panorama_outlined,
            children: [
              if (design != null) DesignBanner(design) else ShopBanner(path: s.bannerPath!, shop: s.name),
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
        ],
        if (canManage)
          MmPanel(
            title: s.status == 'suspended' ? 'Boutique suspendue' : 'Suspendre la boutique',
            children: [
              Text(
                s.status == 'suspended' ? 'Rouverte, ses articles redeviennent visibles et le vendeur est prévenu.' : 'Ses articles ne sont plus en vente ; les commandes en cours continuent. Un motif est envoyé au vendeur.',
                style: const TextStyle(color: MmColors.inkMuted),
              ),
              const SizedBox(height: 10),
              MmButton(
                key: const ValueKey('shop-suspend'),
                label: s.status == 'suspended' ? 'Rouvrir la boutique' : 'Suspendre la boutique',
                variant: s.status == 'suspended' ? MmButtonVariant.primary : MmButtonVariant.danger,
                loading: _busy,
                onPressed: () => _suspend(s),
              ),
            ],
          ),
      ],
    );
  }
}

class _Alert extends StatelessWidget {
  const _Alert({super.key, required this.icon, required this.label, this.action, this.onTap});

  final IconData icon;
  final String label;

  /// « Relancer » ; vide : une flèche quand l'alerte s'ouvre.
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = MmPillKind.warn.foreground;
    return Material(
      color: MmPillKind.warn.background,
      borderRadius: BorderRadius.circular(MmRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(label, style: const TextStyle(fontSize: 14)),
        trailing: action != null
            ? Text(
                action!,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: MmColors.primary),
              )
            : onTap == null
            ? null
            : Icon(Icons.chevron_right, color: color),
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

/// Articles de la boutique (maquette L3-14) : photo, prix, stock, état  ; toucher un article ouvre ses actions.
class _Goods extends ConsumerStatefulWidget {
  const _Goods({required this.shopId, required this.onWithdraw});

  final String shopId;
  final void Function(ProductSummary)? onWithdraw;

  @override
  ConsumerState<_Goods> createState() => _GoodsState();
}

class _GoodsState extends ConsumerState<_Goods> with AutomaticKeepAliveClientMixin {
  String _status = 'all';
  Map<String, int> _counts = const {};

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final goods = ref.watch(adminShopProductsProvider((widget.shopId, _status)));
    _counts = goods.value?.counts ?? _counts;
    final items = goods.value?.items;
    return MmTabList(
      gap: 8,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 6,
            children: [
              for (final (id, label) in const [
                ('all', 'Tous'),
                ('published', 'En ligne'),
                ('out', 'Rupture'),
                ('draft', 'Brouillons'),
                ('archived', 'Archivés'),
              ])
                if (id != 'archived' || (_counts[id] ?? 0) > 0)
                  ChoiceChip(
                    key: ValueKey('goods-$id'),
                    label: Text(_counts[id] == null ? label : '$label ${_counts[id]}'),
                    selected: _status == id,
                    onSelected: (_) => setState(() => _status = id),
                  ),
            ],
          ),
        ),
        if (goods.hasError && items == null)
          MmBanner(kind: MmBannerKind.error, message: mmErrorMessage(goods.error!, 'Chargement impossible.'))
        else if (items == null)
          const MmSkeleton(height: 80, radius: 12)
        else if (items.isEmpty)
          const MmPanel(
            children: [Text('Aucun article ici.', style: TextStyle(color: MmColors.inkMuted))],
          ),
        for (final p in items ?? const <ProductSummary>[]) _good(p),
      ],
    );
  }

  Widget _good(ProductSummary p) {
    final out = (p.stock ?? 0) <= 0;
    final pill = p.withdrawn
        ? const MmStatusPill(label: 'Retiré', kind: MmPillKind.bad)
        : switch (p.status) {
            PublicationStatus.published when out => const MmStatusPill(label: 'Rupture', kind: MmPillKind.bad),
            PublicationStatus.published => const MmStatusPill(label: 'En ligne', kind: MmPillKind.ok),
            PublicationStatus.archived => const MmStatusPill(label: 'Archivé', kind: MmPillKind.mute),
            _ => const MmStatusPill(label: 'Brouillon', kind: MmPillKind.mute),
          };
    final live = p.status == PublicationStatus.published && !p.withdrawn;
    return InkWell(
      key: ValueKey('good-${p.id}'),
      borderRadius: BorderRadius.circular(MmRadius.lg),
      onTap: live ? () => _menu(p) : null,
      child: MmPanel(
        children: [
          Row(
            children: [
              MarketThumb(path: p.thumbPath, size: 60),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text.rich(
                      TextSpan(
                        text: p.priceFcfa == null ? 'Sans prix' : mmF(p.priceFcfa!),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                        children: [
                          TextSpan(
                            text: '  ${p.stock ?? 0} en stock',
                            style: const TextStyle(fontWeight: FontWeight.w400, fontSize: 13, color: MmColors.inkMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              pill,
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _menu(ProductSummary p) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          ListTile(
            leading: const Icon(Icons.visibility_outlined, color: MmColors.primary),
            title: const Text('Voir l’article'),
            onTap: () {
              Navigator.pop(sheet);
              context.push(ProductPage.routeFor(p.id));
            },
          ),
          if (widget.onWithdraw != null)
            ListTile(
              key: ValueKey('withdraw-${p.id}'),
              leading: const Icon(Icons.visibility_off_outlined, color: MmColors.error),
              title: const Text('Retirer de la vente'),
              onTap: () {
                Navigator.pop(sheet);
                widget.onWithdraw!(p);
              },
            ),
        ],
      ),
    ),
  );
}

final _shopOrdersProvider = FutureProvider.autoDispose.family<AdminOrderList, String>(
  (ref, id) => ref.watch(adminOrdersRepositoryProvider).list(shopId: id),
);
final _shopReviewsProvider = FutureProvider.autoDispose.family<List<AdminReview>, String>(
  (ref, id) => ref.watch(reviewsRepositoryProvider).adminList(shopId: id),
);

/// Contenu chargé d'un onglet : attente, erreur, vide, puis les lignes dans une carte.
class _Loaded<T> extends StatelessWidget {
  const _Loaded({required this.value, required this.empty, required this.rows});

  final AsyncValue<List<T>> value;
  final String empty;
  final Widget Function(int index, T item) rows;

  @override
  Widget build(BuildContext context) {
    final list = value.value;
    if (list == null) {
      return value.hasError
          ? MmErrorState(message: mmErrorMessage(value.error!, 'Chargement impossible.'))
          : const MmListSkeleton(rows: 3, thumbnail: false);
    }
    return MmTabList(
      children: [
        MmPanel(
          children: [
            for (final (i, x) in list.indexed) rows(i, x),
            if (list.isEmpty) Text(empty, style: const TextStyle(color: MmColors.inkMuted)),
          ],
        ),
      ],
    );
  }
}

class _Orders extends ConsumerWidget {
  const _Orders({required this.shopId});

  final String shopId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Loaded(
    value: ref.watch(_shopOrdersProvider(shopId)).whenData((l) => l.items),
    empty: 'Aucune commande.',
    rows: (i, o) => MmPanelRow(
      divider: i > 0,
      title: Text(o.customerName ?? 'Client sans nom'),
      subtitle: '${o.number}, ${mmDateTimeShort(o.createdAt)}',
      trailing: Text(mmF(o.totalFcfa), style: const TextStyle(fontWeight: FontWeight.w700)),
      pill: o.late ? const MmStatusPill(label: 'En retard', kind: MmPillKind.bad) : StaffStatusBadge(status: o.status),
      onTap: () => context.push(AdminOrderPage.routeFor(o.id)),
    ),
  );
}

class _Reviews extends ConsumerWidget {
  const _Reviews({required this.shopId});

  final String shopId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Loaded(
    value: ref.watch(_shopReviewsProvider(shopId)),
    empty: 'Aucun avis.',
    rows: (i, r) => MmPanelRow(
      divider: i > 0,
      leading: MarketThumb(path: r.thumb, size: 46),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var k = 1; k <= 5; k++)
                Icon(
                  k <= r.rating ? Icons.star_rounded : Icons.star_outline_rounded,
                  size: 16,
                  color: MmColors.rating,
                  semanticLabel: k == 1 ? '${r.rating} sur 5' : null,
                ),
            ],
          ),
          Text(r.productName),
        ],
      ),
      subtitle: [?r.comment, '${r.author}, ${mmDateTime(r.createdAt)}'].join('\n'),
      pill: r.status == 'hidden' ? const MmStatusPill(label: 'Masqué', kind: MmPillKind.mute) : null,
      onTap: () => context.push(AdminReviewsPage.route),
    ),
  );
}
