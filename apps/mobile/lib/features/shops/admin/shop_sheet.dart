import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../banners/banner_design.dart';
import '../../../core/format/date_time.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_tabs.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../exports/export_document.dart' show pdfMime, shareBytes;
import '../../orders/presentation/order_parts.dart' show mmF;
import '../shops.dart' show shopGuard;
import '../statement.dart';

/// Fiche d'une boutique dans la console (lot C3, maquette C3-6-A-FicheBoutique) : propriétaire même sans nom,
/// chiffres de la période, ruptures de stock, relevés mensuels, historique.

const sheetPeriods = {'30d': '30 jours', 'month': 'Ce mois', 'last_month': 'Mois dernier', 'year': 'Cette année'};

class ShopSheetData {
  const ShopSheetData({
    required this.ownerName,
    required this.ownerEmail,
    required this.ownerPhone,
    required this.ownerIncomplete,
    required this.hasOwner,
    required this.salesFcfa,
    required this.orders,
    required this.commissionFcfa,
    required this.rating,
    required this.reviews,
    required this.cancelled,
    required this.ordersTotal,
    required this.returns,
    required this.stockouts,
    required this.statements,
    required this.history,
    this.counts = const {},
    this.money = const {},
    this.moves = const [],
    this.payout,
    this.toConfirm = 0,
    this.toConfirmSince,
    this.top = const [],
    this.confirmMinutes,
    this.bannerAt,
    this.banner,
    this.pausedUntil,
  });

