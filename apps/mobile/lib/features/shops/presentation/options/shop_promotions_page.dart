import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/format/date_time.dart';
import '../../../../design_system/components/mm_tabs.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../banners/banner_editor.dart' show pickMoment;
import '../../../orders/presentation/order_parts.dart' show mmF;
import '../../admin/market_widgets.dart' show MarketThumb;
import '../../shop_options.dart';
import '../../shops.dart';
import 'option_parts.dart';
import '../../../offers/offers.dart';
import '../../../offers/offers_pages.dart' show SeasonPicker;

/// Prix après réduction, arrondi aux 5 F comme le fait la base.
int promoPrice(int price, String kind, int value) {
  final p = kind == 'percent' ? price * (100 - value) / 100 : (price - value).toDouble();
  return p <= 0 ? 0 : (p / 5).floor() * 5;
}

/// Promotions de la boutique : en cours, à venir, terminées.
class ShopPromotionsPage extends ConsumerWidget {
  const ShopPromotionsPage({super.key});

  static const route = '/ma-boutique/promotions';

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Promotions')),
    body: OptionBody(
      value: ref.watch(shopPromotionsProvider),
      retry: () => ref.invalidate(shopPromotionsProvider),
      builder: (list) => Column(
        children: [
          Expanded(
            child: list.isEmpty
                ? const MmEmptyState(
                    icon: Icons.percent_rounded,
                    title: 'Aucune promotion',
                    message: 'Baissez le prix de plusieurs articles en une fois, avec une date de fin.',
                  )
                : MmTabList(
                    children: [
                      for (final p in list)
                        MmPanel(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    discountLabel(p.kind, p.value, mmF),
                                    style: const TextStyle(
                                      fontFamily: MmFonts.heading,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                switch (p.state) {
                                  'active' => const MmStatusPill(label: 'En cours', kind: MmPillKind.ok),
                                  'scheduled' => const MmStatusPill(label: 'À venir', kind: MmPillKind.info),
                                  _ => const MmStatusPill(label: 'Terminée', kind: MmPillKind.mute),
                                },
                              ],
                            ),
                            Text(
                              'Du ${mmDateTime(p.startsAt)}${p.endsAt == null ? '' : '\nau ${mmDateTime(p.endsAt!)}'}',
                              style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                            ),
                            const SizedBox(height: 6),
                            Text(p.products.map((x) => x.name).join(', ')),
                            if (p.state != 'ended')
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton(
                                  key: ValueKey('promo-end-${p.id}'),
                                  style: TextButton.styleFrom(
                                    foregroundColor: MmColors.error,
                                    padding: EdgeInsets.zero,
                                  ),
                                  onPressed: () async {
                                    if (!await confirmOption(
                                          context,
                                          'Arrêter cette promotion ?',
                                          'Les articles reprennent leur prix tout de suite.',
                                          'Arrêter',
                                        ) ||
                                        !context.mounted) {
                                      return;
                                    }
                                    await runOption(
                                      context,
                                      ref,
                                      () => ref.read(shopOptionsRepositoryProvider).endPromotion(p.id),
                                      'Promotion arrêtée.',
                                    );
                                    ref
                                      ..invalidate(shopPromotionsProvider)
                                      ..invalidate(myShopProductsProvider);
                                  },
                                  child: const Text('Arrêter la promotion'),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
          ),
          BottomAction(
            key: const ValueKey('promo-new'),
            label: 'Nouvelle promotion',
            icon: Icons.add,
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NewPromotionPage())),
          ),
        ],
      ),
    ),
  );
}

/// Une réduction pour plusieurs articles (maquette L4-11).
class NewPromotionPage extends ConsumerStatefulWidget {
  const NewPromotionPage({super.key});

  @override
  ConsumerState<NewPromotionPage> createState() => _NewPromotionPageState();
}

