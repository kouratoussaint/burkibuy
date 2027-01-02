import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_button.dart';
import '../../design_system/components/mm_tile.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/tokens.g.dart';
import '../catalog/data/catalog_repository.dart';
import '../catalog/domain/catalog_helpers.dart';
import '../catalog/presentation/admin/catalog_admin_providers.dart';
import '../pricing/data/pricing_repository.dart' show fcfa;
import 'promotions_repository.dart';
import '../catalog/presentation/admin/category_items.dart';
import '../offers/offers.dart';
import '../offers/offers_pages.dart' show SeasonPicker;

const _stateLabels = {'active': 'En cours', 'scheduled': 'Programmée', 'ended': 'Terminée'};

String _day(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
String _period(DateTime? a, DateTime? b) => a == null && b == null
    ? 'Sans date de fin'
    : [if (a != null) 'du ${_day(a)}', if (b != null) 'au ${_day(b)}'].join(' ');

/// Boutique › Promotions et codes (lot C3).
class AdminPromotionsPage extends ConsumerWidget {
  const AdminPromotionsPage({super.key});

  static const route = '/admin/promotions';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('catalog.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Promotions et codes')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Catalogue ».'),
        ),
      );
    }
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final promotions = ref.watch(promotionsProvider).value ?? const <Promotion>[];
    final codes = ref.watch(promoCodesProvider).value ?? const <PromoCode>[];
    final repo = ref.read(promotionsRepositoryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Promotions et codes')),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          MmTile(
            title: 'Promotions groupées',
            icon: Icons.local_offer_outlined,
            trailing: TextButton(
              key: const ValueKey('new-promotion'),
              onPressed: () =>
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => const _PromotionForm(), fullscreenDialog: true)),
              child: const Text('+ Nouvelle'),
            ),
            children: [
              Text('Une réduction appliquée d’un coup à plusieurs articles ou à une catégorie.', style: muted),
              for (final p in promotions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${p.name} · ${discountText(p.kind, p.value)}'),
                  subtitle: Text(
                    '${p.category != null ? 'Catégorie ${p.category}' : p.products.join(', ')}\n'
                    '${_period(p.startsAt, p.endsAt)} · ${_stateLabels[p.state]}',
                  ),
                  isThreeLine: true,
                  trailing: p.state == 'ended'
                      ? null
                      : TextButton(
                          onPressed: () async {
                            await repo.endPromotion(p.id);
                            ref.invalidate(promotionsProvider);
                            if (context.mounted) {
                              MmToast.show(context, 'Promotion terminée : prix normaux rétablis.');
                            }
                          },
                          child: const Text('Terminer'),
                        ),
                ),
              if (promotions.isEmpty) Text('Aucune promotion pour le moment.', style: muted),
            ],
          ),
          const SizedBox(height: MmSpace.s3),
          MmTile(
            title: 'Codes promo',
            icon: Icons.confirmation_number_outlined,
            trailing: TextButton(
              key: const ValueKey('new-code'),
              onPressed: () =>
                  Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => const _CodeForm(), fullscreenDialog: true)),
              child: const Text('+ Nouveau'),
            ),
            children: [
              Text('Saisi par le client à la commande ; remise sur les articles, visible sur les reçus.', style: muted),
              for (final c in codes)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${c.code} · ${discountText(c.kind, c.value)}${c.active ? '' : ' · désactivé'}'),
                  subtitle: Text(
                    '${c.minOrderFcfa > 0 ? 'Dès ${fcfa(c.minOrderFcfa)} · ' : ''}'
                    '${c.uses} utilisation${c.uses > 1 ? 's' : ''}${c.maxUses != null ? ' sur ${c.maxUses}' : ''} · '
                    '${fcfa(c.discountTotalFcfa)} de remises',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () =>
                      Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => _CodeForm(initial: c), fullscreenDialog: true)),
                ),
              if (codes.isEmpty) Text('Aucun code pour le moment.', style: muted),
            ],
          ),
        ],
      ),
    );
  }
}

Future<DateTime?> _pickDate(BuildContext context, DateTime? initial) => showDatePicker(
  context: context,
  initialDate: initial ?? DateTime.now(),
  firstDate: DateTime.now().subtract(const Duration(days: 1)),
  lastDate: DateTime.now().add(const Duration(days: 730)),
);

class _KindValue extends StatelessWidget {
  const _KindValue({required this.kind, required this.value, required this.onKind, required this.onValue});