  factory ShopSheetData.fromJson(Map<String, dynamic> j) {
    final o = j['owner'] == null ? null : Map<String, dynamic>.from(j['owner'] as Map);
    final f = Map<String, dynamic>.from(j['figures'] as Map);
    int n(String k) => (f[k] as num?)?.toInt() ?? 0;
    Map<String, int> ints(Object? v) => {
      for (final e in ((v as Map?) ?? const {}).entries)
        if (e.value is num) e.key as String: (e.value as num).toInt(),
    };
    return ShopSheetData(
      hasOwner: o != null,
      ownerName: o?['name'] as String?,
      ownerEmail: o?['email'] as String?,
      ownerPhone: o?['phone'] as String?,
      ownerIncomplete: o?['incomplete'] == true,
      salesFcfa: n('sales_fcfa'),
      orders: n('orders'),
      commissionFcfa: n('commission_fcfa'),
      rating: (f['rating'] as num?)?.toDouble(),
      reviews: n('reviews'),
      cancelled: n('cancelled'),
      ordersTotal: n('orders_total'),
      returns: n('returns'),
      stockouts: [for (final p in (j['stockouts'] as List? ?? const [])) '${(p as Map)['name']}'],
      counts: ints(j['counts']),
      money: ints(j['money']),
      moves: [
        for (final m in ((j['money'] as Map?)?['moves'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            kind: m['kind'] as String,
            number: m['number'] as String?,
            amountFcfa: (m['amount_fcfa'] as num).toInt(),
            at: DateTime.parse(m['at'] as String).toLocal(),
          ),
      ],
      payout: switch (j['payout']) {
        final Map<dynamic, dynamic> p => (
          id: p['id'] as String,
          amountFcfa: (p['amount_fcfa'] as num).toInt(),
          dueAt: DateTime.parse(p['due_at'] as String).toLocal(),
        ),
        _ => null,
      },
      toConfirm: ((j['to_confirm'] as Map?)?['count'] as num? ?? 0).toInt(),
      toConfirmSince: DateTime.tryParse((j['to_confirm'] as Map?)?['oldest'] as String? ?? '')?.toLocal(),
      top: [
        for (final t in (j['top'] as List? ?? const []).cast<Map<String, dynamic>>())
          (
            name: t['name'] as String,
            thumb: t['thumb'] as String?,
            priceFcfa: (t['price_fcfa'] as num?)?.toInt(),
            sold: (t['sold'] as num).toInt(),
          ),
      ],
      confirmMinutes: (j['confirm_minutes'] as num?)?.toInt(),
      banner: BannerDesign.fromJson(j['banner_view'] as Map<String, dynamic>?),
      pausedUntil: DateTime.tryParse(j['paused_until'] as String? ?? '')?.toLocal(),
      bannerAt: DateTime.tryParse(j['banner_at'] as String? ?? '')?.toLocal(),
      statements: statementMonthsFrom(j['statements']),
      history: [
        for (final h in (j['history'] as List? ?? const []))
          ShopHistoryItem(
            at: DateTime.parse('${h['at']}').toLocal(),
            kind: '${h['kind']}',
            data: h['data'] == null ? const {} : Map<String, dynamic>.from(h['data'] as Map),
            by: h['by'] as String?,
          ),
      ],
    );
  }

  final bool hasOwner;
  final String? ownerName;
  final String? ownerEmail;
  final String? ownerPhone;
  final bool ownerIncomplete;
  final int salesFcfa;
  final int orders;
  final int commissionFcfa;
  final double? rating;
  final int reviews;
  final int cancelled;
  final int ordersTotal;
  final int returns;
  final List<String> stockouts;
  final List<StatementMonth> statements;
  final List<ShopHistoryItem> history;

  /// Nombres des onglets : products, orders, reviews.
  final Map<String, int> counts;

  /// available_fcfa, pending_fcfa, debt_fcfa, requested_fcfa, paid_fcfa.
  final Map<String, int> money;
  final List<({String kind, String? number, int amountFcfa, DateTime at})> moves;
  final ({String id, int amountFcfa, DateTime dueAt})? payout;
  final int toConfirm;
  final DateTime? toConfirmSince;
  final List<({String name, String? thumb, int? priceFcfa, int sold})> top;
  final int? confirmMinutes;
  final DateTime? bannerAt;

  /// Bannière faite d'un modèle.
  final BannerDesign? banner;
  final DateTime? pausedUntil;
}

class ShopHistoryItem {
  const ShopHistoryItem({required this.at, required this.kind, required this.data, this.by});
  final DateTime at;
  final String kind;
  final Map<String, dynamic> data;
  final String? by;

  /// Icône, sens, titre et détail (mêmes libellés que la console Web).
  ({IconData icon, MmTone tone, String title, String? detail}) get line {
    final who = by == null ? null : 'Par $by';
    String rate(Object? v) => '$v'.replaceAll('.', ',');
    return switch (kind) {
      'opened' => (icon: MmIcons.shops, tone: MmTone.ok, title: 'Boutique ouverte', detail: who),
      'status' when data['to'] == 'suspended' => (
        icon: Icons.lock_outline,
        tone: MmTone.bad,
        title: 'Boutique suspendue',
        detail: who,
      ),
      'status' when data['to'] == 'closed' => (
        icon: Icons.close,
        tone: MmTone.mute,
        title: 'Boutique fermée',
        detail: who,
      ),
      'status' => (icon: Icons.check, tone: MmTone.ok, title: 'Boutique rouverte', detail: who),
      'commission' => (
        icon: MmIcons.cashedPlatform,
        tone: MmTone.info,
        title: data['commission_rate'] == null
            ? 'Commission : taux général'
            : 'Commission propre : ${rate(data['commission_rate'])} %',
        detail: who,
      ),
      'cod' => (
        icon: MmIcons.codUpcoming,
        tone: MmTone.info,
        title: data['cod_enabled'] == true ? 'Paiement à la livraison accepté' : 'Paiement à la livraison coupé',
        detail: who,
      ),
      'banner_removed' => (
        icon: Icons.panorama_outlined,
        tone: MmTone.bad,
        title: 'Bannière retirée',
        detail: [?data['reason'] as String?, ?who].join(' '),
      ),
      'carrier' => (
        icon: Icons.local_shipping_outlined,
        tone: MmTone.info,
        title: switch (data['carrier']) {
          'platform' => 'Livrée par BurkiBuy',
          'seller' => 'Livre elle-même',
          _ => 'Livraison : règle générale',
        },
        detail: who,
      ),
      'debt_blocked' => (
        icon: Icons.lock_outline,
        tone: MmTone.bad,
        title: 'Bloquée : ${mmF((data['debt'] as num?)?.toInt() ?? 0)} dus',
        detail: null,
      ),
      'debt_reopened' => (icon: Icons.check, tone: MmTone.ok, title: 'Rouverte, somme due réglée', detail: null),
      'badge_request' => (
        icon: Icons.verified_outlined,
        tone: MmTone.wait,
        title: 'Vérification demandée',
        detail: null,
      ),
      'badge_approved' => (icon: Icons.verified_outlined, tone: MmTone.ok, title: 'Vérification accordée', detail: who),
      'badge_rejected' => (icon: Icons.verified_outlined, tone: MmTone.bad, title: 'Vérification refusée', detail: who),
      'payout_paid' => (
        icon: MmIcons.forSellers,
        tone: MmTone.ok,
        title: 'Retrait envoyé : ${mmF((data['amount_fcfa'] as num?)?.toInt() ?? 0)}',
        detail: who,
      ),
      'settlement' => (
        icon: MmIcons.cashedPlatform,
        tone: MmTone.ok,
        title: 'Somme due réglée : ${mmF((data['amount_fcfa'] as num?)?.toInt() ?? 0)}',
        detail: who,
      ),
      _ => (icon: MmIcons.info, tone: MmTone.mute, title: kind, detail: who),
    };
  }
}

final shopSheetProvider = FutureProvider.autoDispose.family<ShopSheetData, (String, String)>((ref, key) async {
  final (shopId, period) = key;
  return shopGuard(() async {
    final j = await ref
        .watch(supabaseClientProvider)
        .rpc<Map<String, dynamic>>('admin_shop_sheet', params: {'p_shop_id': shopId, 'p_period': period});
    return ShopSheetData.fromJson(j);
  });
});

/// Bloc à titre et icône teintée, comme sur la maquette.
class SheetTile extends StatelessWidget {
  const SheetTile({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    required this.children,
    this.trailing,
  });

  final IconData icon;
  final MmTone tone;
  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => MmTile(
    children: [
      Row(
        spacing: 10,
        children: [
          MmToneIcon(icon, tone: tone, size: 32),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
          ?trailing,
        ],
      ),
      ...children,
    ],
  );
}

/// Relevés mensuels : le mois en cours est « En cours », un mois terminé se télécharge en PDF.
class StatementList extends ConsumerStatefulWidget {
  const StatementList({super.key, required this.months, this.shopId});

  final List<StatementMonth> months;

  /// Vide : les relevés de sa propre boutique.
  final String? shopId;

  @override
  ConsumerState<StatementList> createState() => _StatementListState();
}

class _StatementListState extends ConsumerState<StatementList> {
  String? _busy;

  Future<void> _download(StatementMonth m) async {
    setState(() => _busy = m.iso);
    try {
      final s = await ref.read(statementRepositoryProvider).statement(widget.shopId, m);
      final bytes = await buildStatementPdf(s);
      await shareBytes(bytes, s.filename, pdfMime, subject: 'Relevé de ${statementMonthLabel(s.month)}');
    } catch (e) {
      if (mounted) {
        MmToast.show(context, mmErrorMessage(e, 'Relevé indisponible. Réessayez.'), kind: MmBannerKind.error);
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final months = widget.months.take(6).toList();
    if (months.isEmpty) {
      return const Text('Aucun relevé pour l’instant.', style: TextStyle(color: MmColors.inkMuted));
    }
    return Column(
      children: [
        for (final m in months)
          Container(
            constraints: const BoxConstraints(minHeight: 52),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: MmColors.background)),
            ),
            child: Row(
              spacing: 10,
              children: [
                MmToneIcon(Icons.description_outlined, tone: m.complete ? MmTone.ok : MmTone.mute, size: 30),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _capitalized(statementMonthLabel(m.month)),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        m.complete ? '${mmF(m.salesFcfa)} de ventes' : 'En cours, prêt le 1er du mois prochain',
                        style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
                      ),
                    ],
                  ),
                ),
                if (m.complete)
                  OutlinedButton.icon(
                    key: ValueKey('statement-${m.iso}'),
                    onPressed: _busy == null ? () => _download(m) : null,
                    icon: _busy == m.iso
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.download_outlined, size: 18),
                    label: Text('PDF', semanticsLabel: 'Télécharger le relevé de ${statementMonthLabel(m.month)}'),
                  )
                else
                  const MmTonePill('En cours', tone: MmTone.wait, icon: MmIcons.toCollect),
              ],
            ),
          ),
      ],
    );
  }
}

