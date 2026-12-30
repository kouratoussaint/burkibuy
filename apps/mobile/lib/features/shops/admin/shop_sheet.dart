import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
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
  });

  factory ShopSheetData.fromJson(Map<String, dynamic> j) {
    final o = j['owner'] == null ? null : Map<String, dynamic>.from(j['owner'] as Map);
    final f = Map<String, dynamic>.from(j['figures'] as Map);
    int n(String k) => (f[k] as num?)?.toInt() ?? 0;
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
      MmTone.mute => MmPillKind.mute,
    },
  );
}

/// Blocs de la fiche, sous l'en-tête de la boutique.
class ShopSheetSection extends ConsumerStatefulWidget {
  const ShopSheetSection({super.key, required this.shopId, this.ownRate});

  final String shopId;
  final num? ownRate;

  @override
  ConsumerState<ShopSheetSection> createState() => _ShopSheetSectionState();
}

class _ShopSheetSectionState extends ConsumerState<ShopSheetSection> {
  String _period = '30d';
  bool _allHistory = false;
  ShopSheetData? _last;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(shopSheetProvider((widget.shopId, _period)));
    // Autre période de la même boutique : la fiche reste affichée pendant le chargement.
    final s = data.value ?? _last;
    if (data.value != null) _last = data.value;
    if (s == null) {
      return data.hasError
          ? MmErrorState(
              what: 'la fiche de la boutique',
              message: mmErrorMessage(data.error!, 'Chargement impossible.'),
              onRetry: () => ref.invalidate(shopSheetProvider((widget.shopId, _period))),
            )
          : const MmListSkeleton(rows: 3, thumbnail: false);
    }
    final history = _allHistory ? s.history : s.history.take(5).toList();
    String plural(int n, String one, String many) => '$n ${n > 1 ? many : one}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (s.hasOwner && s.ownerIncomplete)
          SheetTile(
            key: const ValueKey('owner-incomplete'),
            icon: Icons.person_outline,
            tone: MmTone.wait,
            title: 'Propriétaire : nom pas encore donné',
            trailing: const MmTonePill('Profil incomplet', tone: MmTone.wait),
            children: [
              Text(
                [s.ownerEmail, s.ownerPhone].whereType<String>().join(' · '),
                style: const TextStyle(color: MmColors.inkMuted),
              ),
            ],
          ),
        SheetTile(
          icon: Icons.bar_chart_rounded,
          tone: MmTone.info,
          title: 'Chiffres',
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
            LayoutBuilder(
              builder: (context, c) {
                final w = (c.maxWidth - 8) / 2;
                Widget kpi(IconData i, MmTone t, String l, String v, String d) => SizedBox(
                  width: w,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Row(
                          spacing: 6,
                          children: [
                            Icon(i, size: 16, color: t.foreground),
                            Flexible(
                              child: Text(l, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                            ),
                          ],
                        ),
                        Text(
                          v,
                          style: const TextStyle(
                            fontFamily: MmFonts.heading,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(d, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
                      ],
                    ),
                  ),
                );
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    kpi(
                      MmIcons.sales,
                      MmTone.ok,
                      'Ventes',
                      mmF(s.salesFcfa),
                      plural(s.orders, 'commande', 'commandes'),
                    ),
                    kpi(
                      MmIcons.cashedPlatform,
                      MmTone.ok,
                      'Commission',
                      mmF(s.commissionFcfa),
                      widget.ownRate == null ? 'Taux général' : 'Taux ${'${widget.ownRate}'.replaceAll('.', ',')} %',
                    ),
                    kpi(
                      Icons.star_outline_rounded,
                      MmTone.wait,
                      'Note',
                      s.rating == null ? '—' : '${'${s.rating}'.replaceAll('.', ',')} / 5',
                      plural(s.reviews, 'avis', 'avis'),
                    ),
                    kpi(Icons.close_rounded, MmTone.bad, 'Annulées', '${s.cancelled}', 'Sur ${s.ordersTotal}'),
                    kpi(
                      Icons.assignment_return_outlined,
                      MmTone.mute,
                      'Retours',
                      '${s.returns}',
                      s.returns == 0 ? 'Aucune demande' : 'Sur la période',
                    ),
                  ],
                );
              },
            ),
          ],
        ),
        SheetTile(
          icon: MmIcons.lowStock,
          tone: MmTone.bad,
          title: 'Ruptures de stock',
          trailing: s.stockouts.isEmpty ? null : MmTonePill('${s.stockouts.length}', tone: MmTone.bad),
          children: [
            if (s.stockouts.isEmpty)
              const Text('Aucun article en ligne à 0.', style: TextStyle(color: MmColors.inkMuted))
            else
              for (final p in s.stockouts)
                Row(
                  spacing: 10,
                  children: [
                    const MmToneIcon(MmIcons.lowStock, tone: MmTone.bad, size: 30),
                    Expanded(
                      child: Text(p, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    const MmTonePill('Stock 0', tone: MmTone.bad),
                  ],
                ),
          ],
        ),
        SheetTile(
          icon: Icons.description_outlined,
          tone: MmTone.ok,
          title: 'Relevés mensuels',
          children: [StatementList(months: s.statements, shopId: widget.shopId)],
        ),
        SheetTile(
          icon: Icons.schedule_rounded,
          tone: MmTone.mute,
          title: 'Historique',
          children: [
            for (final h in history)
              Builder(
                builder: (context) {
                  final l = h.line;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      MmToneIcon(l.icon, tone: l.tone, size: 30),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                            if (l.detail != null)
                              Text(l.detail!, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
                          ],
                        ),
                      ),
                      Text(statementDay(h.at), style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
                    ],
                  );
                },
              ),
            if (s.history.length > 5)
              TextButton(
                onPressed: () => setState(() => _allHistory = !_allHistory),
                child: Text(_allHistory ? 'Moins d’historique' : 'Tout l’historique'),
              ),
          ],
        ),
      ],
    );
  }
}
