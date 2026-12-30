import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/order_parts.dart' show AmountLine, mmF, waitingFor;
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../returns/returns.dart' show shopReturnsProvider;
import '../../returns/seller_returns_pages.dart';
import '../shops.dart';
import 'badge_page.dart';
import 'my_products_page.dart';
import 'public_shop_page.dart';
import 'shop_form_page.dart';
import '../admin/market_widgets.dart' show MarketCount;
import '../seller_money.dart';
import '../seller_orders.dart';
import '../seller_stats.dart';
import 'money_widgets.dart';
import 'seller_money_page.dart';
import 'seller_orders_page.dart';
import 'seller_stats_page.dart';
import 'shop_widgets.dart';

const _all = (filter: 'all', search: '', sort: 'recent');

/// « Ma boutique » (maquettes V2-A-MaBoutique, validée le 30/12/2026).
class MyShopPage extends ConsumerWidget {
  const MyShopPage({super.key});

  static const route = '/ma-boutique';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(myShopProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Ma boutique')),
      body: switch (mine) {
        AsyncValue(value: final s?) => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () async {
            ref
              ..invalidate(myShopProductsProvider)
              ..invalidate(sellerOrdersProvider)
              ..invalidate(sellerStatsProvider)
              ..invalidate(sellerMoneyProvider);
            await ref.refresh(myShopProvider.future).then((_) {}, onError: (_) {});
          },
          child: _Body(shop: s),
        ),
        AsyncError(:final error) => MmErrorState(
          message: error is CatalogFailure ? error.message : 'Chargement impossible.',
          onRetry: () => ref.invalidate(myShopProvider),
        ),
        AsyncData() => MmEmptyState(
          icon: Icons.storefront_outlined,
          title: 'Vous n’avez pas encore de boutique',
          message: 'Ouvrez-la en quelques minutes, c’est gratuit.',
          actionLabel: 'Ouvrir ma boutique',
          onAction: () => context.pushReplacement(ShopFormPage.route),
        ),
        _ => const MmListSkeleton(rows: 5),
      },
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.shop});

  final MyShop shop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final products = ref.watch(myShopProductsProvider(_all)).value;
    final info = ref.watch(marketplaceInfoProvider).value ?? const MarketplaceInfo();
    final withdrawn = products?.count('withdrawn') ?? 0;
    final low = products?.count('low_stock') ?? 0;
    final published = (products?.count('published') ?? 0) > 0;
    final orders = ref.watch(sellerOrdersProvider).value ?? const SellerOrders();
    final money = ref.watch(sellerMoneyProvider).value;
    final toConfirm = orders.count(SellerTab.toConfirm);
    final toPrepare = orders.count(SellerTab.toPrepare);
    final toDeliver = orders.count(SellerTab.toDeliver);
    final back = ref.watch(shopReturnsProvider).value;
    final returns = back?.count('to_answer') ?? 0;
    final returnTotal = back == null ? 0 : back.count('to_answer') + back.count('open') + back.count('done');
    const gap = SizedBox(height: MmSpace.s4);
    void openProducts(String filter) => context.push(MyProductsPage.routeFor(filter));
    Future<void> openOrders(SellerTab tab) async {
      await context.push(SellerOrdersPage.routeFor(tab));
      ref.invalidate(sellerOrdersProvider);
    }

    Future<void> openReturns() async {
      await context.push(SellerReturnsPage.route);
      ref.invalidate(shopReturnsProvider);
    }

    final steps = [
      (tab: SellerTab.toConfirm, count: toConfirm, icon: Icons.inventory_2_outlined, tone: MmTone.wait),
      (tab: SellerTab.toPrepare, count: toPrepare, icon: Icons.inventory_outlined, tone: MmTone.info),
      (tab: SellerTab.toDeliver, count: toDeliver, icon: Icons.local_shipping_outlined, tone: MmTone.info),
    ];
    final todo = [
      if (returns > 0)
        _Todo(
          key: const ValueKey('todo-returns'),
          count: returns,
          label: returns > 1 ? 'Retours à répondre' : 'Retour à répondre',
          icon: Icons.assignment_return_outlined,
          color: const Color(0xFFB91C1C),
          onTap: openReturns,
        ),
      if (withdrawn > 0)
        _Todo(
          count: withdrawn,
          label: withdrawn > 1 ? 'Articles retirés par BurkiBuy' : 'Article retiré par BurkiBuy',
          icon: Icons.warning_amber_rounded,
          color: const Color(0xFFB91C1C),
          onTap: () => openProducts('withdrawn'),
        ),
      if (low > 0) _Todo(count: low, label: 'Stock bas', icon: Icons.schedule, onTap: () => openProducts('low_stock')),
    ];

    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        _Header(shop: shop),
        if (shop.debtBlocked) ...[gap, _Blocked(shop: shop, money: money)],
        if (shop.suspended && !shop.debtBlocked) ...[
          gap,
          MmBanner(
            kind: MmBannerKind.error,
            title: 'Votre boutique est suspendue',
            message:
                'Motif : ${shop.suspendedReason ?? 'non précisé'}. Vos articles ne sont plus visibles des clients.',
          ),
          const SizedBox(height: MmSpace.s2),
          OutlinedButton(
            onPressed: () =>
                writeToBurkiBuy(context, ref, 'Bonjour BurkiBuy, ma boutique « ${shop.name} » est suspendue.'),
            child: const Text('Écrire à BurkiBuy'),
          ),
        ],
        if (!published || !shop.verified) ...[
          gap,
          MmTile(
            title: 'Bien démarrer',
            icon: Icons.check,
            children: [
              _Step(done: true, title: 'Boutique ouverte', detail: mmDateTime(shop.createdAt)),
              _Step(
                done: published,
                title: 'Premier article publié',
                detail: 'En vente dès la publication',
                action: published || products == null || shop.suspended ? null : ('Ajouter', () => openProducts('all')),
              ),
              _Step(
                done: shop.verified,
                title: 'Boutique vérifiée',
                detail: switch (shop.badgeStatus) {
                  'pending' => 'Documents en cours de contrôle',
                  'rejected' => 'Refusée : ${shop.badgeReason ?? 'envoyez de nouveaux documents'}',
                  _ => 'Vérification facultative',
                },
                action: shop.verified || shop.badgeStatus == 'pending' || !info.badgeEnabled || shop.suspended
                    ? null
                    : (shop.badgeStatus == 'rejected' ? 'Refaire' : 'Demander', () => context.push(BadgePage.route)),
              ),
            ],
          ),
        ],
        gap,
        const MoneyTitle('À traiter'),
        const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              for (final t in steps)
                Expanded(
                  child: _StepCount(
                    key: ValueKey('todo-${t.tab.db}'),
                    count: t.count,
                    label: t.tab.label,
                    icon: t.icon,
                    tone: t.tone,
                    onTap: () => openOrders(t.tab),
                  ),
                ),
            ],
          ),
        ),
        if (toConfirm > 0 && orders.oldestAt != null) ...[
          const SizedBox(height: 8),
          Text(
            '${toConfirm > 1 ? 'La plus ancienne attend' : 'Elle attend'} depuis ${waitingFor(orders.oldestAt!)}.',
            style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
          ),
        ],
        for (var i = 0; i < todo.length; i += 2) ...[
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [for (final t in todo.skip(i).take(2)) Expanded(child: t)],
            ),
          ),
        ],
        gap,
        const _Figures(),
        gap,
        MmTile(
          padding: const EdgeInsets.symmetric(vertical: 4),
          children: [
            Column(
              children: [
                _Link(
                  key: const ValueKey('my-orders'),
                  icon: Icons.inventory_2_outlined,
                  label: 'Commandes',
                  badge: toConfirm,
                  value: orders.total == 0 ? null : '${orders.total}',
                  onTap: () => openOrders(SellerTab.all),
                ),
                const Divider(height: 1, indent: 14, endIndent: 14, color: MmColors.border),
                _Link(
                  key: const ValueKey('my-returns'),
                  icon: Icons.assignment_return_outlined,
                  label: 'Retours',
                  badge: returns,
                  value: returnTotal == 0 ? null : '$returnTotal',
                  onTap: openReturns,
                ),
                const Divider(height: 1, indent: 14, endIndent: 14, color: MmColors.border),
                _Link(
                  key: const ValueKey('my-money'),
                  icon: Icons.account_balance_wallet_outlined,
                  label: 'Mon argent',
                  value: money == null ? null : mmF(money.debtFcfa > 0 ? -money.debtFcfa : money.availableFcfa),
                  onTap: () async {
                    await context.push(SellerMoneyPage.route);
                    ref.invalidate(sellerMoneyProvider);
                  },
                ),
                const Divider(height: 1, indent: 14, endIndent: 14, color: MmColors.border),
                _Link(
                  key: const ValueKey('my-products'),
                  icon: Icons.shopping_bag_outlined,
                  label: 'Mes articles',
                  value: products == null ? null : '${products.count('all')}',
                  onTap: () => openProducts('all'),
                ),
                const Divider(height: 1, indent: 14, endIndent: 14, color: MmColors.border),
                _Link(
                  key: const ValueKey('shop-settings'),
                  icon: Icons.settings_outlined,
                  label: 'Réglages de la boutique',
                  onTap: () => context.push(ShopSettingsPage.route),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.done, required this.title, required this.detail, this.action});

  final bool done;
  final String title;
  final String detail;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: done ? MmColors.primary : Colors.transparent,
          shape: BoxShape.circle,
          border: Border.all(color: done ? MmColors.primary : MmColors.disabled, width: 2),
        ),
        child: done ? const Icon(Icons.check, size: 16, color: MmColors.onPrimary, semanticLabel: 'Fait') : null,
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(detail, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
          ],
        ),
      ),
      if (action case (final label, final onTap)?)
        OutlinedButton(
          key: ValueKey('step-$title'),
          style: OutlinedButton.styleFrom(
            foregroundColor: MmColors.primary,
            side: const BorderSide(color: MmColors.primary),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
          ),
          onPressed: onTap,
          child: Text(label),
        ),
    ],
  );
}

