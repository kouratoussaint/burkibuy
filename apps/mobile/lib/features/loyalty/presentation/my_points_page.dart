import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/loyalty_repository.dart';
import '../../../design_system/components/mm_v2.dart';

const _months = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];
String _day(DateTime d) => '${d.toLocal().day} ${_months[d.toLocal().month - 1]}';
String _date(DateTime d) {
  final l = d.toLocal();
  return '${l.day.toString().padLeft(2, '0')}/${l.month.toString().padLeft(2, '0')}/${l.year}';
}

String _n(int n) {
  final s = n.abs().toString();
  final b = StringBuffer(n < 0 ? '−' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('\u202F');
    b.write(s[i]);
  }
  return b.toString();
}

/// Profil › « Mes points » (maquette FI-M-Points validée le 17/12/2026).
class MyPointsPage extends ConsumerWidget {
  const MyPointsPage({super.key});

  static const route = '/profil/points';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Mes points')),
      body: switch (ref.watch(myLoyaltyProvider)) {
        AsyncData(:final value) => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(myLoyaltyProvider.future),
          child: _Body(s: value),
        ),
        AsyncError(:final error) => MmErrorState(
          message: mmErrorMessage(error, 'Chargement de vos points impossible.'),
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(myLoyaltyProvider),
        ),
        _ => const MmListSkeleton(rows: 3, thumbnail: false),
      },
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.s});

  final LoyaltySummary s;

  @override
  Widget build(BuildContext context) {
    final c = s.config;
    const body = TextStyle(fontSize: 14, height: 1.55, color: MmColors.ink);
    const muted = TextStyle(fontSize: 14, height: 1.55, color: MmColors.inkMuted);
    const bold = TextStyle(fontWeight: FontWeight.w700);
    final sub = [
      if (s.pendingPoints > 0) '+${s.pendingPoints} en attente',
      if (s.nextExpiry case final e?) '${e.points} expirent le ${_date(e.date)}',
    ].join(' · ');
    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        if (!s.enabled)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: MmBanner(kind: MmBannerKind.info, message: 'Le programme de fidélité est en pause.'),
          ),
        Container(
          key: const ValueKey('points-balance'),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(colors: [MmColors.navDark, Color(0xFF2A3448)]),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              const Text('Mon solde', style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13)),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: _n(s.balance),
                      style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: Colors.white),
                    ),
                    const TextSpan(
                      text: '  points',
                      style: TextStyle(fontSize: 16, color: Colors.white),
                    ),
                  ],
                ),
              ),
              if (c.valueMode)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '= ${fcfa(s.balance < 0 ? 0 : s.balance * c.pointValue)}',
                        style: const TextStyle(color: MmColors.highlight, fontWeight: FontWeight.w700),
                      ),
                      const TextSpan(text: ' de réduction'),
                    ],
                  ),
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
              if (sub.isNotEmpty) Text(sub, style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12)),
            ],
          ),
        ),
        if (!s.canSpend) ...[
          const SizedBox(height: 10),
          const MmBanner(
            kind: MmBannerKind.info,
            message: 'Vos points sont gardés. Créez votre compte pour les utiliser à une prochaine commande.',
          ),
        ],
        const SizedBox(height: 10),
        MmTile(
          title: 'Comment gagner des points',
          children: [
            if (c.amountOn)
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: '• '),
                    TextSpan(text: '${c.amountPoints} point${c.amountPoints > 1 ? 's' : ''}', style: bold),
                    TextSpan(
                      text:
                          ' par tranche de ${fcfa(c.amountPer)} d’articles'
                          '${c.amountMin > 0 ? ', dès ${fcfa(c.amountMin)}' : ''}',
                    ),
                  ],
                ),
                style: body,
              ),
            if (c.ordersOn && c.orderPoints > 0)
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: '• '),
                    TextSpan(text: '${c.orderPoints} points', style: bold),
                    const TextSpan(text: ' à chaque commande terminée'),
                  ],
                ),
                style: body,
              ),
            if (c.ordersOn && c.bonusPoints > 0)
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: '• '),
                    TextSpan(text: 'Bonus de ${c.bonusPoints} points', style: bold),
                    TextSpan(text: ' toutes les ${c.bonusEvery} commandes'),
                  ],
                ),
                style: body,
              ),
            Text(
              'Les points arrivent quand la commande est livrée ou retirée et entièrement payée.'
              '${c.expiryMonths > 0 ? ' Ils restent valables ${c.expiryMonths} mois.' : ''}',
              style: muted,
            ),
          ],
        ),
        const SizedBox(height: 10),
        MmTile(
          title: 'Comment les utiliser',
          children: [
            if (c.valueMode)
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: '1 point = ${fcfa(c.pointValue)} de réduction sur '),
                    const TextSpan(text: 'un article', style: bold),
                    const TextSpan(text: ' de votre commande, jusqu’à '),
                    TextSpan(text: c.maxPct >= 100 ? 'l’article offert' : '${c.maxPct} % de son prix', style: bold),
                    const TextSpan(text: '. À la validation de commande, touchez « Utiliser mes points ».'),
                  ],
                ),
                style: body,
              )
            else ...[
              for (final t in c.tiers)
                Text(
                  '• ${t.points} points → ${t.pct >= 100 ? 'article offert' : '−${t.pct} % sur un article'}'
                  '${t.cap != null ? ' (jusqu’à ${fcfa(t.cap!)})' : ''}',
                  style: body,
                ),
              const Text('À la validation de commande, touchez « Utiliser mes points ».', style: body),
            ],
            if (c.valueMode && c.minPoints > 1) Text('À partir de ${c.minPoints} points.', style: muted),
            if (!c.withPromo) const Text('Non cumulable avec un code promo.', style: muted),
          ],
        ),
        const SizedBox(height: 10),
        MmTile(
          title: 'Historique',
          children: [
            if (s.history.isEmpty && s.pending.isEmpty)
              const Text('Vos points apparaîtront ici après votre première commande terminée.', style: muted),
            for (final p in s.pending)
              _Row(
                icon: Icons.schedule,
                tint: MmColors.surfaceMuted,
                ink: MmColors.inkMuted,
                title: 'En attente',
                subtitle: '${p.number} · arrive quand elle sera livrée',
                points: '+${p.points}',
                pointsColor: MmColors.ink,
              ),
            for (final h in s.history) _entry(h),
          ],
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _entry(LoyaltyEntry h) {
    final (icon, tint, ink, title) = switch (h.kind) {
      'earned' => (Icons.star_border, const Color(0xFFDCFCE7), MmColors.successInk, 'Commande ${h.orderNumber ?? ''}'),
      'used' => (Icons.card_giftcard, const Color(0xFFFEE2E2), MmColors.discount, 'Réduction utilisée'),
      'refunded' => (Icons.undo, const Color(0xFFDCFCE7), MmColors.successInk, 'Points rendus'),
      'expired' => (Icons.hourglass_bottom, MmColors.surfaceMuted, MmColors.inkMuted, 'Points expirés'),
      'removed' => (Icons.remove_circle_outline, const Color(0xFFFEE2E2), MmColors.discount, 'Points retirés'),
      'review' => (Icons.rate_review_outlined, const Color(0xFFDCFCE7), MmColors.successInk, 'Premier avis'),
      'visit' => (Icons.today_outlined, const Color(0xFFDCFCE7), MmColors.successInk, 'Visite du jour'),
      'review_removed' => (Icons.remove_circle_outline, const Color(0xFFFEE2E2), MmColors.discount, 'Points repris'),
      _ => (Icons.tune, const Color(0xFFEDE9FE), const Color(0xFF5B21B6), 'Geste de BurkiBuy'),
    };
    final detail = switch (h.kind) {
      'earned' => '${_day(h.createdAt)} · terminée',
      'used' =>
        '${_day(h.createdAt)} · ${RegExp(r'\(([^)]*)\)$').firstMatch(h.label)?.group(1) ?? h.orderNumber ?? ''}',
      'adjusted' => '${_day(h.createdAt)} · ${h.label.replaceFirst('Ajustement : ', '')}',
      'review' || 'review_removed' => '${_day(h.createdAt)} · ${h.label}',
      _ => '${_day(h.createdAt)}${h.orderNumber != null ? ' · ${h.orderNumber}' : ''}',
    };
    return _Row(
      icon: icon,
      tint: tint,
      ink: ink,
      title: title,
      subtitle: detail,
      points: h.points > 0 ? '+${h.points}' : '−${-h.points}',
      pointsColor: h.points > 0 ? MmColors.successInk : MmColors.discount,
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.tint,
    required this.ink,
    required this.title,
    required this.subtitle,
    required this.points,
    required this.pointsColor,
  });

  final IconData icon;
  final Color tint;
  final Color ink;
  final String title;
  final String subtitle;
  final String points;
  final Color pointsColor;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: MmColors.border)),
    ),
    child: Row(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: tint,
          child: Icon(icon, size: 18, color: ink),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
              ),
            ],
          ),
        ),
        Text(
          points,
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: pointsColor),
        ),
      ],
    ),
  );
}