  final String kind;
  final TextEditingController value;
  final ValueChanged<String> onKind;
  final VoidCallback onValue;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'percent', label: Text('Pourcentage')),
          ButtonSegment(value: 'amount', label: Text('Montant')),
        ],
        selected: {kind},
        showSelectedIcon: false,
        onSelectionChanged: (s) => onKind(s.first),
      ),
      const SizedBox(height: MmSpace.s2),
      TextField(
        key: const ValueKey('discount-value'),
        controller: value,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: kind == 'percent' ? 'Pourcentage (%)' : 'Montant (FCFA)'),
        onChanged: (_) => onValue(),
      ),
    ],
  );
}

class _Dates extends StatelessWidget {
  const _Dates({required this.start, required this.end, required this.onStart, required this.onEnd});

  final DateTime? start;
  final DateTime? end;
  final ValueChanged<DateTime?> onStart;
  final ValueChanged<DateTime?> onEnd;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: OutlinedButton(
          onPressed: () async => onStart(await _pickDate(context, start)),
          child: Text(start == null ? 'Début : maintenant' : 'Début : ${_day(start!)}'),
        ),
      ),
      const SizedBox(width: MmSpace.s2),
      Expanded(
        child: OutlinedButton(
          // Fin de journée : la promotion couvre tout le dernier jour.
          onPressed: () async {
            final d = await _pickDate(context, end);
            onEnd(d == null ? null : DateTime(d.year, d.month, d.day, 23, 59));
          },
          child: Text(end == null ? 'Fin : aucune' : 'Fin : ${_day(end!)}'),
        ),
      ),
    ],
  );
}

class _PromotionForm extends ConsumerStatefulWidget {
  const _PromotionForm();

  @override
  ConsumerState<_PromotionForm> createState() => _PromotionFormState();
}

class _PromotionFormState extends ConsumerState<_PromotionForm> {
  final _name = TextEditingController();
  final _value = TextEditingController(text: '10');
  String _kind = 'percent';
  bool _byCategory = false;
  final _products = <String>{};
  String? _category;
  SeasonSale? _season;
  DateTime? _start;
  DateTime? _end;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _value.dispose();
    super.dispose();
  }

  String? get _problem {
    final v = int.tryParse(_value.text.trim()) ?? 0;
    if (_name.text.trim().length < 2) return 'Donnez un nom à la promotion.';
    if (v <= 0 || (_kind == 'percent' && v > 90)) return 'Réduction : pourcentage de 1 à 90, ou montant positif.';
    if (!_byCategory && _products.isEmpty) return 'Choisissez au moins un article.';
    if (_byCategory && _category == null) return 'Choisissez une catégorie.';
    return null;
  }

  Future<void> _save() async {
    final problem = _problem;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final r = await ref
          .read(promotionsRepositoryProvider)
          .createPromotion(
            name: _name.text,
            kind: _kind,
            value: int.parse(_value.text.trim()),
            productIds: _byCategory ? null : _products.toList(),
            categoryId: _byCategory ? _category : null,
            startsAt: _start,
            endsAt: _end,
            seasonId: _season?.id,
          );
      ref.invalidate(promotionsProvider);
      if (!mounted) return;
      MmToast.show(
        context,
        'Promotion appliquée à ${r.products} article${r.products > 1 ? 's' : ''}.',
        kind: MmBannerKind.success,
      );
      Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products =
        ref
            .watch(
              adminProductsProvider((search: '', status: PublicationStatus.published, sort: 'name', platform: true)),
            )
            .value ??
        const <ProductSummary>[];
    final categories = ref.watch(adminCategoriesProvider).value ?? const <CatalogCategory>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Nouvelle promotion')),
      bottomNavigationBar: MmActionBar(
        children: [
          if (_error != null) ...[MmBanner(kind: MmBannerKind.error, message: _error!), const SizedBox(height: 8)],
          MmButton(
            key: const ValueKey('save-promotion'),
            label: 'Appliquer la promotion',
            loading: _saving,
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          SeasonPicker(
            value: _season,
            onChanged: (s) => setState(() {
              _season = s;
              if (s == null) return;
              _start = s.startsAt.isAfter(DateTime.now()) ? s.startsAt : null;
              _end = s.endsAt;
              if (_name.text.trim().isEmpty) _name.text = s.name;
            }),
          ),
          TextField(
            key: const ValueKey('promotion-name'),
            controller: _name,
            decoration: const InputDecoration(labelText: 'Nom', hintText: 'Ex. : Soldes de fin d’année'),
          ),
          const SizedBox(height: MmSpace.s3),
          _KindValue(
            kind: _kind,
            value: _value,
            onKind: (k) => setState(() => _kind = k),
            onValue: () => setState(() {}),
          ),
          const SizedBox(height: MmSpace.s3),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Des articles')),
              ButtonSegment(value: true, label: Text('Une catégorie')),
            ],
            selected: {_byCategory},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _byCategory = s.first),
          ),
          const SizedBox(height: MmSpace.s2),
          if (_byCategory)
            DropdownButtonFormField<String>(
              initialValue: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Catégorie'),
              items: categoryItems(categories),
              onChanged: (v) => setState(() => _category = v),
            )
          else
            for (final p in products)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(p.name),
                value: _products.contains(p.id),
                onChanged: (v) => setState(() => v! ? _products.add(p.id) : _products.remove(p.id)),
              ),
          const SizedBox(height: MmSpace.s3),
          _Dates(
            start: _start,
            end: _end,
            onStart: (d) => setState(() => _start = d),
            onEnd: (d) => setState(() => _end = d),
          ),
        ],
      ),
    );
  }
}