class _NewPromotionPageState extends ConsumerState<NewPromotionPage> {
  String _kind = 'percent';
  int _value = 20;
  SeasonSale? _season;
  DateTime? _from;
  late DateTime _to;
  final _picked = <String>{};
  String? _category;
  String _q = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _to = DateTime(n.year, n.month, n.day + 7, 23, 59);
  }

  Future<void> _other() async {
    final r = await showDialog<(String, int)>(context: context, builder: (_) => const _ValueDialog());
    if (r != null && mounted) {
      setState(() {
        _kind = r.$1;
        _value = r.$2;
      });
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    var n = 0;
    final ok = await runOption(
      context,
      ref,
      () async => n = await ref
          .read(shopOptionsRepositoryProvider)
          .createPromotion(
            kind: _kind,
            value: _value,
            productIds: _picked.toList(),
            startsAt: _from,
            endsAt: _to,
            seasonId: _season?.id,
          ),
      _from == null ? 'Promotion en ligne.' : 'Promotion programmée.',
    );
    ref
      ..invalidate(shopPromotionsProvider)
      ..invalidate(myShopProductsProvider);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok && n > 0) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(myShopProductsProvider((filter: 'all', search: '', sort: 'recent')));
    final items = [
      for (final p in all.value?.items ?? const <SellerProduct>[])
        if (p.priceFcfa != null && p.state != 'withdrawn') p,
    ];
    final categories = {for (final p in items) ?p.category}.toList()..sort();
    final shown = [
      for (final p in items)
        if ((_category == null || p.category == _category) && p.name.toLowerCase().contains(_q.trim().toLowerCase())) p,
    ];
    final usual = _kind == 'percent' && const {10, 20, 30}.contains(_value);
    final n = _picked.length;
    Widget moment(String key, String label, DateTime? at, String empty, ValueChanged<DateTime> set) => InkWell(
      key: ValueKey(key),
      onTap: () async {
        final d = await pickMoment(context, initial: at);
        if (d != null && mounted) setState(() => set(d));
      },
      child: InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: Text(at == null ? empty : mmDateTimeShort(at).replaceFirst(' · ', ' à ')),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Nouvelle promotion')),
      body: Column(
        children: [
          Expanded(
            child: MmTabList(
              children: [
                MmPanel(
                  children: [
                    SeasonPicker(
                      value: _season,
                      onChanged: (s) => setState(() {
                        _season = s;
                        if (s == null) return;
                        _from = s.startsAt.isAfter(DateTime.now()) ? s.startsAt : null;
                        _to = s.endsAt;
                      }),
                    ),
                    const Text('Réduction', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final v in const [10, 20, 30])
                          ChoiceChip(
                            label: Text('−$v %'),
                            selected: _kind == 'percent' && _value == v,
                            onSelected: (_) => setState(() {
                              _kind = 'percent';
                              _value = v;
                            }),
                          ),
                        ChoiceChip(
                          key: const ValueKey('promo-other'),
                          label: Text(usual ? 'Autre…' : discountLabel(_kind, _value, mmF)),
                          selected: !usual,
                          onSelected: (_) => _other(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 14,
                      children: [
                        moment('promo-from', 'Du', _from, 'Maintenant', (d) => _from = d),
                        moment('promo-to', 'Au', _to, '', (d) => _to = d),
                      ],
                    ),
                  ],
                ),
                MmPanel(
                  title: 'Articles',
                  trailing: Text(
                    n == 0 ? 'Aucun choisi' : '$n choisi${n > 1 ? 's' : ''}',
                    style: const TextStyle(color: MmColors.inkMuted),
                  ),
                  children: [
                    TextField(
                      key: const ValueKey('promo-search'),
                      decoration: const InputDecoration(
                        hintText: 'Chercher un article',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (v) => setState(() => _q = v),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('Tous'),
                            selected: _category == null,
                            onSelected: (_) => setState(() => _category = null),
                          ),
                          for (final c in categories)
                            ChoiceChip(
                              label: Text(c),
                              selected: _category == c,
                              onSelected: (_) => setState(() => _category = c),
                            ),
                        ],
                      ),
                    ),
                    if (shown.length > 1)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          key: const ValueKey('promo-all'),
                          onPressed: () => setState(
                            () => shown.every((p) => _picked.contains(p.id))
                                ? _picked.removeAll(shown.map((p) => p.id))
                                : _picked.addAll(shown.map((p) => p.id)),
                          ),
                          child: Text(
                            shown.every((p) => _picked.contains(p.id))
                                ? 'Tout désélectionner'
                                : 'Sélectionner ces ${shown.length} articles',
                          ),
                        ),
                      ),
                    if (all.isLoading && items.isEmpty) const MmSkeleton(height: 60, radius: 12),
                    for (final p in shown) _line(p),
                  ],
                ),
              ],
            ),
          ),
          BottomAction(
            key: const ValueKey('promo-save'),
            label: n == 0 ? 'Choisissez des articles' : 'Mettre $n article${n > 1 ? 's' : ''} en promotion',
            loading: _busy,
            onPressed: n == 0 ? null : _save,
          ),
        ],
      ),
    );
  }

  Widget _line(SellerProduct p) {
    final on = _picked.contains(p.id);
    final after = promoPrice(p.priceFcfa!, _kind, _value);
    final valid = after > 0 && after < p.priceFcfa!;
    return CheckboxListTile(
      key: ValueKey('promo-product-${p.id}'),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      activeColor: MmColors.primary,
      value: on,
      onChanged: valid ? (v) => setState(() => v! ? _picked.add(p.id) : _picked.remove(p.id)) : null,
      secondary: MarketThumb(path: p.thumbPath, size: 46),
      title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5)),
      subtitle: !valid
          ? Text('${mmF(p.priceFcfa!)}, réduction trop forte')
          : Text.rich(
              TextSpan(
                text: mmF(p.priceFcfa!),
                style: on ? const TextStyle(decoration: TextDecoration.lineThrough) : null,
                children: [
                  if (on)
                    TextSpan(
                      text: '  ${mmF(after)}',
                      style: const TextStyle(
                        decoration: TextDecoration.none,
                        fontWeight: FontWeight.w700,
                        color: MmColors.error,
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _ValueDialog extends StatefulWidget {
  const _ValueDialog();

  @override
  State<_ValueDialog> createState() => _ValueDialogState();
}

class _ValueDialogState extends State<_ValueDialog> {
  final _value = TextEditingController();
  String _kind = 'percent';

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = int.tryParse(_value.text.trim()) ?? 0;
    final ok = v > 0 && (_kind == 'amount' || v <= 90);
    return AlertDialog(
      title: const Text('Autre réduction'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 14,
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'percent', label: Text('En %')),
              ButtonSegment(value: 'amount', label: Text('En francs')),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() => _kind = s.first),
          ),
          TextField(
            key: const ValueKey('promo-value'),
            controller: _value,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: 'Réduction', suffixText: _kind == 'percent' ? '%' : 'F'),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          key: const ValueKey('promo-value-ok'),
          onPressed: ok ? () => Navigator.pop(context, (_kind, v)) : null,
          child: const Text('Choisir'),
        ),
      ],
    );
  }
}
