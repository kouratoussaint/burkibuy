import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/presentation/admin/catalog_admin_providers.dart';
import '../../personalization/data/zones_repository.dart' show Technique;
import '../../profile/presentation/profile_providers.dart' show citiesProvider;
import '../../personalization/presentation/admin_zones_page.dart' show techniquesProvider;
import '../data/pricing_repository.dart';

final pricingRepositoryProvider = Provider<PricingRepository>(
  (ref) => PricingRepository(ref.watch(supabaseClientProvider)),
);
final ruleSetsProvider = FutureProvider.autoDispose<List<RuleSet>>(
  (ref) => ref.watch(pricingRepositoryProvider).ruleSets(),
);
final rulesProvider = FutureProvider.autoDispose.family<List<PricingRule>, String>(
  (ref, id) => ref.watch(pricingRepositoryProvider).rules(id),
);

/// Tarification (lot 6.1, mêmes règles que l'admin Web) : grilles versionnées ; un brouillon se
/// modifie (pricing.manage) puis se publie (pricing.publish) ; une grille publiée est figée.
class AdminPricingPage extends ConsumerStatefulWidget {
  const AdminPricingPage({super.key});

  static const route = '/admin/tarification';

  @override
  ConsumerState<AdminPricingPage> createState() => _AdminPricingPageState();
}

class _AdminPricingPageState extends ConsumerState<AdminPricingPage> {
  String? _selectedId;
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(ruleSetsProvider);
      if (mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final canManage = perms.contains('pricing.manage');
    final canPublish = perms.contains('pricing.publish');
    if (!perms.contains('pricing.read') && !canManage) {
      return Scaffold(
        appBar: AppBar(title: const Text('Tarification')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.info,
            message: 'La tarification demande la permission « Consulter les règles tarifaires ».',
          ),
        ),
      );
    }
    final sets = ref.watch(ruleSetsProvider);
    final list = sets.value ?? const <RuleSet>[];
    final active = list.where((s) => s.status == SetStatus.active).firstOrNull;
    final selected = list.where((s) => s.id == _selectedId).firstOrNull ?? active ?? (list.isEmpty ? null : list.first);
    return Scaffold(
      appBar: AppBar(
        title: Text('Tarification', style: text.titleLarge),
        actions: [
          if (canManage)
            Padding(
              padding: const EdgeInsets.only(right: MmSpace.s3),
              child: IconButton.filled(
                tooltip: 'Nouvelle version',
                style: IconButton.styleFrom(backgroundColor: MmColors.primary, foregroundColor: MmColors.onPrimary),
                icon: const Icon(Icons.add),
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        final id = await ref.read(pricingRepositoryProvider).createDraft(selected?.id);
                        setState(() => _selectedId = id);
                      }, 'Nouvelle version créée en brouillon.'),
              ),
            ),
        ],
      ),
      body: switch (sets) {
        AsyncError(:final error) => Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.error,
            message: error is CatalogFailure ? error.message : 'Chargement impossible.',
          ),
        ),
        AsyncData() => ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            if (active?.isSample ?? false) ...[
              MmBanner(
                kind: MmBannerKind.warning,
                message:
                    'La grille active (v${active!.versionNo}) contient des tarifs fictifs : à remplacer par les tarifs '
                    'de la boutique avant toute vente.',
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            if (active == null) ...[
              const MmBanner(
                kind: MmBannerKind.warning,
                message: 'Aucune grille publiée : les prix ne peuvent pas être calculés.',
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            Wrap(
              spacing: MmSpace.s2,
              runSpacing: MmSpace.s2,
              children: [
                for (final s in list)
                  ChoiceChip(
                    label: Text('v${s.versionNo} · ${s.status.label}'),
                    selected: s.id == selected?.id,
                    showCheckmark: false,
                    selectedColor: MmColors.primary,
                    onSelected: (_) => setState(() => _selectedId = s.id),
                  ),
              ],
            ),
            const SizedBox(height: MmSpace.s4),
            if (selected != null)
              _RuleSetDetail(
                key: ValueKey(selected.id),
                set: selected,
                canManage: canManage,
                canPublish: canPublish,
                busy: _busy,
                run: _run,
              ),
          ],
        ),
        _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      },
    );
  }
}

