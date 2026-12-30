import '../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../payments/payment_logos.dart' show MobileMoneyLogo;

import '../../../core/format/date_time.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_image_viewer.dart';
import '../../../design_system/components/mm_lists.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../exports/export_document.dart';
import '../../exports/export_widgets.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../admin/data/console_repository.dart' show consoleHeaderProvider;
import '../../orders/presentation/order_parts.dart';
import '../presentation/money_widgets.dart';
import '../presentation/shop_widgets.dart';
import '../seller_money.dart';
import '../shops.dart';
import 'admin_shops_pages.dart';
import 'market_admin.dart' show marketAdminRepositoryProvider;
import 'market_widgets.dart';
import 'payouts_admin.dart';

const _right = 'Envoyer les retraits des vendeurs';

/// Retraits à envoyer, vendeurs qui doivent de l'argent, règlements à vérifier (maquette V3-A-Versements).
class AdminPayoutsPage extends ConsumerStatefulWidget {
  const AdminPayoutsPage({super.key});

  static const route = '/admin/retraits';

  @override
  ConsumerState<AdminPayoutsPage> createState() => _AdminPayoutsPageState();
}

typedef _Item = ({SellerPayout payout, PayoutShop shop});

class _AdminPayoutsPageState extends ConsumerState<AdminPayoutsPage> {
  String _filter = 'all';

  /// Lot 2 : regroupés par boutique ; tri au choix.
  MmOrganized _organized = const {};
  String get _group => _organized.one('group', 'shop');

  void _refresh() => ref
    ..invalidate(adminPayoutsProvider)
    ..invalidate(consoleHeaderProvider);

