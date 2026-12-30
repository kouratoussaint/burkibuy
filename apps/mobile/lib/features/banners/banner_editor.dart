import 'package:material_ui/material_ui.dart';

import '../../core/format/date_time.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_button.dart';
import '../../design_system/components/mm_v2.dart' show mmErrorMessage;
import '../../design_system/tokens.g.dart';
import '../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import 'banner_design.dart';

/// Date et heure ; null si la personne renonce.
Future<DateTime?> pickMoment(BuildContext context, {DateTime? initial, int days = 365}) async {
  final now = DateTime.now();
  final start = initial == null || initial.isBefore(now) ? now.add(const Duration(days: 1)) : initial;
  final d = await showDatePicker(
    context: context,
    firstDate: now,
    lastDate: now.add(Duration(days: days)),
    initialDate: start.isAfter(now.add(Duration(days: days))) ? now.add(Duration(days: days)) : start,
  );
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(
    context: context,
    initialTime: initial == null ? const TimeOfDay(hour: 8, minute: 0) : TimeOfDay.fromDateTime(initial),
  );
  return t == null ? null : DateTime(d.year, d.month, d.day, t.hour, t.minute);
}

/// Liste des modèles (maquette L4-17), dessinés avec de vrais articles.
class BannerGallery extends StatelessWidget {
  const BannerGallery({
    super.key,
    required this.templates,
    required this.products,
    required this.onPick,
    this.onOwnImage,
  });

  final List<BannerTemplate> templates;
  final List<BannerProduct> products;
  final ValueChanged<BannerDesign> onPick;
  final VoidCallback? onOwnImage;

  @override
  Widget build(BuildContext context) {
    BannerDesign sample(BannerTemplate t) {
      final d = BannerDesign.start(t);
      return d.copyWith(
        title: () => d.title ?? (t == BannerTemplate.notice ? 'Fermé le 1er janvier' : 'Mode en pagne').trim(),
        endsAt: t == BannerTemplate.promo ? () => DateTime.now().add(const Duration(days: 2, hours: 14)) : null,
        products: switch (t) {
          BannerTemplate.fresh || BannerTemplate.shop => products.take(3).toList(),
          BannerTemplate.holiday => const [],
          _ => products.take(1).toList(),
        },
      );
    }

    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        for (final t in templates)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                DesignBanner(
                  t == BannerTemplate.star || t == BannerTemplate.promo
                      ? BannerDesign.fromJson({...sample(t).toJson(), 'title': null})!
                            .copyWith(products: products.take(1).toList())
                      : sample(t),
                  key: ValueKey('template-${t.db}'),
                  onTap: () => onPick(BannerDesign.start(t)),
                ),
                Text(t.label, style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        if (onOwnImage != null)
          OutlinedButton.icon(
            key: const ValueKey('banner-own-image'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56), foregroundColor: MmColors.ink),
            onPressed: onOwnImage,
            icon: const Icon(Icons.image_outlined),
            label: const Text('Mettre ma propre image'),
          ),
      ],
    );
  }
}

/// Modifie une bannière : l'aperçu reste en haut, les champs dépendent du modèle (maquette L4-18).
class BannerEditorPage extends StatefulWidget {
  const BannerEditorPage({
    super.key,
    required this.initial,
    required this.products,
    required this.onSave,
    this.links = const {
      'none': 'Rien',
      'promo': 'Les articles en promotion',
      'newest': 'Les nouveautés',
      'product': 'L’article choisi',
    },
    this.extra,
    this.canSave,
    this.saveLabel = 'Mettre en ligne',
  });

  final BannerDesign initial;
  final List<BannerProduct> products;

  /// Enregistre ; une erreur est montrée dans la page.
  final Future<void> Function(BannerDesign) onSave;

  /// Pages que la bannière peut ouvrir ; vide : choisi autrement ([extra]).
  final Map<String, String> links;

  /// Champs propres à la console (boutique, catégorie, dates), et la façon de changer la bannière.
  final Widget Function(BuildContext, BannerDesign, ValueChanged<BannerDesign>)? extra;
  final bool Function(BannerDesign)? canSave;
  final String saveLabel;

  @override
  State<BannerEditorPage> createState() => _BannerEditorPageState();
}

