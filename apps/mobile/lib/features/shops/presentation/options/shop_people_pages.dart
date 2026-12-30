import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/format/date_time.dart';
import '../../../../design_system/components/mm_tabs.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../exports/export_document.dart';
import '../../../exports/export_widgets.dart' show ExportAction;
import '../../../orders/presentation/admin/console_v3_widgets.dart' show InitialsAvatar;
import '../../../orders/presentation/order_parts.dart' show mmF;
import '../../admin/market_widgets.dart' show MarketThumb;
import '../../shop_options.dart';
import 'option_parts.dart';

const _muted = TextStyle(fontSize: 13, color: MmColors.inkMuted);

/// Avis des clients : lire et répondre (maquette L4-12).
class ShopReviewsPage extends ConsumerStatefulWidget {
  const ShopReviewsPage({super.key});

  static const route = '/ma-boutique/avis';

  @override
  ConsumerState<ShopReviewsPage> createState() => _ShopReviewsPageState();
}

class _ShopReviewsPageState extends ConsumerState<ShopReviewsPage> {
  String? _filter;

  /// Avis dont la réponse s'écrit.
  String? _open;
  final _text = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send(String id, String? text) async {
    setState(() => _busy = true);
    final ok = await runOption(
      context,
      ref,
      () => ref.read(shopOptionsRepositoryProvider).reply(id, text),
      text == null ? 'Réponse supprimée.' : 'Réponse publiée.',
    );
    ref.invalidate(myShopReviewsProvider);
    if (mounted) {
      setState(() {
        _busy = false;
        if (ok) _open = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // À l'ouverture : ceux qui attendent une réponse, s'il y en a.
    final waiting = ref.watch(shopOptionsProvider).value?.unanswered;
    final filter = _filter ?? ((waiting ?? 0) > 0 ? 'unanswered' : 'all');
    return Scaffold(
      appBar: AppBar(title: const Text('Avis')),
      body: OptionBody(
        value: ref.watch(myShopReviewsProvider(filter)),
        retry: () => ref.invalidate(myShopReviewsProvider(filter)),
        builder: (r) => MmTabList(
          children: [
            MmPanel(
              children: [
                Row(
                  children: [
                    Text(
                      r.rating == null ? 'Aucun avis' : '${r.rating}'.replaceAll('.', ','),
                      style: TextStyle(
                        fontFamily: MmFonts.heading,
                        fontSize: r.rating == null ? 20 : 34,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 14),
                    if (r.rating != null)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Stars(r.rating!.round()),
                            Text('${r.counts['all'] ?? 0} avis sur vos articles', style: _muted),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  for (final (id, label) in const [
                    ('unanswered', 'Sans réponse'),
                    ('all', 'Tous'),
                    ('low', 'Notes basses'),
                    ('photos', 'Avec photos'),
                  ])
                    ChoiceChip(
                      key: ValueKey('reviews-$id'),
                      label: Text('$label ${r.counts[id] ?? 0}'),
                      selected: filter == id,
                      onSelected: (_) => setState(() => _filter = id),
                    ),
                ],
              ),
            ),
            if (r.items.isEmpty)
              MmPanel(
                children: [
                  Text(
                    filter == 'unanswered' ? 'Vous avez répondu à tous vos avis.' : 'Aucun avis ici.',
                    style: _muted,
                  ),
                ],
              )
            else
              MmPanel(
                children: [
                  for (final (i, x) in r.items.indexed)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        border: i == 0 ? null : const Border(top: BorderSide(color: MmColors.border)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MarketThumb(path: x.thumb, size: 46),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _Stars(x.rating),
                                Text(x.product, style: const TextStyle(fontWeight: FontWeight.w600)),
                                if (x.comment != null) Text(x.comment!),
                                Text('${x.author}, ${mmDateTime(x.at)}', style: _muted),
                                if (x.reply != null)
                                  Container(
                                    margin: const EdgeInsets.only(top: 8),
                                    padding: const EdgeInsets.only(left: 10),
                                    decoration: const BoxDecoration(
                                      border: Border(left: BorderSide(color: MmColors.primary, width: 3)),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(x.reply!),
                                        Text(x.byBurkiBuy ? 'Réponse de BurkiBuy' : 'Votre réponse', style: _muted),
                                      ],
                                    ),
                                  ),
                                if (_open == x.id) ...[
                                  const SizedBox(height: 10),
                                  TextField(
                                    key: const ValueKey('reply-text'),
                                    controller: _text,
                                    autofocus: true,
                                    maxLength: 500,
                                    minLines: 3,
                                    maxLines: 6,
                                    decoration: const InputDecoration(labelText: 'Votre réponse, visible de tous'),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    spacing: 8,
                                    children: [
                                      TextButton(
                                        onPressed: () => setState(() => _open = null),
                                        child: const Text('Annuler'),
                                      ),
                                      FilledButton(
                                        key: const ValueKey('reply-send'),
                                        onPressed: _busy || _text.text.trim().isEmpty
                                            ? null
                                            : () => _send(x.id, _text.text),
                                        child: const Text('Répondre'),
                                      ),
                                    ],
                                  ),
                                ] else if (r.canReply && !x.byBurkiBuy)
                                  Row(
                                    children: [
                                      TextButton(
                                        key: ValueKey('reply-${x.id}'),
                                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                                        onPressed: () => setState(() {
                                          _open = x.id;
                                          _text.text = x.reply ?? '';
                                        }),
                                        child: Text(x.reply == null ? 'Répondre' : 'Modifier'),
                                      ),
                                      if (x.reply != null)
                                        TextButton(
                                          style: TextButton.styleFrom(foregroundColor: MmColors.error),
                                          onPressed: _busy ? null : () => _send(x.id, null),
                                          child: const Text('Supprimer'),
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Stars extends StatelessWidget {
  const _Stars(this.n);

  final int n;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$n sur 5',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var k = 1; k <= 5; k++)
          Icon(k <= n ? Icons.star_rounded : Icons.star_outline_rounded, size: 17, color: MmColors.rating),
      ],
    ),
  );
}

/// Mes clients, sans numéro (maquette L4-14).
class ShopCustomersPage extends ConsumerStatefulWidget {
  const ShopCustomersPage({super.key});

  static const route = '/ma-boutique/clients';

  @override
  ConsumerState<ShopCustomersPage> createState() => _ShopCustomersPageState();
}

class _ShopCustomersPageState extends ConsumerState<ShopCustomersPage> {
  String _q = '';
  String _sort = 'amount';
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  static ExportSpec<ShopCustomer> _spec(List<ShopCustomer> rows) => ExportSpec(
    title: 'Mes clients',
    filename: exportName('mes-clients'),
    rows: rows,
    columns: [
      ExportColumn('Client', (c) => c.name, width: 22),
      ExportColumn('Ville', (c) => c.city ?? '', width: 18),
      ExportColumn('Commandes', (c) => c.orders, width: 12),
      ExportColumn('Achats', (c) => c.spentFcfa, width: 14, money: true),
      ExportColumn('Dernière commande', (c) => mmDateTime(c.lastAt), width: 18),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final f = (search: _q, sort: _sort);
    final value = ref.watch(myShopCustomersProvider(f));
    final list = value.value?.items ?? const <ShopCustomer>[];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mes clients'),
        actions: [if (list.isNotEmpty) ExportAction<ShopCustomer>(load: () async => _spec(list))],
      ),
      body: Column(
        children: [
          Container(
            color: MmColors.tile,
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('customers-search'),
                    decoration: const InputDecoration(hintText: 'Prénom ou ville', prefixIcon: Icon(Icons.search)),
                    onChanged: (v) {
                      _debounce?.cancel();
                      _debounce = Timer(const Duration(milliseconds: 350), () => setState(() => _q = v));
                    },
                  ),
                ),
                PopupMenuButton<String>(
                  key: const ValueKey('customers-sort'),
                  tooltip: 'Trier',
                  icon: const Icon(Icons.sort),
                  initialValue: _sort,
                  onSelected: (s) => setState(() => _sort = s),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'amount', child: Text('Plus gros achats')),
                    PopupMenuItem(value: 'orders', child: Text('Plus de commandes')),
                    PopupMenuItem(value: 'recent', child: Text('Plus récents')),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: OptionBody(
              value: value,
              retry: () => ref.invalidate(myShopCustomersProvider(f)),
              builder: (c) => MmTabList(
                children: [
                  MmPanel(
                    children: [
                      MmFigures([
                        (label: 'clients', value: '${c.total}'),
                        (label: 'déjà revenus', value: '${c.returning}'),
                        (label: 'panier moyen', value: mmF(c.basketFcfa)),
                      ]),
                    ],
                  ),
                  MmPanel(
                    children: [
                      for (final (i, x) in c.items.indexed)
                        MmPanelRow(
                          divider: i > 0,
                          leading: InitialsAvatar(name: x.name, size: 40),
                          title: Wrap(
                            spacing: 6,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(x.name),
                              if (x.loyal) const MmStatusPill(label: 'Fidèle', kind: MmPillKind.ok),
                            ],
                          ),
                          subtitle: [?x.city, '${x.orders} commande${x.orders > 1 ? 's' : ''}'].join(', '),
                          trailing: Text(mmF(x.spentFcfa), style: const TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      if (c.items.isEmpty)
                        Text(
                          _q.isEmpty
                              ? 'Vos clients apparaîtront ici après leur première commande.'
                              : 'Aucun client trouvé.',
                          style: _muted,
                        ),
                    ],
                  ),
                  const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      Icon(Icons.lock_outline, size: 20, color: MmColors.inkMuted),
                      Expanded(
                        child: Text(
                          'Le numéro d’un client apparaît seulement dans sa commande, pour la livraison.',
                          style: _muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
