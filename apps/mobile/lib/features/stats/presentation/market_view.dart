import '../../admin/presentation/peek.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/tokens.g.dart';
import '../../shops/admin/admin_shops_pages.dart';
import '../../shops/admin/shop_sheet.dart';
import '../data/market_stats.dart';
import '../data/profit.dart';
import '../data/stats.dart';

const _yellow = Color(0xFFFFE15A);

/// Statistiques › Place de marché (lot C4, maquette C4-A-PlaceDeMarche validée le 29/12/2026).
class MarketView extends StatelessWidget {
  const MarketView({super.key, required this.m});

  final MarketStats m;

  @override
  Widget build(BuildContext context) {
    final q = m.quality;
    final placed = m.payFirst + m.onDelivery;
    final first = sharePct(m.payFirst, placed);
    String pctOr(int? v) => v == null ? '—' : '$v %';
    final cancelled = sharePct(q.cancelledBySellers, q.released);
    final receipts = sharePct(q.receiptsConfirmed, q.handed);
    final proofs = sharePct(q.proofsWithinHour, q.proofs);
    final payouts = sharePct(q.payoutsOnTime, q.payouts);
    final money = m.money;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTile(
          key: const ValueKey('market-sales'),
          icon: MmIcons.sales,
          tone: MmTone.ok,
          title: 'Ventes',
          children: [
            _Grid([
              _Figure(
                hero: true,
                icon: MmIcons.sales,
                label: 'Toutes les boutiques',
                value: fcfaOr(m.sales),
                sub: '${m.orders} commande${m.orders > 1 ? 's' : ''}',
              ),
              if (m.commission != null)
                _Figure(
                  icon: MmIcons.cashedPlatform,
                  label: 'Commission',
                  value: fcfaOr(m.commission),
                  sub: m.ratePct == null ? 'Aucune vente de vendeur' : 'Taux moyen ${rate1(m.ratePct!)}',
                ),
              _Figure(
                icon: MmIcons.shops,
                tone: MmTone.mute,
                label: 'Boutique BurkiBuy',
                value: fcfaOr(m.platformSales),
                sub: m.platformShare == null ? 'Aucune vente' : '${m.platformShare} % des ventes',
              ),
            ]),
          ],
        ),
        if (money != null)
          SheetTile(
            key: const ValueKey('market-money'),
            icon: MmIcons.cashedPlatform,
            tone: MmTone.ok,
            title: 'Argent',
            children: [
              _Grid([
                _Figure(
                  icon: MmIcons.cashedPlatform,
                  label: 'Par BurkiBuy',
                  value: fcfaOr(money.cashedPlatform),
                  sub: 'Encaissé',
                ),
                _Figure(
                  icon: MmIcons.cashedSellers,
                  label: 'Par les vendeurs',
                  value: fcfaOr(money.cashedSellers),
                  sub: 'Espèces',
                ),
                _Figure(
                  icon: MmIcons.forSellers,
                  tone: MmTone.wait,
                  label: 'Pour les vendeurs',
                  value: fcfaOr(money.forSellers),
                  sub: 'À envoyer',
                ),
                _Figure(
                  icon: Icons.lock_outline_rounded,
                  tone: MmTone.bad,
                  label: 'Dû',
                  value: fcfaOr(money.debt),
                  sub: money.debtors == 0
                      ? 'Aucune boutique'
                      : '${money.debtors} boutique${money.debtors > 1 ? 's' : ''}',
                ),
              ]),
            ],
          ),
        SheetTile(
          key: const ValueKey('market-shops'),
          icon: MmIcons.shops,
          tone: MmTone.ok,
          title: 'Boutiques',
          children: [
            _Grid([
              _Figure(icon: MmIcons.shops, label: 'Actives', value: '${m.activeShops}', sub: 'Une vente au moins'),
              _Figure(
                icon: Icons.add_rounded,
                tone: MmTone.info,
                label: 'Nouvelles',
                value: '${m.newShops}',
                sub: 'Sur la période',
              ),
              if (m.suspendedShops > 0)
                _Figure(
                  icon: Icons.lock_outline_rounded,
                  tone: MmTone.bad,
                  label: 'Suspendues',
                  value: '${m.suspendedShops}',
                  sub: 'Aujourd’hui',
                ),
            ]),
            if (m.top.isNotEmpty) ...[
              const _Sub(Icons.emoji_events_outlined, 'Les 5 meilleures', MmTone.ok),
              for (final x in m.top)
                _Row(
                  key: ValueKey('market-top-${x.id}'),
                  shopId: x.id,
                  title: x.name,
                  sub: [?x.city, '${x.orders} commande${x.orders > 1 ? 's' : ''}'].join(' · '),
                  trailing: x.sales == null
                      ? null
                      : Text(fcfaOr(x.sales), style: const TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => context.push(AdminShopPage.routeFor(x.id)),
                ),
            ],
            const _Sub(Icons.warning_amber_rounded, 'À surveiller', MmTone.bad),
            if (m.watch.isEmpty)
              const Text('Aucune boutique à surveiller.', style: TextStyle(color: MmColors.inkMuted))
            else
              for (final x in m.watch)
                _Row(
                  key: ValueKey('market-watch-${x.id}'),
                  shopId: x.id,
                  title: x.name,
                  sub: x.line,
                  trailing: switch (x.reason) {
                    WatchReason.cancelled => const MmTonePill('Annulations', tone: MmTone.bad),
                    WatchReason.late => const MmTonePill('Retards', tone: MmTone.wait),
                    WatchReason.reports => const MmTonePill('Signalements', tone: MmTone.bad),
                  },
                  onTap: () => context.push(AdminShopPage.routeFor(x.id)),
                ),
          ],
        ),
        SheetTile(
          key: const ValueKey('market-quality'),
          icon: Icons.check_rounded,
          tone: MmTone.info,
          title: 'Qualité du service',
          children: [
            _Rate(
              label: 'Délai moyen de confirmation',
              value: q.confirmMinutes == null ? '—' : durationLabel(q.confirmMinutes!),
              share: q.confirmMinutes == null ? 0 : (q.confirmMinutes! / 240).clamp(0, 1).toDouble(),
              tone: MmTone.info,
              sub: 'Réponse du vendeur',
            ),
            _Rate(
              label: 'Annulées par les vendeurs',
              value: pctOr(cancelled),
              share: (cancelled ?? 0) / 100,
              tone: MmTone.bad,
              sub: '${q.cancelledBySellers} sur ${q.released}, faute de réponse comprise',
            ),
            _Rate(
              label: 'Réceptions confirmées',
              value: pctOr(receipts),
              share: (receipts ?? 0) / 100,
              tone: MmTone.ok,
              sub: '« J’ai bien reçu » · ${q.receiptsConfirmed} sur ${q.handed}',
            ),
            _Rate(
              label: 'Captures validées en moins d’1 h',
              value: pctOr(proofs),
              share: (proofs ?? 0) / 100,
              tone: MmTone.ok,
              sub: '${q.proofs} capture${q.proofs > 1 ? 's' : ''} vérifiée${q.proofs > 1 ? 's' : ''}',
            ),
            _Rate(
              label: 'Retraits envoyés dans le délai',
              value: pctOr(payouts),
              share: (payouts ?? 0) / 100,
              tone: MmTone.ok,
              sub: q.payouts == 0
                  ? 'Aucun retrait envoyé (délai ${q.payoutHours} h)'
                  : '${q.payoutsOnTime} sur ${q.payouts}, délai ${q.payoutHours} h',
            ),
          ],
        ),
        SheetTile(
          key: const ValueKey('market-payment'),
          icon: MmIcons.cashedSellers,
          tone: MmTone.ok,
          title: 'Paiement',
          children: [
            if (first == null)
              const Text('Aucune commande sur la période.', style: TextStyle(color: MmColors.inkMuted))
            else ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  height: 22,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (first > 0)
                        Expanded(
                          flex: first,
                          child: const ColoredBox(color: MmColors.primary),
                        ),
                      if (first < 100)
                        Expanded(
                          flex: 100 - first,
                          child: const ColoredBox(color: _yellow),
                        ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(child: Text('À la commande $first %', style: const TextStyle(fontSize: 12.5))),
                  Text('À la livraison ${100 - first} %', style: const TextStyle(fontSize: 12.5)),
                ],
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = (c.maxWidth - 8) / 2;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [for (final x in children) SizedBox(width: w, child: x)],
      );
    },
  );
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.icon,
    required this.label,
    required this.value,
    required this.sub,
    this.tone = MmTone.ok,
    this.hero = false,
  });

  final IconData icon;
  final MmTone tone;
  final String label;
  final String value;
  final String sub;
  final bool hero;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: hero ? MmColors.primary : MmColors.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: hero ? MmColors.primary : MmColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Row(
          spacing: 6,
          children: [
            Icon(icon, size: 16, color: hero ? _yellow : tone.foreground),
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: hero ? Colors.white : MmColors.ink,
                ),
              ),
            ),
          ],
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontFamily: MmFonts.heading,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: hero ? _yellow : MmColors.ink,
            ),
          ),
        ),
        Text(
          sub,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: hero ? Colors.white : MmColors.inkMuted),
        ),
      ],
    ),
  );
}

