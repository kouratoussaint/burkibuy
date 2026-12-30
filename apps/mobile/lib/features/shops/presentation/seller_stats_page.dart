import '../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../orders/presentation/order_parts.dart' show mmF;
import '../admin/market_widgets.dart' show MarketChip, MarketThumb;
import '../admin/shop_sheet.dart' show SheetTile;
import '../seller_stats.dart';
import 'my_products_page.dart';

/// « Mes statistiques » (maquette V2-A-Statistiques, validée le 30/12/2026).
class SellerStatsPage extends ConsumerWidget {
  const SellerStatsPage({super.key});

  static const route = '/ma-boutique/statistiques';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(sellerStatsPeriodProvider);
    final stats = ref.watch(sellerStatsProvider(period));
    final s = stats.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Mes statistiques')),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.refresh(sellerStatsProvider(period).future).then((_) {}, onError: (_) {}),
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            for (final (i, w) in [
              const StatsPeriodChips(),
              if (s != null)
                ..._content(context, s)
              else if (stats.hasError)
                MmErrorState(
                  message: mmErrorMessage(stats.error!, 'Chargement impossible.'),
                  offline: mmIsOffline(stats.error!),
                  onRetry: () => ref.invalidate(sellerStatsProvider(period)),
                )
              else
                const MmListSkeleton(rows: 4, thumbnail: false, padding: EdgeInsets.zero),
            ].indexed) ...[if (i > 0) const SizedBox(height: 14), w],
          ],
        ),
      ),
    );
  }

  static List<Widget> _content(BuildContext context, SellerStats s) {
    final best = s.top.isEmpty ? 1 : s.top.first.salesFcfa;
    final all = s.orders + s.cancelled;
    String articles(int n) => '$n article${n > 1 ? 's' : ''}';
    void products(String filter) => context.push(MyProductsPage.routeFor(filter));
    return [
      SalesHero(stats: s),
      SheetTile(
        icon: MmIcons.orders,
        tone: MmTone.info,
        title: 'Commandes',
        trailing: Text('${s.orders}', style: _strong),
        children: [
          _Row('Terminées', '${s.done}'),
          _Row('En cours', '${s.open}'),
          _Row('Annulées', '${s.cancelled}'),
          const Divider(height: 1, color: MmColors.border),
          _Row(
            'Clients',
            '${s.customers}',
            note: s.returningCustomers == 0
                ? null
                : 'dont ${s.returningCustomers} déjà venu${s.returningCustomers > 1 ? 's' : ''}',
          ),
        ],
      ),
      if (s.top.isNotEmpty)
        SheetTile(
          icon: Icons.emoji_events_outlined,
          tone: MmTone.ok,
          title: 'Meilleurs articles',
          children: [
            for (final t in s.top)
              PeekScope(
                child: Row(
                  spacing: 10,
                  children: [
                    MarketThumb(path: t.thumb, size: 40),
                    Expanded(
                      child: StatsBar(
                        label: t.name,
                        productId: t.id,
                        value: mmF(t.salesFcfa),
                        note: '${t.pieces} vendu${t.pieces > 1 ? 's' : ''}',
                        part: best == 0 ? 0 : t.salesFcfa / best,
                        valueColor: MmColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      SheetTile(
        icon: Icons.check_rounded,
        tone: MmTone.info,
        title: 'Qualité de service',
        children: [
          StatsBar(
            label: 'Délai de confirmation',
            value: s.confirmMinutes == null ? '—' : statsDuration(s.confirmMinutes!),
            note: s.confirmMinutes == null ? 'Aucune commande confirmée' : 'Moyenne de vos réponses',
            tone: MmTone.info,
          ),
          StatsBar(
            label: 'Commandes annulées',
            value: '${SellerStats.share(s.cancelledByShop, all)} %',
            note: 'Par vous ou faute de réponse',
            part: all == 0 ? 0 : s.cancelledByShop / all,
            tone: s.cancelledByShop > 0 ? MmTone.bad : MmTone.ok,
          ),
          StatsBar(
            label: 'Retours',
            value: '${SellerStats.share(s.returns, s.orders)} %',
            note: '${s.returns} commande${s.returns > 1 ? 's' : ''} sur ${s.orders}',
            part: s.orders == 0 ? 0 : s.returns / s.orders,
            tone: s.returns > 0 ? MmTone.wait : MmTone.ok,
          ),
          StatsBar(
            label: 'Réceptions confirmées',
            value: s.handed == 0 ? '—' : '${SellerStats.share(s.receipts, s.handed)} %',
            note: s.handed == 0 ? 'Aucune commande remise' : '« J’ai bien reçu » : ${s.receipts} sur ${s.handed}',
            part: s.handed == 0 ? 0 : s.receipts / s.handed,
          ),
        ],
      ),
      if (s.cities.isNotEmpty)
        SheetTile(
          icon: Icons.location_on_outlined,
          tone: MmTone.info,
          title: 'Villes des clients',
          children: [
            for (final c in s.cities)
              StatsBar(
                label: c.city,
                value: '${c.orders}',
                note: '${SellerStats.share(c.orders, s.orders)} % des commandes',
                part: s.orders == 0 ? 0 : c.orders / s.orders,
              ),
          ],
        ),
      SheetTile(
        icon: MmIcons.lowStock,
        tone: MmTone.wait,
        title: 'Articles à surveiller',
        children: [
          Column(
            children: [
              _Watch(
                icon: Icons.error_outline,
                label: 'En rupture de stock',
                value: articles(s.outOfStock),
                onTap: () => products('low_stock'),
              ),
              const Divider(height: 1, color: MmColors.border),
              _Watch(
                icon: Icons.schedule,
                label: 'Stock bas',
                value: articles(s.lowStock),
                onTap: () => products('low_stock'),
              ),
              const Divider(height: 1, color: MmColors.border),
              _Watch(
                icon: Icons.shopping_bag_outlined,
                label: 'Sans vente sur la période',
                value: articles(s.unsold.length),
                onTap: s.unsold.isEmpty ? null : () => _unsold(context, s.unsold),
              ),
            ],
          ),
        ],
      ),
    ];
  }

  static Future<void> _unsold(BuildContext context, List<String> names) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: MmColors.tile,
    builder: (_) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .7),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            const Text('Sans vente sur la période', style: _strong),
            for (final n in names) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(n)),
          ],
        ),
      ),
    ),
  );
}

