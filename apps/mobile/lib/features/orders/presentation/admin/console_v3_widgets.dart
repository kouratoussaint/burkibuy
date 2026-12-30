import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_v2.dart';
import '../../data/admin_orders_repository.dart' show staffStatusLabel;
import '../../../../design_system/tokens.g.dart';
import '../../data/orders_repository.dart';
import '../../../payments/payment_logos.dart';

/// Composants de la console v3 (maquettes validées le 16/12/2026).

/// Carte blanche de la console : icône, titre, action à droite.
class ConsoleCard extends StatelessWidget {
  const ConsoleCard({super.key, required this.title, required this.icon, required this.children, this.trailing});

  final String title;
  final IconData icon;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
    decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: MmColors.inkMuted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 15),
              ),
            ),
            ?trailing,
          ],
        ),
        const SizedBox(height: 10),
        ...children,
      ],
    ),
  );
}

/// Couleurs douces des avatars, choisies d'après le nom (stables d'un écran à l'autre).
const _avatarColors = [
  (MmColors.iconTint, MmColors.ink),
  (Color(0xFFE8F0FE), Color(0xFF1D4ED8)),
  (Color(0xFFE7F8F1), Color(0xFF047857)),
  (Color(0xFFF3E8FF), Color(0xFF7E22CE)),
];

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return parts.take(2).map((w) => w[0].toUpperCase()).join();
}

/// Rond avec les initiales.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({super.key, required this.name, this.size = 40});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = _avatarColors[name.codeUnits.fold<int>(0, (a, b) => a + b) % _avatarColors.length];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Text(
        initialsOf(name),
        style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: size * .38),
      ),
    );
  }
}

/// Bouton rond (appeler, WhatsApp).
class RoundAction extends StatelessWidget {
  const RoundAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onTap,
    this.iconColor = MmColors.ink,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final Color iconColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: color,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(dimension: 44, child: Icon(icon, size: 20, color: iconColor)),
      ),
    ),
  );
}

/// Bandeau orange de la fiche commande : état, mode, total, payé et reste, étapes datées.
class OrderHeroV3 extends StatelessWidget {
  const OrderHeroV3({super.key, required this.order, required this.createdLabel});

  final OrderDetail order;
  final String createdLabel;

  @override
  Widget build(BuildContext context) {
    final o = order;
    final paid = o.paidFcfa;
    final rest = o.balanceFcfa ?? (o.dueFcfa - paid);
    final ratio = o.dueFcfa <= 0 ? 0.0 : (paid / o.dueFcfa).clamp(0.0, 1.0);
    final steps = orderSteps(o.fulfillment);
    final current = orderStepIndex(o.status);
    String? timeOf(int i) {
      final at = i == 0
          ? o.createdAt
          : o.events.where((e) => orderStepIndex(e.toStatus) == i).map((e) => e.at).firstOrNull;
      if (at == null) return null;
      final l = at.toLocal();
      return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
    }

    Widget chip(String t, IconData ic, Color bg, Color fg) => Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(ic, size: 15, color: fg),
          const SizedBox(width: 5),
          Text(
            t,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
          ),
        ],
      ),
    );

    return Container(
      color: MmColors.primary,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: MmColors.onPrimary),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                chip(staffStatusLabel(o.status), Icons.inventory_2_outlined, MmColors.ink, Colors.white),
                chip(
                  o.fulfillment.label,
                  o.fulfillment == Fulfillment.delivery ? Icons.local_shipping_outlined : Icons.storefront_outlined,
                  Colors.white,
                  MmColors.ink,
                ),
                Text(createdLabel, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Total', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${mmAmount(o.totalFcfa)} F',
                          style: const TextStyle(
                            fontFamily: MmFonts.heading,
                            fontSize: 30,
                            fontWeight: FontWeight.w700,
                            color: MmColors.highlight,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('Payé ${mmAmount(paid)} F', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    if (o.courierFeeFcfa > 0)
                      Text('Livreur ${mmAmount(o.courierFeeFcfa)} F', style: const TextStyle(fontSize: 12)),
                    Text(
                      rest <= 0 ? 'Soldée' : 'Reste ${mmAmount(rest)} F',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 8,
                color: MmColors.highlight,
                backgroundColor: const Color(0x4DFFFFFF),
                semanticsLabel: 'Montant payé',
              ),
            ),
            if (current != null) ...[
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < steps.length; i++) ...[
                    Expanded(
                      child: Column(
                        children: [
                          Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < current ? Colors.white : (i == current ? MmColors.ink : Colors.transparent),
                              border: Border.all(
                                color: i <= current ? Colors.white : const Color(0x80FFFFFF),
                                width: 2,
                              ),
                            ),
                            child: i < current ? const Icon(Icons.check, size: 13, color: MmColors.ink) : null,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            steps[i],
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: i == current ? FontWeight.w700 : FontWeight.w500,
                              color: i <= current ? MmColors.onPrimary : const Color(0xCCFFFFFF),
                            ),
                          ),
                          if (i <= current && timeOf(i) != null)
                            Text(timeOf(i)!, style: const TextStyle(fontSize: 12, color: MmColors.onPrimary)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Pastille du mode de paiement : logo officiel pour Orange Money et Moov Money ; MM, ES (espèces), AU sinon.
class PayMethodBadge extends StatelessWidget {
  const PayMethodBadge({super.key, required this.method});

  final String? method;

  @override
  Widget build(BuildContext context) {
    if (method == 'orange_money' || method == 'moov_money') {
      return Tooltip(
        message: method == 'orange_money' ? 'Orange Money' : 'Moov Money',
        child: MobileMoneyLogo(code: method!, size: 24),
      );
    }
    // Lot C5 : une icône lisible au lieu de « ES » et « — » ; « Non payé » est écrit.
    if (method == null) return const MmStatusPill(label: 'Non payé', icon: Icons.payments_outlined);
    final (icon, tip) = switch (method) {
      'cash' => (Icons.payments_outlined, 'Espèces'),
      'mobile_money' => (Icons.phone_android_rounded, 'Mobile money'),
      _ => (Icons.account_balance_wallet_outlined, 'Autre moyen'),
    };
    return Tooltip(
      message: tip,
      child: Container(
        width: 30,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: MmPillKind.ok.background, borderRadius: BorderRadius.circular(6)),
        child: Icon(icon, size: 17, color: MmPillKind.ok.foreground, semanticLabel: tip),
      ),
    );
  }
}

/// Carte de chiffre clé (paiements, clients).
class KpiCard extends StatelessWidget {
  const KpiCard({
    super.key,
    required this.label,
    required this.icon,
    required this.color,
    required this.child,
    this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: MmColors.tile,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 16, color: color),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: child),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
          ],
        ),
      ),
    ),
  );
}