class _Sub extends StatelessWidget {
  const _Sub(this.icon, this.label, this.tone);

  final IconData icon;
  final String label;
  final MmTone tone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      spacing: 8,
      children: [
        Icon(icon, size: 18, color: tone.foreground),
        Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({super.key, required this.shopId, required this.title, required this.sub, this.trailing, this.onTap});

  final String shopId;

  final String title;
  final String sub;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: MmColors.border)),
      ),
      child: PeekScope(
        child: Row(
          spacing: 10,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PeekName(
                    title,
                    type: PeekType.shop,
                    id: shopId,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(sub, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    ),
  );
}

class _Rate extends StatelessWidget {
  const _Rate({required this.label, required this.value, required this.share, required this.tone, required this.sub});

  final String label;
  final String value;
  final double share;
  final MmTone tone;
  final String sub;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
            ),
            Text(
              value,
              style: TextStyle(fontWeight: FontWeight.w700, color: tone.foreground),
            ),
          ],
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: share.clamp(0, 1),
            minHeight: 6,
            color: tone == MmTone.ok ? MmColors.primary : tone.foreground,
            backgroundColor: MmTone.mute.background,
          ),
        ),
        Text(sub, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
      ],
    ),
  );
}

/// Statistiques › Gain de BurkiBuy (maquette C4-A-Gain validée le 29/12/2026) : commission + marge de la boutique
/// BurkiBuy − dépenses, frais de livraison non comptés.
class GainCard extends StatelessWidget {
  const GainCard({super.key, required this.pr});