class _Todo extends StatelessWidget {
  const _Todo({
    super.key,
    required this.count,
    required this.label,
    required this.icon,
    required this.onTap,
    this.color = MmColors.ink,
  });

  final int count;
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: MmColors.tile,
    borderRadius: BorderRadius.circular(MmRadius.lg),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$count',
                    style: TextStyle(
                      fontFamily: MmFonts.heading,
                      fontWeight: FontWeight.w700,
                      fontSize: 22,
                      color: color,
                    ),
                  ),
                  Text(label, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                ],
              ),
            ),
            Icon(icon, color: color),
          ],
        ),
      ),
    ),
  );
}

class _Link extends StatelessWidget {
  const _Link({super.key, required this.icon, required this.label, required this.onTap, this.value, this.badge = 0});

  /// Nombre à traiter, en jaune.
  final int badge;

  final IconData icon;
  final String label;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: MmColors.ink),
    title: Text(label),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (badge > 0) ...[MarketCount(badge), const SizedBox(width: 8)],
        if (value != null) Text(value!, style: const TextStyle(color: MmColors.inkMuted)),
        const Icon(Icons.chevron_right, color: MmColors.inkMuted),
      ],
    ),
    onTap: onTap,
  );
}

/// En-tête vert foncé : logo, nom, état, aperçu client (maquette V2-A-MaBoutique).
class _Header extends StatelessWidget {
  const _Header({required this.shop});