class _CodeForm extends ConsumerStatefulWidget {
  const _CodeForm({this.initial});

  final PromoCode? initial;

  @override
  ConsumerState<_CodeForm> createState() => _CodeFormState();
}

class _CodeFormState extends ConsumerState<_CodeForm> {
  late final _code = TextEditingController(text: widget.initial?.code ?? '');
  late final _value = TextEditingController(text: '${widget.initial?.value ?? 10}');
  late final _min = TextEditingController(
    text: (widget.initial?.minOrderFcfa ?? 0) > 0 ? '${widget.initial!.minOrderFcfa}' : '',
  );
  late final _max = TextEditingController(text: widget.initial?.maxUses?.toString() ?? '');
  late String _kind = widget.initial?.kind ?? 'percent';
  late bool _once = widget.initial?.oncePerCustomer ?? true;
  late bool _active = widget.initial?.active ?? true;
  late DateTime? _start = widget.initial?.startsAt;
  late DateTime? _end = widget.initial?.endsAt;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _code.dispose();
    _value.dispose();
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final code = _code.text.trim().toUpperCase();
    final v = int.tryParse(_value.text.trim()) ?? 0;
    if (!RegExp(r'^[A-Z0-9_-]{3,20}$').hasMatch(code)) {
      setState(() => _error = 'Code : 3 à 20 lettres, chiffres, tirets (ex. TABASKI25).');
      return;
    }
    if (v <= 0 || (_kind == 'percent' && v > 90)) {
      setState(() => _error = 'Réduction : pourcentage de 1 à 90, ou montant positif.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(promotionsRepositoryProvider)
          .saveCode(
            PromoCode(
              id: widget.initial?.id,
              code: code,
              kind: _kind,
              value: v,
              minOrderFcfa: int.tryParse(_min.text.trim()) ?? 0,
              maxUses: int.tryParse(_max.text.trim()),
              oncePerCustomer: _once,
              startsAt: _start,
              endsAt: _end,
              active: _active,
            ),
          );
      ref.invalidate(promoCodesProvider);
      if (!mounted) return;
      MmToast.show(context, 'Code $code enregistré.', kind: MmBannerKind.success);
      Navigator.of(context).pop();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.initial == null ? 'Nouveau code promo' : 'Code ${widget.initial!.code}')),
    bottomNavigationBar: MmActionBar(
      children: [
        if (_error != null) ...[MmBanner(kind: MmBannerKind.error, message: _error!), const SizedBox(height: 8)],
        MmButton(
          key: const ValueKey('save-code'),
          label: 'Enregistrer le code',
          loading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        TextField(
          key: const ValueKey('code-field'),
          controller: _code,
          textCapitalization: TextCapitalization.characters,
          maxLength: 20,
          decoration: const InputDecoration(labelText: 'Code', hintText: 'TABASKI25'),
        ),
        _KindValue(kind: _kind, value: _value, onKind: (k) => setState(() => _kind = k), onValue: () {}),
        const SizedBox(height: MmSpace.s3),
        TextField(
          controller: _min,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Montant minimum d’articles (FCFA)', hintText: '0'),
        ),
        const SizedBox(height: MmSpace.s2),
        TextField(
          controller: _max,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Utilisations au total (vide : sans limite)'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Une seule fois par client'),
          value: _once,
          onChanged: (v) => setState(() => _once = v),
        ),
        _Dates(
          start: _start,
          end: _end,
          onStart: (d) => setState(() => _start = d),
          onEnd: (d) => setState(() => _end = d),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Code actif'),
          value: _active,
          onChanged: (v) => setState(() => _active = v),
        ),
      ],
    ),
  );
}