  final Profit pr;

  @override
  Widget build(BuildContext context) {
    final c = pr.current;
    final p = pr.previous;
    final t = p.profit > 0 ? trend(c.profit, p.profit) : null;
    Widget line(String label, String sub, int value, {bool minus = false}) => Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: MmColors.border)),
      ),
      child: Row(
        spacing: 10,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(sub, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
              ],
            ),
          ),
          Text(
            minus || value < 0 ? '− ${fcfaOr(value.abs())}' : '+ ${fcfaOr(value)}',
            style: TextStyle(fontWeight: FontWeight.w700, color: minus ? MmTone.bad.foreground : MmColors.ink),
          ),
        ],
      ),
    );
    return Container(
      key: const ValueKey('profit-card'),
      margin: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Gain de BurkiBuy',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    c.profit < 0 ? '− ${fcfaOr(-c.profit)}' : fcfaOr(c.profit),
                    style: const TextStyle(
                      fontFamily: MmFonts.heading,
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: _yellow,
                    ),
                  ),
                ),
                Text(
                  t == null ? 'Pas de comparaison' : '${t.text} sur la période d’avant',
                  style: const TextStyle(fontSize: 12.5, color: Colors.white),
                ),
              ],
            ),
          ),
          line('Commission', 'Sur ${fcfaOr(c.sellerSales)} de ventes des vendeurs', c.commission),
          line('Marge boutique BurkiBuy', '${fcfaOr(c.knownSales)} − ${fcfaOr(c.cost)}', c.grossMargin),
          line('Dépenses', '${c.expensesCount} dépense${c.expensesCount > 1 ? 's' : ''}', c.expenses, minus: true),
          const SizedBox(height: 8),
          const Text(
            'Seule la commission compte sur les ventes des vendeurs. Frais de livraison non comptés.',
            style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
          ),
        ],
      ),
    );
  }
}