  Future<void> _open(String route) async {
    await context.push(route);
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('shops.payouts')) {
      return const MarketGate(title: 'Retraits', right: _right, allowed: false, child: SizedBox.shrink());
    }
    final data = ref.watch(adminPayoutsProvider(_filter));
    final v = data.value;
    final n = v?.counts['requested'] ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Retraits'),
        actions: [
          IconButton(
            key: const ValueKey('organize'),
            tooltip: 'Regrouper, trier',
            icon: const Icon(Icons.filter_list),
            onPressed: _organize,
          ),
          if (v != null) ExportAction<_Item>(load: () async => _spec(_sorted(v.items))),
        ],
      ),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => ref.refresh(adminPayoutsProvider(_filter).future).then((_) {}, onError: (_) {}),
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            for (final w in [
              if (v != null && (_filter == 'requested' || _filter == 'all'))
                MoneyHero(
                  label: 'À envoyer',
                  amountFcfa: v.dueFcfa,
                  detail: n == 0
                      ? 'Aucune demande'
                      : '$n demande${n > 1 ? 's' : ''}, ${v.delayHours} h au plus pour chacune',
                ),
              Wrap(
                spacing: 8,
                children: [
                  for (final (code, label) in payoutFilters)
                    MarketChip(
                      key: ValueKey('payouts-$code'),
                      label: '$label ${code == 'all' ? payoutTotal(v?.counts) : v?.counts[code] ?? 0}',
                      selected: _filter == code,
                      onSelected: () => setState(() => _filter = code),
                    ),
                ],
              ),
              if (v == null)
                data.hasError
                    ? MmErrorState(
                        message: mmErrorMessage(data.error!, 'Chargement impossible.'),
                        onRetry: () => ref.invalidate(adminPayoutsProvider(_filter)),
                      )
                    : const MmListSkeleton(rows: 3, padding: EdgeInsets.zero)
              else ...[
                if (v.items.isEmpty)
                  MmEmptyState(
                    icon: Icons.payments_outlined,
                    title: _filter == 'requested'
                        ? 'Aucun retrait à envoyer'
                        : _filter == 'all'
                        ? 'Aucun retrait'
                        : 'Rien ici pour le moment',
                  ),
                if (_group == 'none')
                  for (final i in _sorted(v.items)) _payout(i)
                else
                  MmGroupedList<_Item>(
                    groups: mmGroupRows(_sorted(v.items), switch (_group) {
                      'status' => (i) => (id: i.payout.status, label: _status(i.payout)),
                      'day' => (i) => mmDayGroup(i.payout.requestedAt),
                      _ => (i) => (id: i.shop.id, label: i.shop.name),
                    }),
                    detail: (g) =>
                        '${g.rows.length} retrait${g.rows.length > 1 ? 's' : ''}, '
                        '${mmF(g.rows.fold(0, (a, i) => a + i.payout.amountFcfa))}',
                    leading: _group == 'shop'
                        ? (g) => ShopLogo(name: g.label, path: g.rows.first.shop.logoPath, size: 36)
                        : null,
                    waiting: (g) => g.rows.where((i) => i.payout.open).length,
                    waitingLabel: 'à envoyer',
                    row: _payout,
                  ),
                if (_filter == 'requested' || _filter == 'all') ...[
                  if (v.settlements.isNotEmpty) const MoneyTitle('Règlements à vérifier'),
                  for (final s in v.settlements)
                    _Row(
                      key: ValueKey('settlement-${s.id}'),
                      shop: s.shop,
                      detail: moneyMethodLabel(s.method),
                      method: s.method,
                      amountFcfa: s.amountFcfa,
                      pill: const MmStatusPill(label: 'À vérifier', kind: MmPillKind.warn),
                      onTap: () async {
                        await showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          showDragHandle: true,
                          backgroundColor: MmColors.tile,
                          builder: (_) => _SettlementSheet(settlement: s),
                        );
                        if (mounted) _refresh();
                      },
                    ),
                  if (v.debtors.isNotEmpty) const MoneyTitle('Ils vous doivent'),
                  for (final d in v.debtors)
                    _Row(
                      key: ValueKey('debtor-${d.shop.id}'),
                      shop: d.shop,
                      detail: v.debtLimitFcfa > 0 ? 'Limite ${mmF(v.debtLimitFcfa)}' : d.shop.city,
                      amountFcfa: d.debtFcfa,
                      pill: d.blocked
                          ? const MmStatusPill(label: 'Bloquée', kind: MmPillKind.bad)
                          : d.warned
                          ? const MmStatusPill(label: 'Bientôt bloquée', kind: MmPillKind.warn)
                          : const MmStatusPill(label: 'Ouverte', kind: MmPillKind.ok),
                      onTap: () => _open(AdminShopPage.routeFor(d.shop.id)),
                    ),
                ],
              ],
            ]) ...[w, const SizedBox(height: 12)],
          ],
        ),
      ),
    );
  }

  /// Sous le nom de sa boutique, un retrait se lit par sa date et son moyen (maquette L2-6).
  Widget _payout(_Item i) => _group == 'shop' ? _line(i) : _card(i);

  Widget _line(_Item i) => InkWell(
    key: ValueKey('payout-${i.payout.id}'),
    onTap: () => _open(AdminPayoutPage.routeFor(i.payout.id)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          MobileMoneyLogo(code: i.payout.method, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(moneyMethodLabel(i.payout.method), style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  mmDateTimeShort(i.payout.requestedAt),
                  style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(mmF(i.payout.amountFcfa), style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              if (i.payout.open)
                _left(i.payout.dueAt)
              else
                MmStatusPill(
                  label: _status(i.payout),
                  kind: i.payout.status == 'paid' ? MmPillKind.ok : MmPillKind.bad,
                ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _card(_Item i) => _Row(
    key: ValueKey('payout-${i.payout.id}'),
    shop: i.shop,
    detail: '${moneyMethodLabel(i.payout.method)}, ${mmDateTimeShort(i.payout.requestedAt)}',
    method: i.payout.method,
    amountFcfa: i.payout.amountFcfa,
    pill: i.payout.open ? _left(i.payout.dueAt) : _decided(i.payout),
    onTap: () => _open(AdminPayoutPage.routeFor(i.payout.id)),
  );

  static String _status(SellerPayout p) => switch (p.status) {
    'requested' => 'À envoyer',
    'paid' => 'Envoyé',
    'refused' => 'Refusé',
    _ => 'Annulé',
  };

  /// Sans autre tri, l'ordre du serveur : le plus pressé en premier.
  List<_Item> _sorted(List<_Item> items) => switch (_organized.one('sort', 'due')) {
    'recent' => [...items]..sort((a, b) => b.payout.requestedAt.compareTo(a.payout.requestedAt)),
    'amount' => [...items]..sort((a, b) => b.payout.amountFcfa.compareTo(a.payout.amountFcfa)),
    _ => items,
  };

  Future<void> _organize() async {
    final v = await showMmOrganize(
      context,
      sections: const [
        MmOrganizeSection('group', 'Regrouper par', [
          ('shop', 'Boutique'),
          ('status', 'État'),
          ('day', 'Jour'),
          ('none', 'Aucun'),
        ]),
        MmOrganizeSection('sort', 'Trier', [
          ('due', 'À envoyer d\'abord'),
          ('recent', 'Plus récents'),
          ('amount', 'Montant'),
        ]),
      ],
      value: {
        'group': {'shop'},
        'sort': {'due'},
        ..._organized,
      },
      result: (_) => 'Voir la liste',
    );
    if (v != null && mounted) setState(() => _organized = v);
  }

  static ExportSpec<_Item> _spec(List<_Item> rows) => ExportSpec(
    title: 'Retraits',
    filename: exportName('retraits'),
    totals: true,
    rows: rows,
    columns: [
      ExportColumn('Retrait', (i) => i.payout.number),
      ExportColumn('Boutique', (i) => i.shop.name, width: 22),
      ExportColumn('Demandé', (i) => mmDateTime(i.payout.requestedAt), width: 17),
      ExportColumn('Reçu sur', (i) => moneyMethodLabel(i.payout.method), width: 14),
      ExportColumn('Numéro', (i) => i.payout.phone, width: 15),
      ExportColumn('Au nom de', (i) => i.payout.holder, width: 20),
      ExportColumn('État', (i) => _status(i.payout), width: 12),
      ExportColumn('Référence', (i) => i.payout.reference ?? '', width: 16),
      ExportColumn('Montant (FCFA)', (i) => i.payout.amountFcfa, money: true),
    ],
  );

  static MmStatusPill _left(DateTime due) => MmStatusPill(
    label: timeLeft(due),
    kind: due.isBefore(DateTime.now())
        ? MmPillKind.bad
        : due.difference(DateTime.now()).inHours < 6
        ? MmPillKind.warn
        : MmPillKind.ok,
  );

  static MmStatusPill _decided(SellerPayout p) =>
      MmStatusPill(label: mmDateTime(p.decidedAt!), kind: p.status == 'paid' ? MmPillKind.ok : MmPillKind.bad);
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.shop,
    required this.detail,
    required this.amountFcfa,
    required this.pill,
    required this.onTap,
    this.method,
  });

  final PayoutShop shop;
  final String detail;

  /// Moyen de paiement (logo officiel devant le libellé).
  final String? method;
  final int amountFcfa;
  final Widget pill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MarketCard(
    leading: ShopLogo(name: shop.name, path: shop.logoPath, size: 44),
    onTap: onTap,
    child: Column(
      spacing: 4,
      children: [
        Row(
          children: [
            Expanded(
              child: PeekName(
                shop.name,
                type: PeekType.shop,
                id: shop.id,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            Text(mmF(amountFcfa), style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
        Row(
          children: [
            if (method != null) ...[MobileMoneyLogo(code: method!, size: 20), const SizedBox(width: 6)],
            Expanded(
              child: Text(detail, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
            ),
            const SizedBox(width: 8),
            pill,
          ],
        ),
      ],
    ),
  );
}

/// Capture envoyée par un vendeur pour régler ce qu'il doit.
class _SettlementSheet extends ConsumerStatefulWidget {
  const _SettlementSheet({required this.settlement});

  final PendingSettlement settlement;

  @override
  ConsumerState<_SettlementSheet> createState() => _SettlementSheetState();
}

class _SettlementSheetState extends ConsumerState<_SettlementSheet> {
  late final _amount = TextEditingController(text: mmAmount(widget.settlement.amountFcfa));
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _decide({required bool accept}) async {
    final s = widget.settlement;
    final amount = int.tryParse(_amount.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    if (accept && amount <= 0) return setState(() => _error = 'Indiquez le montant reçu.');
    String? reason;
    if (!accept) {
      reason = await askReason(
        context,
        title: 'Refuser la capture ?',
        message: 'Le vendeur reçoit ce motif et peut envoyer une autre capture.',
        confirm: 'Refuser',
        hint: 'Ex. Paiement introuvable.',
      );
      if (reason == null || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(payoutsAdminRepositoryProvider)
          .decideSettlement(s.id, accept: accept, amountFcfa: accept ? amount : null, reason: reason);
      if (!mounted) return;
      Navigator.pop(context);
      MmToast.show(
        context,
        accept ? 'Règlement enregistré.' : 'Capture refusée ; le vendeur est prévenu.',
        kind: MmBannerKind.success,
      );
    } catch (e) {
      if (mounted) setState(() => _error = mmErrorMessage(e, 'Action impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settlement;
    final image = ref.watch(settlementImageProvider(s.imagePath));
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text('Règlement de ${s.shop.name}', style: Theme.of(context).textTheme.titleLarge),
            Row(
              spacing: 8,
              children: [
                MobileMoneyLogo(code: s.method, size: 24),
                Expanded(
                  child: Text(
                    '${moneyMethodLabel(s.method)}, envoyé le ${mmDateTime(s.createdAt)}',
                    style: const TextStyle(color: MmColors.inkMuted),
                  ),
                ),
              ],
            ),
            MmButton(
              key: const ValueKey('settlement-image'),
              label: image.hasError ? 'Capture indisponible' : 'Voir la capture',
              icon: Icons.image_outlined,
              variant: MmButtonVariant.secondary,
              onPressed: image.value == null
                  ? null
                  : () => showMmImageViewer(context, url: image.value!, title: 'Capture de ${s.shop.name}'),
            ),
            MmTextField(
              key: const ValueKey('settlement-amount'),
              label: 'Montant reçu',
              hint: '',
              controller: _amount,
              keyboardType: TextInputType.number,
              showLabelAbove: true,
            ),
            if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
            MmButton(
              key: const ValueKey('settlement-accept'),
              label: 'J’ai bien reçu l’argent',
              loading: _busy,
              onPressed: () => _decide(accept: true),
            ),
            MmButton(
              key: const ValueKey('settlement-reject'),
              label: 'Refuser',
              variant: MmButtonVariant.danger,
              onPressed: _busy ? null : () => _decide(accept: false),
            ),
          ],
        ),
      ),
    );
  }
}

/// Envoyer un retrait (maquette V3-A-FaireUnVersement).
class AdminPayoutPage extends ConsumerStatefulWidget {
  const AdminPayoutPage({super.key, required this.payoutId});

  static const route = '/admin/retraits/:id';
  static String routeFor(String id) => '/admin/retraits/$id';

  final String payoutId;

  @override
  ConsumerState<AdminPayoutPage> createState() => _AdminPayoutPageState();
}

class _AdminPayoutPageState extends ConsumerState<AdminPayoutPage> {
  final _reference = TextEditingController();
  PickedPhoto? _proof;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(PayoutsAdminRepository r) action, String done) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(ref.read(payoutsAdminRepositoryProvider));
      if (!mounted) return;
      ref
        ..invalidate(adminPayoutsProvider)
        ..invalidate(consoleHeaderProvider);
      MmToast.show(context, done, kind: MmBannerKind.success);
      context.pop();
    } catch (e) {
      if (mounted) setState(() => _error = mmErrorMessage(e, 'Action impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pay(AdminPayout v) async {
    final reference = _reference.text.trim();
    if (reference.isEmpty) return setState(() => _error = 'Indiquez la référence de la transaction.');
    await _run(
      (r) => r.pay(v.payout.id, shopId: v.shop.id, reference: reference, proof: _proof),
      'Retrait enregistré ; le vendeur est prévenu.',
    );
  }

  Future<void> _refuse(AdminPayout v) async {
    final reason = await askReason(
      context,
      title: 'Refuser cette demande de retrait ?',
      message: 'Le vendeur reçoit ce motif. L’argent revient dans son solde.',
      confirm: 'Refuser',
      hint: 'Ex. Le numéro est à un autre nom.',
    );
    if (reason == null || !mounted) return;
    await _run((r) => r.refuse(v.payout.id, reason), 'Demande de retrait refusée ; le vendeur est prévenu.');
  }

  Future<void> _show(Future<String> Function() link, String title) async {
    try {
      final url = await link();
      if (mounted) await showMmImageViewer(context, url: url, title: title);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Image indisponible.'), kind: MmBannerKind.error);
    }
  }

  static String _line(PayoutLine l) => switch (l.kind) {
    'order' => l.cash && l.amountFcfa < 0 ? 'Commission sur espèces, ${l.orderNumber}' : l.orderNumber ?? 'Vente',
    'return' => 'Retour, ${l.orderNumber}',
    'settlement' => 'Règlement du vendeur',
    _ => 'Correction, ${l.orderNumber}',
  };

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('shops.payouts')) {
      return const MarketGate(title: 'Retrait', right: _right, allowed: false, child: SizedBox.shrink());
    }
    final data = ref.watch(adminPayoutProvider(widget.payoutId));
    final v = data.value;
    if (v == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Retrait')),
        body: data.hasError
            ? MmErrorState(
                message: mmErrorMessage(data.error!, 'Chargement impossible.'),
                onRetry: () => ref.invalidate(adminPayoutProvider(widget.payoutId)),
              )
            : const MmListSkeleton(rows: 4, thumbnail: false),
      );
    }
    final p = v.payout;
    return Scaffold(
      appBar: AppBar(title: Text(p.open ? 'Envoyer à ${v.shop.name}' : v.shop.name)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            MoneyHero(
              label: switch (p.status) {
                'requested' => 'À envoyer',
                'paid' => 'Envoyé',
                'refused' => 'Refusé',
                _ => 'Annulé par le vendeur',
              },
              amountFcfa: p.amountFcfa,
              detail: p.open
                  ? 'Au plus tard le ${mmDateTime(p.dueAt)}'
                  : [mmDateTime(p.decidedAt!), if ((v.decidedBy ?? '').isNotEmpty) 'par ${v.decidedBy}'].join(', '),
            ),
            if (!p.open)
              MmTile(
                children: [
                  if (p.reference != null) MarketLine('Référence', p.reference!),
                  if (p.reason != null) MarketLine('Motif', p.reason!),
                  if (v.proofPath != null)
                    MmButton(
                      label: 'Voir la capture',
                      icon: Icons.image_outlined,
                      variant: MmButtonVariant.secondary,
                      onPressed: () => _show(
                        () => ref.read(payoutsAdminRepositoryProvider).signedUrl(v.proofPath!),
                        'Retrait ${p.number}',
                      ),
                    ),
                ],
              ),
            MmTile(
              title: p.open ? 'Envoyer sur' : 'Compte du vendeur',
              icon: Icons.phone_android,
              children: [
                PhoneToCopy(method: p.method, holder: p.holder, number: localPhone(p.phone)),
                if (p.open) ...[
                  const Divider(height: 1, color: MmColors.border),
                  Text(
                    v.identity.isEmpty
                        ? 'Pas de pièce d’identité envoyée.'
                        : 'Le nom doit être celui de la pièce d’identité.',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (v.identity.isNotEmpty)
                    v.canVerify
                        ? Row(
                            spacing: 10,
                            children: [
                              for (final d in v.identity)
                                Expanded(
                                  child: MmButton(
                                    key: ValueKey('identity-${d.label}'),
                                    label: d.label,
                                    icon: Icons.badge_outlined,
                                    variant: MmButtonVariant.secondary,
                                    onPressed: () => _show(
                                      () => ref.read(marketAdminRepositoryProvider).openDocument(d.id),
                                      'Pièce d’identité, ${d.label.toLowerCase()}',
                                    ),
                                  ),
                                ),
                            ],
                          )
                        : const Text(
                            'L’ouvrir demande le droit de contrôler les pièces des vendeurs.',
                            style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                          ),
                ],
              ],
            ),
            MmTile(
              title: 'D’où vient l’argent',
              icon: Icons.account_balance_wallet_outlined,
              children: [
                if (v.carriedFcfa != 0)
                  AmountLine(v.carriedFcfa > 0 ? 'Solde précédent' : 'Déjà retiré ou dû', v.carriedFcfa),
                for (final l in v.lines) AmountLine(_line(l), l.amountFcfa),
                if (v.leftFcfa != 0) AmountLine('Laissé par le vendeur', -v.leftFcfa),
                const Divider(height: 1, color: MmColors.border),
                AmountLine('Total', p.amountFcfa, strong: true),
              ],
            ),
            if (p.open && !v.ownShop)
              MmTile(
                title: 'Après l’envoi',
                icon: Icons.check,
                children: [
                  MmTextField(
                    key: const ValueKey('payout-reference'),
                    label: 'Référence de la transaction',
                    hint: 'Écrite dans le SMS de l’opérateur',
                    controller: _reference,
                    showLabelAbove: true,
                  ),
                  MmButton(
                    key: const ValueKey('payout-proof'),
                    label: _proof == null ? 'Joindre la capture' : 'Capture ajoutée, changer',
                    icon: _proof == null ? Icons.photo_camera_outlined : Icons.check_circle_outline,
                    variant: MmButtonVariant.secondary,
                    onPressed: _busy
                        ? null
                        : () async {
                            final x = await pickShopPhoto(context, ref, 'Capture de l’envoi');
                            if (x != null && mounted) setState(() => _proof = x);
                          },
                  ),
                ],
              ),
            if (p.open && v.ownShop)
              const MmBanner(
                kind: MmBannerKind.info,
                message: 'C’est votre boutique : une autre personne de l’équipe doit envoyer ce retrait.',
              ),
          ],
        ),
      ),
      bottomNavigationBar: !p.open || v.ownShop
          ? null
          : MmActionBar(
              children: [
                if (_error != null) ...[
                  MmBanner(kind: MmBannerKind.error, message: _error!),
                  const SizedBox(height: 10),
                ],
                Row(
                  spacing: 10,
                  children: [
                    MmButton(
                      key: const ValueKey('payout-refuse'),
                      label: 'Refuser',
                      variant: MmButtonVariant.danger,
                      expand: false,
                      onPressed: _busy ? null : () => _refuse(v),
                    ),
                    Expanded(
                      child: MmButton(
                        key: const ValueKey('payout-paid'),
                        label: 'Marquer comme envoyé',
                        loading: _busy,
                        onPressed: () => _pay(v),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}