class _BannerEditorPageState extends State<BannerEditorPage> {
  late BannerDesign _d = widget.initial;
  late final _title = TextEditingController(text: _d.title);
  late final _text = TextEditingController(text: _d.text);
  late final _button = TextEditingController(text: _d.button);
  late final _percent = TextEditingController(text: _d.percent?.toString());
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_title, _text, _button, _percent]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _or(String v) => v.trim().isEmpty ? null : v.trim();

  int get _max => switch (_d.template) {
    BannerTemplate.fresh || BannerTemplate.shop => 3,
    BannerTemplate.promo || BannerTemplate.star || BannerTemplate.category || BannerTemplate.holiday => 1,
    _ => 0,
  };

  bool get _ready => switch (_d.template) {
    BannerTemplate.promo => (_d.percent ?? 0) >= 1 && (_d.percent ?? 0) <= 90,
    BannerTemplate.star => _d.productIds.length == 1,
    BannerTemplate.shop => _d.shopId != null,
    BannerTemplate.fresh => true,
    _ => _d.title != null,
  };

  void _toggle(BannerProduct p) {
    final now = [..._d.products];
    if (now.any((x) => x.id == p.id)) {
      now.removeWhere((x) => x.id == p.id);
    } else {
      if (_max == 1) now.clear();
      if (now.length >= _max) now.removeAt(0);
      now.add(p);
    }
    setState(() => _d = _d.copyWith(products: now));
  }

  Future<void> _chooseProduct() async {
    final p = await showModalBottomSheet<BannerProduct>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _ProductSheet(products: widget.products),
    );
    if (p != null && !_d.products.any((x) => x.id == p.id)) _toggle(p);
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(_d);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = mmErrorMessage(e, 'Enregistrement impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(
    TextEditingController c,
    String key,
    String label,
    int max,
    BannerDesign Function(String?) change, {
    int lines = 1,
  }) => TextField(
    key: ValueKey('banner-$key'),
    controller: c,
    maxLength: max,
    minLines: lines,
    maxLines: lines,
    decoration: InputDecoration(labelText: label),
    onChanged: (v) => setState(() => _d = change(_or(v))),
  );

  @override
  Widget build(BuildContext context) {
    final t = _d.template;
    const label = TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5);
    // Les articles déjà choisis d'abord, puis quelques autres : la liste entière s'ouvre avec « + ».
    final shown = [..._d.products, ...widget.products.where((p) => !_d.productIds.contains(p.id)).take(8)];
    return Scaffold(
      appBar: AppBar(title: Text('Bannière ${t.label}')),
      body: Column(
        children: [
          Container(
            color: MmColors.tile,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
            child: DesignBanner(
              t == BannerTemplate.fresh && _d.products.isEmpty
                  ? _d.copyWith(products: widget.products.take(3).toList()).copyWith()
                  : _d,
              key: const ValueKey('banner-preview'),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(MmSizes.pageGutter),
              children: [
                for (final w in [
                  if (t == BannerTemplate.promo)
                    TextField(
                      key: const ValueKey('banner-percent'),
                      controller: _percent,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Réduction', suffixText: '%'),
                      onChanged: (v) => setState(() => _d = _d.copyWith(percent: () => int.tryParse(v.trim()))),
                    ),
                  if (t == BannerTemplate.holiday)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final e in bannerOccasions.entries)
                          ChoiceChip(
                            label: Text(e.value.label),
                            selected: _d.occasion == e.key,
                            onSelected: (_) => setState(() {
                              // Le titre suit la fête tant qu'il n'a pas été réécrit.
                              if (bannerOccasions.values.any((o) => o.title == _d.title) || _d.title == null) {
                                _title.text = e.value.title;
                              }
                              _d = _d.copyWith(occasion: e.key, title: () => _or(_title.text));
                            }),
                          ),
                      ],
                    ),
                  if (t != BannerTemplate.promo && t != BannerTemplate.shop)
                    _field(
                      _title,
                      'title',
                      t == BannerTemplate.star ? 'Titre (vide : le nom de l’article)' : 'Titre',
                      40,
                      (v) => _d.copyWith(title: () => v),
                    ),
                  if (t != BannerTemplate.fresh && t != BannerTemplate.shop)
                    _field(_text, 'text', 'Texte', 60, (v) => _d.copyWith(text: () => v), lines: 2),
                  if (t != BannerTemplate.promo && t != BannerTemplate.star && t != BannerTemplate.notice)
                    _field(_button, 'button', 'Bouton', 20, (v) => _d.copyWith(button: () => v)),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      const Text('Couleur', style: label),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final e in bannerColors.entries)
                            Semantics(
                              button: true,
                              selected: _d.color == e.key,
                              label: e.value.label,
                              child: InkWell(
                                key: ValueKey('banner-color-${e.key}'),
                                customBorder: const CircleBorder(),
                                onTap: () => setState(() => _d = _d.copyWith(color: e.key)),
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: _d.color == e.key ? MmColors.ink : const Color(0xFFD1D5DB),
                                      width: _d.color == e.key ? 2 : 1,
                                    ),
                                  ),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: e.value.background,
                                      border: Border.all(color: MmColors.border),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  if (_max > 0)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Text(switch (t) {
                          BannerTemplate.star => 'Article',
                          BannerTemplate.fresh => 'Trois articles (vide : les derniers ajoutés)',
                          BannerTemplate.shop => 'Trois articles (vide : les derniers de la boutique)',
                          _ => 'Photo',
                        }, style: label),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final p in shown.take(9))
                              Semantics(
                                button: true,
                                selected: _d.productIds.contains(p.id),
                                label: p.name,
                                child: InkWell(
                                  key: ValueKey('banner-product-${p.id}'),
                                  onTap: () => _toggle(p),
                                  child: Container(
                                    width: 64,
                                    height: 64,
                                    clipBehavior: Clip.antiAlias,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: _d.productIds.contains(p.id)
                                            ? MmColors.primary
                                            : const Color(0xFFD1D5DB),
                                        width: _d.productIds.contains(p.id) ? 3 : 1,
                                      ),
                                    ),
                                    child: CatalogImage(path: p.thumb, decodeWidth: 160, fit: BoxFit.contain),
                                  ),
                                ),
                              ),
                            SizedBox.square(
                              dimension: 64,
                              child: OutlinedButton(
                                key: const ValueKey('banner-product-more'),
                                style: OutlinedButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  foregroundColor: MmColors.ink,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                onPressed: _chooseProduct,
                                child: const Icon(Icons.add, semanticLabel: 'Choisir un autre article'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  if (widget.links.isNotEmpty)
                    DropdownButtonFormField<String>(
                      key: const ValueKey('banner-link'),
                      initialValue: widget.links.containsKey(_d.link) ? _d.link : 'none',
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Ouvre'),
                      items: [
                        for (final e in widget.links.entries)
                          if (e.key != 'product' || _max > 0) DropdownMenuItem(value: e.key, child: Text(e.value)),
                      ],
                      onChanged: (v) => setState(() => _d = _d.copyWith(link: v ?? 'none')),
                    ),
                  if (widget.extra != null) widget.extra!(context, _d, (d) => setState(() => _d = d)),
                  ListTile(
                    key: const ValueKey('banner-end'),
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_outlined, color: MmColors.primary),
                    title: Text(_d.endsAt == null ? 'Sans date de fin' : 'Jusqu’au ${mmDateTime(_d.endsAt!)}'),
                    subtitle: t == BannerTemplate.promo ? const Text('Le compte à rebours suit cette date') : null,
                    trailing: _d.endsAt == null
                        ? null
                        : IconButton(
                            tooltip: 'Retirer la date de fin',
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(() => _d = _d.copyWith(endsAt: () => null)),
                          ),
                    onTap: () async {
                      final at = await pickMoment(context, initial: _d.endsAt);
                      if (at != null && mounted) setState(() => _d = _d.copyWith(endsAt: () => at));
                    },
                  ),
                  if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
                ])
                  Padding(padding: const EdgeInsets.only(bottom: 14), child: w),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: const BoxDecoration(
                color: MmColors.tile,
                border: Border(top: BorderSide(color: MmColors.border)),
              ),
              child: MmButton(
                key: const ValueKey('banner-save'),
                label: widget.saveLabel,
                loading: _busy,
                onPressed: _ready && (widget.canSave?.call(_d) ?? true) ? _save : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductSheet extends StatefulWidget {
  const _ProductSheet({required this.products});

  final List<BannerProduct> products;

  @override
  State<_ProductSheet> createState() => _ProductSheetState();
}

class _ProductSheetState extends State<_ProductSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = widget.products.where((p) => p.name.toLowerCase().contains(q)).take(80).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(hintText: 'Chercher un article', prefixIcon: Icon(Icons.search)),
                onChanged: (v) => setState(() => _q = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => ListTile(
                  leading: SizedBox.square(
                    dimension: 44,
                    child: CatalogImage(path: list[i].thumb, decodeWidth: 120, fit: BoxFit.contain),
                  ),
                  title: Text(list[i].name),
                  onTap: () => Navigator.pop(context, list[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