const _strong = TextStyle(fontFamily: MmFonts.heading, fontSize: 16, fontWeight: FontWeight.w700);

class StatsPeriodChips extends ConsumerWidget {
  const StatsPeriodChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(sellerStatsPeriodProvider);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          for (final p in StatsPeriod.values)
            MarketChip(
              key: ValueKey('period-${p.name}'),
              label: p.label,
              selected: p == period,
              onSelected: () => ref.read(sellerStatsPeriodProvider.notifier).set(p),
            ),
        ],
      ),
    );
  }
}

/// Ventes de la période : total en jaune, évolution, une barre par jour, semaine ou mois.
class SalesHero extends StatelessWidget {
  const SalesHero({super.key, required this.stats});

  final SellerStats stats;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final max = s.series.fold<int>(0, (m, x) => x.salesFcfa > m ? x.salesFcfa : m);
    final dense = s.series.length > 7;
    final t = s.trend;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.tile)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Ventes',
                  style: TextStyle(fontWeight: FontWeight.w600, color: MmColors.onPrimary),
                ),
              ),
              if (t != null)
                MmStatusPill(
                  key: const ValueKey('sales-trend'),
                  label:
                      '${t > 0
                          ? '+'
                          : t < 0
                          ? '−'
                          : ''}${t.abs()} %',
                  kind: t < 0 ? MmPillKind.warn : MmPillKind.ok,
                  icon: t < 0 ? Icons.trending_down : Icons.trending_up,
                ),
            ],
          ),
          Text(
            mmF(s.salesFcfa),
            key: const ValueKey('sales-total'),
            style: const TextStyle(
              fontFamily: MmFonts.heading,
              fontSize: 30,
              height: 1.25,
              fontWeight: FontWeight.w700,
              color: MmColors.highlight,
            ),
          ),
          const Text(
            'Articles seulement, livraison non comptée',
            style: TextStyle(fontSize: 13, color: MmColors.onPrimary),
          ),
          if (max > 0) ...[
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: dense ? 4 : 10,
              children: [
                for (final x in s.series)
                  Expanded(
                    child: Semantics(
                      label: '${statsBarLabel(s.step, x.from, x.to)} : ${mmF(x.salesFcfa)}',
                      excludeSemantics: true,
                      child: Column(
                        children: [
                          _fit(x.salesFcfa == 0 ? '' : shortAmount(x.salesFcfa), dense ? 10 : 12, FontWeight.w600),
                          const SizedBox(height: 4),
                          Container(
                            height: x.salesFcfa == 0 ? 2 : 6 + 58 * x.salesFcfa / max,
                            decoration: BoxDecoration(
                              color: x.salesFcfa == 0 ? Colors.white38 : MmColors.highlight,
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                            ),
                          ),
                          const SizedBox(height: 5),
                          _fit(statsBarLabel(s.step, x.from, x.to), dense ? 10 : 12, FontWeight.w400),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static Widget _fit(String text, double size, FontWeight weight) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(
      text,
      maxLines: 1,
      style: TextStyle(fontSize: size, fontWeight: weight, color: MmColors.onPrimary),
    ),
  );
}

/// Libellé, valeur et barre de proportion.
class StatsBar extends StatelessWidget {
  const StatsBar({
    super.key,
    required this.label,
    required this.value,
    required this.note,
    this.part,
    this.tone = MmTone.ok,
    this.valueColor,
    this.productId,
  });

  /// Donné : le libellé ouvre l'aperçu de l'article.
  final String? productId;

  final String label;
  final String value;
  final String note;

  /// De 0 à 1 ; vide : pas de barre.
  final double? part;
  final MmTone tone;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        spacing: 8,
        children: [
          Expanded(
            child: PeekName(label, type: PeekType.product, id: productId, side: PeekSide.shop),
          ),
          Text(
            value,
            style: TextStyle(fontWeight: FontWeight.w700, color: valueColor ?? tone.foreground),
          ),
        ],
      ),
      if (part != null) ...[
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: part!.clamp(0, 1).toDouble(),
            minHeight: 6,
            color: tone.foreground,
            backgroundColor: MmTone.mute.background,
          ),
        ),
        const SizedBox(height: 4),
      ],
      Text(note, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
    ],
  );
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.note});

  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            if (note != null) Text(note!, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
          ],
        ),
      ),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
    ],
  );
}

class _Watch extends StatelessWidget {
  const _Watch({required this.icon, required this.label, required this.value, required this.onTap});

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon, color: MmColors.ink),
    title: Text(label),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
        if (onTap != null) const Icon(Icons.chevron_right, color: MmColors.inkMuted),
      ],
    ),
    onTap: onTap,
  );
}
