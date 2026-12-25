import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/date_time.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_button.dart';
import '../../design_system/components/mm_tile.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import '../orders/presentation/order_parts.dart' show PartNotice, mmF;
import '../shops/admin/market_widgets.dart' show MarketChip, MarketLine, askReason;
import '../shops/presentation/shop_widgets.dart' show ShopNote;
import 'return_widgets.dart';
import 'returns.dart';

String _tabOf(ReturnInfo r) => r.stage == ReturnStage.shop ? 'to_answer' : (r.stage.finished ? 'done' : 'open');

/// Retours de ma boutique (maquette V-Retours).
class SellerReturnsPage extends ConsumerStatefulWidget {
  const SellerReturnsPage({super.key});

  static const route = '/ma-boutique/retours';

  @override
  ConsumerState<SellerReturnsPage> createState() => _SellerReturnsPageState();
}

class _SellerReturnsPageState extends ConsumerState<SellerReturnsPage> {
  String _tab = 'to_answer';

  static const _tabs = [
    ('to_answer', 'À répondre', 'Aucun retour à traiter'),
    ('open', 'En cours', 'Aucun retour en cours'),
    ('done', 'Terminés', 'Aucun retour terminé'),
  ];

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(shopReturnsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Retours')),
      body: switch (list) {
        AsyncValue(value: final l?) => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(shopReturnsProvider.future).then((_) {}, onError: (_) {}),
          child: ListView(padding: const EdgeInsets.all(MmSizes.pageGutter), children: _content(l)),
        ),
        AsyncError(:final error) => MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(shopReturnsProvider),
        ),
        _ => const MmListSkeleton(rows: 4),
      },
    );
  }

  List<Widget> _content(ReturnList l) {
    final shown = l.items.where((r) => _tabOf(r) == _tab).toList();
    // Sous « À répondre », les retours en cours restent à portée de main.
    final others = _tab == 'to_answer' ? l.items.where((r) => _tabOf(r) == 'open').toList() : const <ReturnInfo>[];
    Widget row(ReturnInfo r) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ReturnRow(
        r,
        status: shopStatus(r),
        subtitle: [r.orderNumber, ?r.customer].join(', '),
        detail: 'Il demande ${r.refund ? 'un remboursement' : 'un échange'}',
        onTap: () async {
          await context.push(SellerReturnPage.routeFor(r.id));
          ref.invalidate(shopReturnsProvider);
        },
      ),
    );
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (id, label, _) in _tabs)
            MarketChip(
              key: ValueKey('tab-$id'),
              label: '$label ${l.count(id)}',
              selected: _tab == id,
              onSelected: () => setState(() => _tab = id),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (_tab == 'to_answer' && shown.isNotEmpty) ...[
        PartNotice(
          icon: Icons.schedule,
          text: 'Sans réponse en ${l.sellerHours} h, BurkiBuy décide à votre place.',
          kind: MmPillKind.warn,
        ),
        const SizedBox(height: 12),
      ],
      if (shown.isEmpty)
        MmEmptyState(icon: Icons.assignment_return_outlined, title: _tabs.firstWhere((t) => t.$1 == _tab).$3),
      for (final r in shown) row(r),
      if (others.isNotEmpty) ...[
        const Padding(
          padding: EdgeInsets.fromLTRB(0, 6, 0, 10),
          child: Text(
            'En cours',
            style: TextStyle(fontFamily: MmFonts.heading, fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        for (final r in others) row(r),
      ],
    ];
  }
}

/// Répondre à un retour, puis le mener à bout (maquettes V-Retour et V-RetourSuite).
class SellerReturnPage extends ConsumerStatefulWidget {
  const SellerReturnPage({super.key, required this.id});

  static const route = '/ma-boutique/retours/:id';
  static String routeFor(String id) => '/ma-boutique/retours/$id';

  final String id;

  @override
  ConsumerState<SellerReturnPage> createState() => _SellerReturnPageState();
}

class _SellerReturnPageState extends ConsumerState<SellerReturnPage> {
  final _note = TextEditingController();
  bool _accept = true;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(ReturnsRepository) action, String done) async {
    setState(() => _busy = true);
    try {
      await action(ref.read(returnsRepositoryProvider));
      if (mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
    } finally {
      ref
        ..invalidate(shopReturnProvider(widget.id))
        ..invalidate(shopReturnsProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _answer() async {
    final note = _note.text.trim();
    if (note.isEmpty) {
      MmToast.show(
        context,
        _accept ? 'Dites au client comment vous rendre l’article.' : 'Indiquez la raison du refus.',
        kind: MmBannerKind.warning,
      );
      return;
    }
    await _run(
      (repo) => repo.answer(widget.id, accept: _accept, note: note),
      'Réponse envoyée. Le client est prévenu.',
    );
  }

  Future<void> _received(ReturnInfo r) async {
    final restock = await showDialog<bool>(context: context, builder: (_) => const _ReceivedDialog());
    if (restock == null) return;
    await _run((repo) => repo.step(r.id, 'received', restock: restock), 'Article reçu. Le client est prévenu.');
  }

  Future<void> _finish(ReturnInfo r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(r.refund ? 'Vous avez rendu ${mmF(r.refundFcfa)} ?' : 'L’échange est fait ?'),
        content: const Text('Le client est prévenu et le retour est terminé.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
          TextButton(
            key: const ValueKey('finish-confirm'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(r.refund ? 'Oui, c’est rendu' : 'Oui, c’est fait'),
          ),
        ],
      ),
    );
    if (ok ?? false) {
      await _run(
        (repo) => repo.step(r.id, r.refund ? 'refunded' : 'exchanged'),
        'Retour terminé. Le client est prévenu.',
      );
    }
  }

  Future<void> _problem(ReturnInfo r) async {
    final note = await askReason(
      context,
      title: 'Quel est le problème ?',
      message: 'BurkiBuy lit votre message et décide.',
      confirm: 'Envoyer à BurkiBuy',
      hint: 'Ex. La robe est tachée.',
    );
    if (note != null) {
      await _run((repo) => repo.step(r.id, 'problem', note: note), 'BurkiBuy est prévenu et décide.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(shopReturnProvider(widget.id));
    final r = value.value;
    return Scaffold(
      appBar: AppBar(
        title: Text(r == null || r.stage == ReturnStage.shop ? 'Répondre au retour' : 'Retour ${r.orderNumber}'),
      ),
      bottomNavigationBar: r == null ? null : _actions(r),
      body: r != null
          ? RefreshIndicator(
              color: MmColors.primary,
              onRefresh: () => ref.refresh(shopReturnProvider(widget.id).future).then((_) {}, onError: (_) {}),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(MmSizes.pageGutter),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: _content(r)),
              ),
            )
          : value.hasError
          ? MmErrorState(
              message: mmErrorMessage(value.error!, 'Chargement impossible.'),
              offline: mmIsOffline(value.error!),
              onRetry: () => ref.invalidate(shopReturnProvider(widget.id)),
            )
          : const MmListSkeleton(rows: 4),
    );
  }

  Widget? _actions(ReturnInfo r) {
    final mine = r.stage == ReturnStage.toExchange || (r.stage == ReturnStage.toRefund && r.refundByShop);
    if (r.stage == ReturnStage.shop) {
      return MmActionBar(
        children: [
          MmButton(key: const ValueKey('answer-send'), label: 'Envoyer ma réponse', loading: _busy, onPressed: _answer),
        ],
      );
    }
    if (r.stage != ReturnStage.toReceive && !mine) return null;
    return MmActionBar(
      children: [
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: MmButton(
                key: const ValueKey('return-problem'),
                label: r.stage == ReturnStage.toReceive ? 'Article abîmé' : 'Un problème',
                variant: MmButtonVariant.secondary,
                onPressed: _busy ? null : () => _problem(r),
              ),
            ),
            Expanded(
              child: MmButton(
                key: const ValueKey('return-next'),
                label: r.stage == ReturnStage.toReceive ? 'Article reçu' : (r.refund ? 'Argent rendu' : 'Échange fait'),
                loading: _busy,
                onPressed: () => r.stage == ReturnStage.toReceive ? _received(r) : _finish(r),
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _content(ReturnInfo r) {
    final status = shopStatus(r);
    final who = r.customer ?? 'Le client';
    final due = r.dueAt;
    String dueLabel(DateTime d) {
      final now = DateTime.now();
      if (DateUtils.isSameDay(d.toLocal(), now)) return 'Répondez avant ${mmTime(d)}';
      if (DateUtils.isSameDay(d.toLocal(), now.add(const Duration(days: 1)))) {
        return 'Répondez avant demain, ${mmTime(d)}';
      }
      return 'Répondez avant le ${mmDateTime(d)}';
    }

    return [
      switch (r.stage) {
        ReturnStage.shop => ReturnHero(
          title: due == null ? 'Répondez au client' : dueLabel(due),
          text: 'Demande de $who, ${mmDateTime(r.createdAt)}',
        ),
        ReturnStage.toReceive => ReturnHero(
          title: 'L’article revient chez vous',
          text: 'Accepté le ${r.decidedAt == null ? '' : mmDateTime(r.decidedAt!)}. $who vous le rend.',
          child: _contact(r),
        ),
        ReturnStage.toRefund => ReturnHero(
          title: r.refundByShop ? 'Rendez ${mmF(r.refundFcfa)} au client' : 'BurkiBuy rembourse le client',
          text: r.refundByShop
              ? 'Il vous avait payé en espèces. La commission est annulée.'
              : 'Vous n’avez plus rien à faire.',
          child: r.refundByShop ? _contact(r) : null,
        ),
        ReturnStage.toExchange => ReturnHero(
          title: 'Remettez le nouvel article',
          text: 'L’article rendu est bien arrivé.',
          child: _contact(r),
        ),
        ReturnStage.team => const ReturnHero(
          title: 'BurkiBuy décide',
          text: 'Nous lisons les réponses. L’argent de cette vente reste bloqué en attendant.',
        ),
        ReturnStage.refused => ReturnHero(
          title: 'Retour refusé',
          text:
              'Le client peut demander l’avis de BurkiBuy jusqu’au ${mmDateTime(r.contestUntil ?? r.createdAt)}. '
              'L’argent de cette vente reste bloqué en attendant.',
        ),
        ReturnStage.rejected => const ReturnHero(title: 'Retour refusé', text: 'L’argent de la vente vous revient.'),
        ReturnStage.closed => ReturnHero(
          title: 'Retour terminé',
          text: r.closedAt == null ? null : 'Le ${mmDateTime(r.closedAt!)}',
        ),
      },
      MmTile(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: ReturnItem(r)),
              MmStatusPill(label: status.label, kind: status.kind),
            ],
          ),
          const Divider(height: 1, color: MmColors.border),
          MarketLine('Commande', r.orderNumber),
          MarketLine('Motif', returnReasons[r.reason] ?? ''),
          MarketLine('Il demande', r.refund ? 'Un remboursement' : 'Un échange'),
          if (r.deliveredAt != null) MarketLine('Commande livrée', mmDateTime(r.deliveredAt!)),
          ReturnThread(r.thread, names: const {'shop': 'Vous'}),
        ],
      ),
      if (r.stage == ReturnStage.shop) ...[
        MmTile(
          title: 'Votre réponse',
          icon: Icons.assignment_return_outlined,
          children: [
            ReturnChoice(
              accept: _accept,
              onChanged: (v) => setState(() => _accept = v),
              yes: ('J’accepte', 'Le client vous rend l’article'),
              no: ('Je refuse', 'Le client peut demander l’avis de BurkiBuy'),
            ),
            Text(
              _accept ? 'Comment vous rendre l’article ?' : 'Pourquoi refusez-vous ?',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            TextField(
              key: const ValueKey('answer-note'),
              controller: _note,
              maxLines: 3,
              maxLength: 500,
              decoration: InputDecoration(
                counterText: '',
                hintText: _accept
                    ? 'Ex. Apportez-le à la boutique, près du marché, de 9 h à 18 h.'
                    : 'Ex. L’article a été porté.',
              ),
            ),
            if (_accept && r.clientPays)
              const ShopNote(
                icon: Icons.local_shipping_outlined,
                text: 'Le transport de l’article rendu est à la charge du client.',
              ),
          ],
        ),
        if (_accept && r.refund)
          MmTile(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.account_balance_wallet_outlined, color: MmColors.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.refundByShop
                              ? '${mmF(r.refundFcfa)} à rendre au client'
                              : '${mmF(r.refundFcfa)} retirés de cette vente',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          r.refundByShop
                              ? 'Vous avez encaissé cette vente en espèces. La commission est annulée.'
                              : 'Le client a payé par mobile money : BurkiBuy le rembourse. La commission est annulée.',
                          style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
      ],
      if (r.stage.active || r.stage == ReturnStage.closed)
        MmTile(
          title: 'Ce qu’il reste à faire',
          icon: Icons.assignment_return_outlined,
          children: [ReturnSteps(r, forShop: true)],
        ),
    ];
  }

  Widget? _contact(ReturnInfo r) {
    final phone = r.phone;
    if (phone == null) return null;
    Future<void> launch(Uri uri) async {
      final ok = await ref.read(externalLinkLauncherProvider)(uri);
      if (!ok && mounted) MmToast.show(context, 'Numéro du client : $phone', kind: MmBannerKind.warning);
    }

    final style = FilledButton.styleFrom(
      backgroundColor: MmColors.tile,
      foregroundColor: MmColors.ink,
      minimumSize: const Size.fromHeight(46),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
    );
    return Row(
      spacing: 10,
      children: [
        Expanded(
          child: FilledButton.icon(
            style: style,
            onPressed: () => launch(Uri(scheme: 'tel', path: phone)),
            icon: const Icon(Icons.call_outlined, size: 20),
            label: const Text('Appeler'),
          ),
        ),
        Expanded(
          child: FilledButton.icon(
            style: style,
            onPressed: () => launch(
              Uri.https('wa.me', '/${phone.replaceAll('+', '')}', {
                'text': 'Bonjour, je vous écris au sujet du retour de votre commande ${r.orderNumber} sur BurkiBuy.',
              }),
            ),
            icon: const Icon(Icons.chat_outlined, size: 20),
            label: const Text('WhatsApp'),
          ),
        ),
      ],
    );
  }
}

class _ReceivedDialog extends StatefulWidget {
  const _ReceivedDialog();

  @override
  State<_ReceivedDialog> createState() => _ReceivedDialogState();
}

class _ReceivedDialogState extends State<_ReceivedDialog> {
  bool _restock = true;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Article reçu ?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Le client est prévenu que son article est bien revenu.'),
        SwitchListTile(
          key: const ValueKey('restock'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Le remettre en stock'),
          subtitle: const Text('Coupez s’il n’est plus vendable.'),
          value: _restock,
          activeTrackColor: MmColors.success,
          onChanged: (v) => setState(() => _restock = v),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      TextButton(
        key: const ValueKey('received-confirm'),
        onPressed: () => Navigator.pop(context, _restock),
        child: const Text('Article reçu'),
      ),
    ],
  );
}