  final MyShop shop;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: mmConsoleDark, borderRadius: BorderRadius.circular(MmRadius.tile)),
    child: Row(
      children: [
        ShopLogo(name: shop.name, path: shop.logoPath, size: 46),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                shop.name,
                style: const TextStyle(
                  fontFamily: MmFonts.heading,
                  fontWeight: FontWeight.w700,
                  fontSize: 17,
                  color: Colors.white,
                ),
              ),
              Text('${shop.type.label}, ${shop.city}', style: const TextStyle(fontSize: 13, color: Colors.white)),
              const SizedBox(height: 6),
              MmStatusPill(
                label: shop.debtBlocked ? 'Bloquée' : (shop.suspended ? 'Suspendue' : 'Ouverte'),
                kind: shop.suspended ? MmPillKind.bad : MmPillKind.ok,
                icon: shop.suspended ? Icons.block : Icons.check,
              ),
            ],
          ),
        ),
        if (!shop.suspended) ...[
          const SizedBox(width: 8),
          IconButton.outlined(
            key: const ValueKey('see-as-client'),
            tooltip: 'Voir comme un client',
            style: IconButton.styleFrom(
              foregroundColor: Colors.white,
              fixedSize: const Size.square(46),
              side: const BorderSide(color: Colors.white54),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
            ),
            onPressed: () => context.push(PublicShopPage.routeFor(shop.id)),
            icon: const Icon(Icons.visibility_outlined, size: 22),
          ),
        ],
      ],
    ),
  );
}

/// Une étape à traiter : nombre et libellé.
class _StepCount extends StatelessWidget {
  const _StepCount({
    super.key,
    required this.count,
    required this.label,
    required this.icon,
    required this.tone,
    required this.onTap,
  });

  final int count;
  final String label;
  final IconData icon;
  final MmTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: MmColors.tile,
    borderRadius: BorderRadius.circular(MmRadius.lg),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Row(
              spacing: 8,
              children: [
                MmToneIcon(icon, tone: count > 0 ? tone : MmTone.mute, size: 28),
                Text(
                  '$count',
                  style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w700, fontSize: 19),
                ),
              ],
            ),
            Text(label, style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
    ),
  );
}

