import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/tokens.g.dart';
import '../../cart/data/cart_repository.dart';
import '../../catalog/presentation/shop/shop_providers.dart';
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/loyalty_repository.dart';

/// Une ligne du panier à laquelle la réduction peut s'appliquer (une unité d'une couleur · taille).
typedef RewardLine = ({String variantId, String productId, String name, String detail, int unitFcfa});

List<RewardLine> rewardLines(Cart cart) => [
  for (final item in cart.items)
    if (item.quote != null)
      for (final l in item.lines)
        (
          variantId: l.variantId,
          productId: item.productId,
          name: item.productName.isEmpty ? item.title : item.productName,
          detail: [l.colorName, l.size].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
          unitFcfa: item.quote!.variantUnits[l.variantId] ?? item.quote!.unitFcfa,
        ),
];

/// Réduction d'une récompense pour une unité à ce prix.
int rewardDiscount(LoyaltyConfig c, int unitFcfa, {int points = 0, int? tier}) {
  if (!c.valueMode) {
    final t = tier == null || tier < 1 || tier > c.tiers.length ? null : c.tiers[tier - 1];
    if (t == null) return 0;
    final d = (unitFcfa * t.pct / 100).floor();
    return t.cap == null ? d : (d < t.cap! ? d : t.cap!);
  }
  return points * c.pointValue;
}

/// Validation de la commande › « Utiliser mes points » (maquette FI-M-Validation validée le 17/12/2026).
class LoyaltyCheckoutTile extends ConsumerWidget {
  const LoyaltyCheckoutTile({
    super.key,
    required this.summary,
    required this.cart,
    required this.reward,
    required this.onChanged,
    this.promoActive = false,
  });

  final LoyaltySummary summary;
  final Cart cart;
  final LoyaltyReward? reward;
  final ValueChanged<LoyaltyReward?> onChanged;
  final bool promoActive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = summary.config;
    final lines = rewardLines(cart);
    if (!summary.enabled || summary.balance <= 0 || lines.isEmpty) return const SizedBox.shrink();
    final minNeeded = c.valueMode ? (c.minPoints < 1 ? 1 : c.minPoints) : (c.tiers.isEmpty ? 1 : c.tiers.first.points);
    final blocked = !summary.canSpend
        ? 'Créez votre compte pour utiliser vos ${summary.balance} points.'
        : promoActive && !c.withPromo
        ? 'Points indisponibles : non cumulables avec le code promo.'
        : summary.balance < minNeeded
        ? 'Vous avez ${summary.balance} points : utilisables à partir de $minNeeded.'
        : null;
    final on = reward != null && blocked == null;
    final catalog = ref.watch(shopCatalogProvider).value;
    final selected = on ? lines.where((l) => l.variantId == reward!.variantId).firstOrNull : null;

    LoyaltyReward pick(RewardLine l, {int? points, int? tier}) {
      if (c.valueMode) {
        final max = c.maxPointsFor(l.unitFcfa);
        var p = points ?? reward?.points ?? summary.balance;
        if (p > summary.balance) p = summary.balance;
        if (p > max) p = max;
        if (p < minNeeded) p = minNeeded;
        return (variantId: l.variantId, points: p, tier: null, discountFcfa: rewardDiscount(c, l.unitFcfa, points: p));
      }
      var t = tier ?? reward?.tier;
      if (t == null || t < 1 || t > c.tiers.length || c.tiers[t - 1].points > summary.balance) {
        t = null;
        for (var i = c.tiers.length; i >= 1; i--) {
          if (c.tiers[i - 1].points <= summary.balance) {
            t = i;
            break;
          }
        }
      }
      final tp = t == null ? 0 : c.tiers[t - 1].points;
      return (variantId: l.variantId, points: tp, tier: t, discountFcfa: rewardDiscount(c, l.unitFcfa, tier: t));
    }

    void toggle(bool v) {
      if (!v) return onChanged(null);
      final best = lines.reduce((a, b) => b.unitFcfa > a.unitFcfa ? b : a);
      final r = pick(best, points: summary.balance);
      // Valeur fixe : il faut au moins le minimum de points sur l'article.
      if (c.valueMode && c.maxPointsFor(best.unitFcfa) < minNeeded) return;
      onChanged(r);
    }