String _capitalized(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Petite pastille au sens du Repères.
class MmTonePill extends StatelessWidget {
  const MmTonePill(this.label, {super.key, this.tone = MmTone.mute, this.icon});

  final String label;
  final MmTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => MmStatusPill(
    label: label,
    icon: icon,
    kind: switch (tone) {
      MmTone.ok => MmPillKind.ok,
      MmTone.wait => MmPillKind.warn,
      MmTone.info => MmPillKind.info,
      MmTone.bad => MmPillKind.bad,
      MmTone.mute || MmTone.note => MmPillKind.mute,
    },
  );
}

/// « 2 h 10 », « 45 min », « 3 jours ».
String shopDelay(int minutes) => minutes < 60
    ? '$minutes min'
    : minutes < 2880
    ? '${minutes ~/ 60} h${minutes % 60 == 0 ? '' : ' ${minutes % 60}'}'
    : '${minutes ~/ 1440} jours';

const _moves = {
  'order': 'Vente',
  'return': 'Retour',
  'correction': 'Correction',
  'settlement': 'Règlement reçu',
  'payout': 'Retrait',
};

/// Onglet Argent : les quatre montants, les mouvements, les relevés.
class ShopMoneyTab extends StatelessWidget {
  const ShopMoneyTab({super.key, required this.shopId, required this.sheet});

  final String shopId;
  final ShopSheetData sheet;

  @override
  Widget build(BuildContext context) {
    int m(String k) => sheet.money['${k}_fcfa'] ?? 0;
    return MmTabList(
      children: [
        ShopFigures([
          (label: 'Disponible', value: mmF(m('available')), hint: 'Peut être retiré'),
          (label: 'En attente', value: mmF(m('pending')), hint: 'Pas encore libéré'),
          (label: 'Retraits demandés', value: mmF(m('requested')), hint: 'À envoyer'),
          (
            label: 'Déjà retiré',
            value: mmF(m('paid')),
            hint: m('debt') > 0 ? 'Doit ${mmF(m('debt'))}' : 'Depuis l’ouverture',
          ),
        ]),
        MmPanel(
          title: 'Mouvements',
          children: [
            for (final x in sheet.moves)
              MmPanelRow(
                title: Text(_moves[x.kind] ?? 'Mouvement'),
                subtitle: [?x.number, mmDateTime(x.at)].join(', '),
                trailing: Text(
                  '${x.amountFcfa > 0
                      ? '+ '
                      : x.amountFcfa < 0
                      ? '− '
                      : ''}${mmF(x.amountFcfa.abs())}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            if (sheet.moves.isEmpty) const Text('Aucun mouvement.', style: TextStyle(color: MmColors.inkMuted)),
          ],
        ),
        MmPanel(
          title: 'Relevés mensuels',
          children: [StatementList(months: sheet.statements, shopId: shopId)],
        ),
      ],
    );
  }
}

class ShopHistoryTab extends StatelessWidget {
  const ShopHistoryTab({super.key, required this.sheet});

  final ShopSheetData sheet;

  @override
  Widget build(BuildContext context) => MmTabList(
    children: [
      MmPanel(
        children: [
          for (final (i, h) in sheet.history.indexed)
            MmPanelRow(
              divider: i > 0,
              leading: MmToneIcon(h.line.icon, tone: h.line.tone),
              title: Text(h.line.title),
              subtitle: [?h.line.detail, mmDateTime(h.at)].join('\n'),
            ),
        ],
      ),
    ],
  );
}

/// Chiffres en cartes, deux par ligne.
class ShopFigures extends StatelessWidget {
  const ShopFigures(this.figures, {super.key});

  final List<({String label, String value, String hint})> figures;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final f in figures)
          Container(
            width: (c.maxWidth - 10) / 2,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(f.label, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    f.value,
                    style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 19, fontWeight: FontWeight.w700),
                  ),
                ),
                Text(f.hint, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
              ],
            ),
          ),
      ],
    ),
  );
}