/// « Mes chiffres » : ventes, commandes, gain, articles vendus et note, avant les boutons (demande du 30/12/2026).
class _Figures extends ConsumerWidget {
  const _Figures();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(sellerStatsPeriodProvider);
    final stats = ref.watch(sellerStatsProvider(period));
    final s = stats.value;
    String n(int v, String one, String many) => '$v ${v > 1 ? many : one}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        const MoneyTitle('Mes chiffres'),
        const StatsPeriodChips(),
        if (s != null) ...[
          SalesHero(stats: s),
          for (final pair in [
            [
              _Figure(
                icon: MmIcons.orders,
                tone: MmTone.info,
                label: 'Commandes',
                value: '${s.orders}',
                note: '${n(s.done, 'terminée', 'terminées')}, ${s.open} en cours',
              ),
              _Figure(
                icon: MmIcons.cashedPlatform,
                tone: MmTone.ok,
                label: 'Vous gagnez',
                value: mmF(s.earningsFcfa),
                note: 'Commission déduite',
              ),
            ],
            [
              _Figure(
                icon: MmIcons.sales,
                tone: MmTone.ok,
                label: 'Articles vendus',
                value: '${s.pieces}',
                note: 'Panier moyen ${mmF(s.basketFcfa)}',
              ),
              _Figure(
                icon: Icons.star_outline_rounded,
                tone: MmTone.wait,
                label: 'Note',
                value: s.rating == null ? '—' : '${s.rating!.toStringAsFixed(1).replaceAll('.', ',')} / 5',
                note: s.reviews == 0 ? 'Aucun avis' : '${s.reviews} avis',
              ),
            ],
          ])
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [for (final f in pair) Expanded(child: f)],
              ),
            ),
          OutlinedButton.icon(
            key: const ValueKey('all-stats'),
            style: OutlinedButton.styleFrom(
              foregroundColor: MmColors.primary,
              backgroundColor: MmColors.tile,
              side: const BorderSide(color: MmColors.primary),
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.lg)),
            ),
            onPressed: () => context.push(SellerStatsPage.route),
            icon: const Icon(Icons.bar_chart_rounded),
            label: const Text('Toutes mes statistiques'),
          ),
        ] else if (stats.hasError)
          MmErrorState(
            message: mmErrorMessage(stats.error!, 'Chiffres indisponibles.'),
            offline: mmIsOffline(stats.error!),
            onRetry: () => ref.invalidate(sellerStatsProvider(period)),
          )
        else
          const MmListSkeleton(rows: 3, thumbnail: false, padding: EdgeInsets.zero),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.icon, required this.tone, required this.label, required this.value, required this.note});

  final IconData icon;
  final MmTone tone;
  final String label;
  final String value;
  final String note;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(MmRadius.lg),
      border: Border.all(color: MmColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Row(
          spacing: 8,
          children: [
            MmToneIcon(icon, tone: tone, size: 28),
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 20, fontWeight: FontWeight.w700),
          ),
        ),
        Text(note, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
      ],
    ),
  );
}

/// Boutique bloquée par la somme due (maquette V3-M-BoutiqueBloquee).
class _Blocked extends StatelessWidget {
  const _Blocked({required this.shop, required this.money});

  final MyShop shop;
  final SellerMoney? money;

  @override
  Widget build(BuildContext context) {
    final m = money;
    return Column(
      key: const ValueKey('debt-blocked'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: MmColors.tile,
            borderRadius: BorderRadius.circular(MmRadius.tile),
            border: Border.all(color: const Color(0xFFFCA5A5), width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                m == null || m.debtFcfa == 0 ? 'Boutique bloquée' : 'Réglez ${mmF(m.debtFcfa)} pour rouvrir',
                style: TextStyle(
                  fontFamily: MmFonts.heading,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: MmPillKind.bad.foreground,
                ),
              ),
              const Text(
                'Vos articles sont cachés et vous ne recevez plus de commandes. Terminez celles en cours normalement.',
              ),
              if (m != null) ...[
                AmountLine('Somme due', m.debtFcfa),
                if (m.debtLimitFcfa > 0) AmountLine('Limite', m.debtLimitFcfa),
              ],
            ],
          ),
        ),
        if (m != null && m.debtFcfa > 0) ...[
          SettleTile(money: m, shopId: shop.id),
          ShopNote(
            icon: Icons.check,
            text: m.autoReopen
                ? 'Votre boutique rouvre toute seule dès que BurkiBuy a vérifié le paiement.'
                : 'BurkiBuy rouvre votre boutique après avoir vérifié le paiement.',
          ),
        ],
      ],
    );
  }
}