class _RuleSetDetail extends ConsumerWidget {
  const _RuleSetDetail({
    super.key,
    required this.set,
    required this.canManage,
    required this.canPublish,
    required this.busy,
    required this.run,
  });

  final RuleSet set;
  final bool canManage;
  final bool canPublish;
  final bool busy;
  final Future<void> Function(Future<void> Function() action, String done) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final draft = set.status == SetStatus.draft;
    final editable = draft && canManage;
    final repo = ref.read(pricingRepositoryProvider);
    final rules = ref.watch(rulesProvider(set.id)).value ?? const <PricingRule>[];
    final products = {
      for (final p in ref.watch(adminProductsProvider((search: '', status: null))).value ?? const <ProductSummary>[])
        p.id: p.name,
    };
    final techniques = <String, String>{
      for (final t in ref.watch(techniquesProvider).value ?? const <Technique>[]) t.code: t.name,
    };
    Future<void> refreshRules(Future<void> Function() action, String done) =>
        run(action, done).then((_) => ref.invalidate(rulesProvider(set.id)));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MmTile(
          title: '${set.name} (v${set.versionNo})',
          icon: Icons.sell_outlined,
          children: [
            Text(
              '${set.status.label}${set.effectiveFrom == null ? '' : ' depuis le ${_date(set.effectiveFrom!)}'}'
              '${set.isSample ? ' · tarifs fictifs' : ''}',
              style: muted,
            ),
            if (set.notes != null) Text(set.notes!, style: muted),
            if (!draft)
              Text(
                'Grille publiée : elle ne se modifie plus. Créez une nouvelle version pour changer les tarifs.',
                style: muted,
              ),
            if (editable) ...[
              const SizedBox(height: MmSpace.s2),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Modifier les informations'),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    showDragHandle: true,
                    backgroundColor: MmColors.tile,
                    builder: (_) => _InfoSheet(set: set, run: run),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: MmSpace.s3),
        for (final kind in RuleKind.values) ...[
          MmTile(
            title: kind.label,
            children: [
              if (rules.where((r) => r.kind == kind).isEmpty) Text('Aucune règle.', style: muted),
              for (final r in rules.where((r) => r.kind == kind))
                Row(
                  children: [
                    Expanded(
                      child: Text(describeRule(r, products: products, techniques: techniques)),
                    ),
                    if (editable)
                      IconButton(
                        tooltip: 'Supprimer la règle',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: busy ? null : () => refreshRules(() => repo.deleteRule(r.id!), 'Règle supprimée.'),
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: MmSpace.s3),
        ],
        if (editable) ...[
          MmButton(
            label: 'Ajouter une règle',
            icon: Icons.add,
            variant: MmButtonVariant.secondary,
            onPressed: busy
                ? null
                : () async {
                    final added = await showModalBottomSheet<bool>(
                      context: context,
                      isScrollControlled: true,
                      showDragHandle: true,
                      backgroundColor: MmColors.tile,
                      builder: (_) => _RuleSheet(ruleSetId: set.id, nextPosition: rules.length + 1),
                    );
                    if (added ?? false) ref.invalidate(rulesProvider(set.id));
                  },
          ),
          const SizedBox(height: MmSpace.s3),
        ],
        if (draft && canPublish) ...[
          MmButton(
            label: 'Publier la version ${set.versionNo}',
            onPressed: busy
                ? null
                : () => run(
                    () => repo.publish(set.id),
                    'Version ${set.versionNo} publiée : elle s’applique aux nouveaux devis.',
                  ),
          ),
          const SizedBox(height: MmSpace.s3),
        ],
        if (editable)
          MmButton(
            label: 'Supprimer ce brouillon',
            variant: MmButtonVariant.text,
            onPressed: busy ? null : () => run(() => repo.deleteDraft(set.id), 'Brouillon supprimé.'),
          ),
      ],
    );
  }

  static String _date(DateTime d) {
    final l = d.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year}';
  }
}

class _InfoSheet extends ConsumerStatefulWidget {
  const _InfoSheet({required this.set, required this.run});

  final RuleSet set;
  final Future<void> Function(Future<void> Function() action, String done) run;

  @override
  ConsumerState<_InfoSheet> createState() => _InfoSheetState();
}

class _InfoSheetState extends ConsumerState<_InfoSheet> {
  late final _name = TextEditingController(text: widget.set.name);
  late final _notes = TextEditingController(text: widget.set.notes);
  late bool _sample = widget.set.isSample;

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MmSizes.pageGutter,
        0,
        MmSizes.pageGutter,
        MediaQuery.viewInsetsOf(context).bottom + MmSpace.s4,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MmTextField(label: 'Nom de la grille', controller: _name, showLabelAbove: true),
          const SizedBox(height: MmSpace.s3),
          MmTextField(label: 'Notes', controller: _notes, showLabelAbove: true),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Tarifs fictifs (grille d’essai)'),
            value: _sample,
            onChanged: (v) => setState(() => _sample = v),
          ),
          MmButton(
            label: 'Enregistrer',
            onPressed: () async {
              final name = _name.text.trim();
              if (name.isEmpty) return;
              Navigator.pop(context);
              await widget.run(
                () => ref
                    .read(pricingRepositoryProvider)
                    .updateInfo(
                      widget.set.id,
                      name: name,
                      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
                      isSample: _sample,
                    ),
                'Grille enregistrée.',
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Ajout d'une règle : seuls les champs du type choisi sont proposés (mêmes règles que le serveur).
class _RuleSheet extends ConsumerStatefulWidget {
  const _RuleSheet({required this.ruleSetId, required this.nextPosition});

  final String ruleSetId;
  final int nextPosition;

  @override
  ConsumerState<_RuleSheet> createState() => _RuleSheetState();
}

class _RuleSheetState extends ConsumerState<_RuleSheet> {
  RuleKind _kind = RuleKind.basePrice;
  final _amount = TextEditingController();
  final _rate = TextEditingController();
  final _minQty = TextEditingController();
  final _discount = TextEditingController();
  final _zone = TextEditingController();
  String? _measure;
  String? _element;
  String? _product;
  String? _technique;
  String? _city;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_amount, _rate, _minQty, _discount, _zone]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _needsAmount => _kind != RuleKind.surface && _kind != RuleKind.quantityTier;
  bool get _needsProduct => const {
    RuleKind.basePrice,
    RuleKind.surface,
    RuleKind.zoneFee,
    RuleKind.techniqueSetup,
    RuleKind.contentFee,
    RuleKind.minimumCharge,
  }.contains(_kind);
  bool get _needsTechnique =>
      const {RuleKind.surface, RuleKind.zoneFee, RuleKind.techniqueSetup, RuleKind.contentFee}.contains(_kind);
  bool get _needsZone => const {RuleKind.surface, RuleKind.zoneFee, RuleKind.contentFee}.contains(_kind);

  double? _num(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));

  String? _missing() {
    if (_needsAmount && _num(_amount) == null) return 'Saisissez le montant.';
    if (_kind == RuleKind.surface && (_num(_rate) == null || _measure == null)) {
      return 'Saisissez le prix au cm² et la surface mesurée.';
    }
    if (_kind == RuleKind.quantityTier && (_num(_minQty) == null || _num(_discount) == null)) {
      return 'Saisissez la quantité et la remise.';
    }
    if (_kind == RuleKind.contentFee && _element == null) return 'Choisissez le contenu.';
    if (_kind == RuleKind.techniqueSetup && _technique == null) return 'Choisissez la technique.';
    return null;
  }

  Future<void> _save() async {
    final missing = _missing();
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final zone = _zone.text.trim(), city = _city?.trim() ?? '';
    final rule = PricingRule(
      kind: _kind,
      productId: _needsProduct ? _product : null,
      techniqueCode: _needsTechnique ? _technique : null,
      zoneCode: _needsZone && zone.isNotEmpty ? zone : null,
      elementType: _kind == RuleKind.contentFee ? _element : null,
      city: _kind == RuleKind.delivery && city.isNotEmpty ? city : null,
      amountFcfa: _needsAmount ? _num(_amount)!.round() : null,
      rateFcfaPerCm2: _kind == RuleKind.surface ? _num(_rate) : null,
      measure: _kind == RuleKind.surface ? _measure : null,
      minQuantity: _kind == RuleKind.quantityTier ? _num(_minQty)!.round() : null,
      discountPercent: _kind == RuleKind.quantityTier ? _num(_discount) : null,
    );
    try {
      await ref.read(pricingRepositoryProvider).addRule(widget.ruleSetId, rule, widget.nextPosition);
      if (mounted) Navigator.pop(context, true);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final products = ref.watch(adminProductsProvider((search: '', status: null))).value ?? const <ProductSummary>[];
    final techniques = ref.watch(techniquesProvider).value ?? const <Technique>[];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        MmSizes.pageGutter,
        0,
        MmSizes.pageGutter,
        MediaQuery.viewInsetsOf(context).bottom + MmSpace.s4,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Ajouter une règle', style: text.titleLarge),
            const SizedBox(height: MmSpace.s3),
            if (_error != null) ...[
              MmBanner(kind: MmBannerKind.error, message: _error!),
              const SizedBox(height: MmSpace.s3),
            ],
            DropdownButtonFormField<RuleKind>(
              initialValue: _kind,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Type de règle'),
              items: [for (final k in RuleKind.values) DropdownMenuItem(value: k, child: Text(k.label))],
              onChanged: (k) => setState(() {
                _kind = k ?? RuleKind.basePrice;
                _error = null;
              }),
            ),
            const SizedBox(height: MmSpace.s3),
            if (_needsAmount) ...[
              MmTextField(
                label: 'Montant (FCFA)',
                controller: _amount,
                keyboardType: TextInputType.number,
                showLabelAbove: true,
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            if (_kind == RuleKind.surface) ...[
              MmTextField(
                label: 'FCFA par cm²',
                controller: _rate,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                showLabelAbove: true,
              ),
              const SizedBox(height: MmSpace.s3),
              DropdownButtonFormField<String>(
                initialValue: _measure,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Surface mesurée (M2)'),
                items: [for (final e in measureNames.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _measure = v),
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            if (_kind == RuleKind.quantityTier) ...[
              MmTextField(
                label: 'À partir de (articles)',
                controller: _minQty,
                keyboardType: TextInputType.number,
                showLabelAbove: true,
              ),
              const SizedBox(height: MmSpace.s3),
              MmTextField(
                label: 'Remise (%)',
                controller: _discount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                showLabelAbove: true,
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            if (_kind == RuleKind.contentFee) ...[
              DropdownButtonFormField<String>(
                initialValue: _element,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Contenu (M4)'),
                items: [for (final e in elementTypeNames.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => setState(() => _element = v),
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            if (_needsProduct) ...[
              DropdownButtonFormField<String?>(
                initialValue: _product,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Article'),
                items: [
                  const DropdownMenuItem<String?>(child: Text('Tous les articles')),
                  for (final p in products) DropdownMenuItem<String?>(value: p.id, child: Text(p.name)),
                ],
                onChanged: (v) => setState(() => _product = v),
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            if (_needsTechnique) ...[
              DropdownButtonFormField<String?>(
                initialValue: _technique,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: _kind == RuleKind.techniqueSetup ? 'Technique' : 'Technique (toutes si vide)',
                ),
                items: [
                  if (_kind != RuleKind.techniqueSetup) const DropdownMenuItem<String?>(child: Text('Toutes')),
                  for (final t in techniques) DropdownMenuItem<String?>(value: t.code, child: Text(t.name)),
                ],
                onChanged: (v) => setState(() => _technique = v),
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            if (_needsZone) ...[
              MmTextField(
                label: 'Code de zone (toutes si vide)',
                hint: 'ex. poitrine',
                controller: _zone,
                showLabelAbove: true,
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            if (_kind == RuleKind.delivery) ...[
              DropdownButtonFormField<String?>(
                initialValue: _city,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Ville'),
                items: [
                  const DropdownMenuItem<String?>(child: Text('Toutes les autres villes (frais par défaut)')),
                  for (final c in ref.watch(citiesProvider).value ?? const <String>[])
                    DropdownMenuItem<String?>(value: c, child: Text(c)),
                ],
                onChanged: (v) => setState(() => _city = v),
              ),
              const SizedBox(height: MmSpace.s2),
              Text(
                'Les frais d’une ville priment sur les frais par défaut, qui s’appliquent aussi à « Autre localité ».',
                style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            MmButton(label: 'Ajouter la règle', loading: _saving, onPressed: _saving ? null : _save),
          ],
        ),
      ),
    );
  }
}
