import 'package:material_ui/material_ui.dart';

import '../../../design_system/tokens.g.dart';
import '../../orders/data/admin_orders_repository.dart' show StaffReward;
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/loyalty_repository.dart';
import 'loyalty_checkout.dart' show rewardDiscount;

/// Ligne de la commande à laquelle la réduction peut s'appliquer ; [unit] = prix d'une unité (null : inconnu).
typedef StaffRewardLine = ({String variantId, String name, String detail, int? unit});

/// Points minimum d'une récompense (valeur fixe : minimum réglé ; paliers : premier palier).
int minPointsOf(LoyaltyConfig c) =>
    c.valueMode ? (c.minPoints < 1 ? 1 : c.minPoints) : (c.tiers.firstOrNull?.points ?? 1);

/// Réduction d'une récompense choisie par l'équipe.
int staffRewardDiscount(LoyaltyConfig c, int unit, StaffReward? r) =>
    r == null ? 0 : rewardDiscount(c, unit, points: r.points, tier: r.tier);

/// Récompense par défaut sur un article : le plus de points possible (solde, plafond de l'article).
StaffReward? defaultStaffReward(LoyaltyConfig c, int unit, String variantId, int available) {
  if (!c.valueMode) {
    int? tier;
    for (final (i, t) in c.tiers.indexed) {
      if (t.points <= available) tier = i + 1;
    }
    return tier == null ? null : (variantId: variantId, points: c.tiers[tier - 1].points, tier: tier);
  }
  final max = c.maxPointsFor(unit);
  final p = available < max ? available : max;
  return p >= minPointsOf(c) ? (variantId: variantId, points: p, tier: null) : null;
}

/// « Utiliser les points du client » (lot FI-2, maquette FI2-M-Commande) : commande saisie ou modifiée par l'équipe.
/// [available] = solde du client + points déjà pris par cette commande (modification).
class StaffLoyaltyPicker extends StatelessWidget {
  const StaffLoyaltyPicker({
    super.key,
    required this.config,
    required this.available,
    required this.customer,
    required this.lines,
    required this.value,
    required this.onChanged,
  });

  final LoyaltyConfig config;
  final int available;
  final String customer;
  final List<StaffRewardLine> lines;
  final StaffReward? value;
  final ValueChanged<StaffReward?> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = config;
    final priced = [
      for (final l in lines)
        if (l.unit != null && l.unit! > 0) l,
    ];
    final min = minPointsOf(c);
    final selected = value == null ? null : priced.where((l) => l.variantId == value!.variantId).firstOrNull;
    final on = value != null && selected != null;
    final blocked = available < min
        ? '$customer a $available point${available > 1 ? 's' : ''} : utilisables à partir de $min.'
        : null;
    const muted = TextStyle(fontSize: 13, color: MmColors.inkMuted);

    void pick(StaffRewardLine l, {int? points, int? tier}) {
      final base = defaultStaffReward(c, l.unit!, l.variantId, available);
      if (base == null) return onChanged(null);
      if (!c.valueMode) {
        final t = tier ?? base.tier!;
        return onChanged((variantId: l.variantId, points: c.tiers[t - 1].points, tier: t));
      }
      final max = available < c.maxPointsFor(l.unit!) ? available : c.maxPointsFor(l.unit!);
      final p = (points ?? base.points).clamp(min, max);
      onChanged((variantId: l.variantId, points: p, tier: null));
    }

    final step = c.pointValue >= 100 ? 1 : 10;
    final offered = selected == null ? 0 : c.maxPointsFor(selected.unit!);
    final maxHere = available < offered ? available : offered;

    return Container(
      key: const ValueKey('staff-loyalty'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(MmRadius.tile),
        border: Border.all(color: on ? MmColors.primary : MmColors.border, width: on ? 2 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.card_giftcard, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Utiliser les points du client',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
              ),
              Switch(
                key: const ValueKey('staff-loyalty-toggle'),
                value: on,
                activeThumbColor: Colors.white,
                activeTrackColor: MmColors.success,
                onChanged: blocked != null || priced.isEmpty
                    ? null
                    : (v) {
                        if (!v) return onChanged(null);
                        final best = priced.reduce((a, b) => b.unit! > a.unit! ? b : a);
                        pick(best);
                      },
              ),
            ],
          ),
          Text(
            blocked ??
                '$customer a $available points'
                    '${c.valueMode ? ' (${fcfa(available * c.pointValue)})' : ''}.${on ? ' Article réduit :' : ''}',
            style: muted,
          ),
          if (on) ...[
            for (final l in priced)
              InkWell(
                key: ValueKey('staff-loyalty-line-${l.variantId}'),
                onTap: () => pick(l, points: value!.points, tier: value!.tier),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: MmColors.border)),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        l.variantId == selected.variantId ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                        color: l.variantId == selected.variantId ? MmColors.primary : MmColors.inkMuted,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.name, style: const TextStyle(fontSize: 14)),
                            Text(
                              [if (l.detail.isNotEmpty) l.detail, '${fcfa(l.unit!)} l’unité'].join(' · '),
                              style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (c.valueMode) ...[
              Row(
                children: [
                  const Expanded(
                    child: Text('Points utilisés', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  IconButton(
                    key: const ValueKey('staff-loyalty-minus'),
                    icon: const Icon(Icons.remove),
                    onPressed: value!.points - step >= min ? () => pick(selected, points: value!.points - step) : null,
                  ),
                  Text(
                    '${value!.points}',
                    key: const ValueKey('staff-loyalty-points'),
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                  ),
                  IconButton(
                    key: const ValueKey('staff-loyalty-plus'),
                    icon: const Icon(Icons.add),
                    onPressed: value!.points < maxHere ? () => pick(selected, points: value!.points + step) : null,
                  ),
                ],
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: offered == 0 ? 0 : (value!.points / offered).clamp(0, 1).toDouble(),
                  minHeight: 6,
                  color: MmColors.primary,
                  backgroundColor: MmColors.border,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '−${fcfa(staffRewardDiscount(c, selected.unit!, value))} sur cet article',
                      style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                    ),
                  ),
                  Text(
                    c.maxPct >= 100 ? 'offert à $offered points' : 'au plus $offered points',
                    style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                  ),
                ],
              ),
            ] else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final (i, t) in c.tiers.indexed)
                    ChoiceChip(
                      key: ValueKey('staff-loyalty-tier-${i + 1}'),
                      label: Text('${t.points} pts · ${t.pct >= 100 ? 'offert' : '−${t.pct} %'}'),
                      selected: value!.tier == i + 1,
                      onSelected: t.points <= available ? (_) => pick(selected, tier: i + 1) : null,
                    ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}