    return Container(
      key: const ValueKey('loyalty-tile'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(MmRadius.tile),
        border: Border.all(color: on ? MmColors.primary : MmColors.border, width: on ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.card_giftcard, size: 20),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('Utiliser mes points', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              ),
              Switch(
                key: const ValueKey('loyalty-toggle'),
                value: on,
                activeThumbColor: Colors.white,
                activeTrackColor: MmColors.success,
                onChanged: blocked == null ? toggle : null,
              ),
            ],
          ),
          if (blocked != null)
            Text(blocked, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted))
          else
            Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'Vous avez '),
                  TextSpan(
                    text: '${summary.balance} points',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (c.valueMode) TextSpan(text: ' (${fcfa(summary.balance * c.pointValue)})'),
                  TextSpan(text: on ? '. Choisissez l’article :' : '.'),
                ],
              ),
              style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
            ),
          if (on) ...[
            for (final l in lines)
              InkWell(
                key: ValueKey('loyalty-line-${l.variantId}'),
                onTap: () => onChanged(pick(l)),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: MmColors.border)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        l.variantId == selected?.variantId ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        color: l.variantId == selected?.variantId ? MmColors.primary : MmColors.inkMuted,
                      ),
                      const SizedBox(width: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: ColoredBox(
                            color: MmColors.surfaceMuted,
                            child: CatalogImage(path: catalog?.productById(l.productId)?.thumbPath, decodeWidth: 120),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.name, style: const TextStyle(fontSize: 14)),
                            Text(
                              [if (l.detail.isNotEmpty) l.detail, '${fcfa(l.unitFcfa)} l’unité'].join(' · '),
                              style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (selected != null && c.valueMode)
              _ValuePicker(
                c: c,
                line: selected,
                reward: reward!,
                max: _maxFor(c, selected),
                onChanged: (p) => onChanged(pick(selected, points: p)),
              ),
            if (selected != null && !c.valueMode)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (i, t) in c.tiers.indexed)
                    ChoiceChip(
                      key: ValueKey('loyalty-tier-${i + 1}'),
                      label: Text('${t.points} pts · ${t.pct >= 100 ? 'offert' : '−${t.pct} %'}'),
                      selected: reward!.tier == i + 1,
                      onSelected: t.points <= summary.balance ? (_) => onChanged(pick(selected, tier: i + 1)) : null,
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }

  int _maxFor(LoyaltyConfig c, RewardLine l) {
    final m = c.maxPointsFor(l.unitFcfa);
    return m < summary.balance ? m : summary.balance;
  }
}

class _ValuePicker extends StatelessWidget {
  const _ValuePicker({
    required this.c,
    required this.line,
    required this.reward,
    required this.max,
    required this.onChanged,
  });

  final LoyaltyConfig c;
  final RewardLine line;
  final LoyaltyReward reward;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final offered = c.maxPointsFor(line.unitFcfa);
    final step = c.pointValue >= 100 ? 1 : 10;
    final p = reward.points;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Points utilisés', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
              ),
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: MmColors.border),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: const ValueKey('loyalty-minus'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.remove, size: 18),
                      onPressed: p - step >= c.minPoints ? () => onChanged(p - step) : null,
                    ),
                    SizedBox(
                      width: 56,
                      child: Text(
                        '$p',
                        key: const ValueKey('loyalty-points'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('loyalty-plus'),
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add, size: 18),
                      onPressed: p < max ? () => onChanged(p + step > max ? max : p + step) : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: offered == 0 ? 0 : (p / offered).clamp(0, 1).toDouble(),
              minHeight: 6,
              color: MmColors.primary,
              backgroundColor: MmColors.border,
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '−${fcfa(reward.discountFcfa)} sur cet article',
                  style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                ),
              ),
              Text(
                c.maxPct >= 100 ? 'offert à $offered points' : 'au plus $offered points',
                style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
