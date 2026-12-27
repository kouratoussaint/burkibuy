import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/catalog_repository.dart';
import '../../domain/catalog_helpers.dart';
import '../shop/shop_widgets.dart' show ColorDot;
import 'catalog_admin_providers.dart';

/// Console : choix et caractéristiques proposés aux vendeurs pour un type de produit (maquette V6-Console-Type).
class CategoryTemplatePage extends ConsumerWidget {
  const CategoryTemplatePage({super.key, required this.category, this.parentName});

  final CatalogCategory category;
  final String? parentName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(categoryTemplateProvider(category.id));
    return switch (t) {
      AsyncData(:final value) => _TemplateEditor(category: category, parentName: parentName, initial: value),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(title: Text(category.name)),
        body: Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.error,
            message: error is CatalogFailure ? error.message : 'Modèle introuvable.',
          ),
        ),
      ),
      _ => const Scaffold(
        body: Center(child: CircularProgressIndicator(color: MmColors.primary)),
      ),
    };
  }
}

class _TemplateEditor extends ConsumerStatefulWidget {
  const _TemplateEditor({required this.category, required this.parentName, required this.initial});

  final CatalogCategory category;
  final String? parentName;
  final TypeTemplate initial;

  @override
  ConsumerState<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends ConsumerState<_TemplateEditor> {
  late List<ProductChoice> _choices = [...widget.initial.choices];
  late List<TemplateFeature> _features = [...widget.initial.features];
  late String? _inherited = widget.initial.inheritedFrom;
  bool _saving = false;
  String? _error;

  Future<void> _run(Future<TypeTemplate> Function() action, String done) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final t = await action();
      ref.invalidate(categoryTemplateProvider(widget.category.id));
      setState(() {
        _choices = [...t.choices];
        _features = [...t.features];
        _inherited = t.inheritedFrom;
      });
      if (mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _save() {
    if (_choices.length + _features.length == 0 && _inherited != null) return;
    _run(
      () => ref
          .read(catalogRepositoryProvider)
          .saveCategoryTemplate(widget.category.id, TypeTemplate(choices: _choices, features: _features)),
      'Modèle enregistré',
    );
  }

  Future<void> _editChoice([int? i]) async {
    final r = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _ChoiceSheet(choice: i == null ? null : _choices[i]),
    );
    if (r == null) return;
    setState(() {
      if (r == _delete && i != null) {
        _choices.removeAt(i);
      } else if (r is ProductChoice) {
        i == null ? _choices.add(r) : _choices[i] = r;
      }
    });
  }

  Future<void> _editFeature([int? i]) async {
    final r = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _FeatureSheet(feature: i == null ? null : _features[i]),
    );
    if (r == null) return;
    setState(() {
      if (r == _delete && i != null) {
        _features.removeAt(i);
      } else if (r is TemplateFeature) {
        i == null ? _features.add(r) : _features[i] = r;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.category;
    final muted = const TextStyle(fontSize: 13, color: MmColors.inkMuted);
    return Scaffold(
      appBar: AppBar(title: Text(c.name, overflow: TextOverflow.ellipsis)),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          Text(
            [
              if (widget.parentName != null) 'Type de produit de « ${widget.parentName} ».',
              'Ce modèle est proposé aux vendeurs quand ils créent un article de ce type.',
            ].join(' '),
            style: muted,
          ),
          if (_inherited != null) ...[
            const SizedBox(height: MmSpace.s3),
            MmBanner(
              kind: MmBannerKind.info,
              message: 'Modèle repris de « $_inherited ». Enregistrer crée un modèle propre à ce type.',
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: MmSpace.s3),
            MmBanner(kind: MmBannerKind.error, message: _error!),
          ],
          const SizedBox(height: MmSpace.s3),
          MmTile(
            title: 'Choix du client',
            icon: Icons.tune,
            children: [
              for (var i = 0; i < _choices.length; i++)
                _Row(
                  key: ValueKey('tpl-choice-$i'),
                  title: _choices[i].name,
                  subtitle: [
                    _choices[i].color ? 'Couleurs avec pastille' : 'Liste',
                    if (_choices[i].values.isNotEmpty) _choices[i].values.map((v) => v.value).join(', '),
                  ].join(' : '),
                  tags: [if (_choices[i].price) 'Change le prix'],
                  onTap: () => _editChoice(i),
                ),
              OutlinedButton.icon(
                key: const ValueKey('tpl-add-choice'),
                onPressed: () => _editChoice(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Ajouter un choix'),
              ),
              Text('Le vendeur peut ajouter ses propres valeurs.', style: muted),
            ],
          ),
          const SizedBox(height: MmSpace.s4),
          MmTile(
            title: 'Caractéristiques',
            icon: Icons.info_outline,
            children: [
              for (var i = 0; i < _features.length; i++)
                _Row(
                  key: ValueKey('tpl-feature-$i'),
                  title: _features[i].name,
                  subtitle: _features[i].list ? 'Liste : ${_features[i].values.join(', ')}' : 'Texte libre',
                  tags: [if (_features[i].required) 'Obligatoire'],
                  onTap: () => _editFeature(i),
                ),
              OutlinedButton.icon(
                key: const ValueKey('tpl-add-feature'),
                onPressed: () => _editFeature(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Ajouter une caractéristique'),
              ),
            ],
          ),
          const SizedBox(height: MmSpace.s3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline, size: 18, color: MmColors.inkMuted),
              const SizedBox(width: MmSpace.s2),
              Expanded(child: Text('Modifier ce modèle ne change pas les articles déjà en vente.', style: muted)),
            ],
          ),
          if (_inherited == null && c.parentId != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('tpl-reset'),
                onPressed: _saving
                    ? null
                    : () => _run(
                        () => ref.read(catalogRepositoryProvider).resetCategoryTemplate(c.id),
                        'Le type reprend le modèle de sa catégorie',
                      ),
                child: const Text('Reprendre le modèle de la catégorie'),
              ),
            ),
        ],
      ),
      bottomNavigationBar: MmActionBar(
        children: [MmButton(label: 'Enregistrer', loading: _saving, onPressed: _saving ? null : _save)],
      ),
    );
  }
}

const _delete = 'delete';

class _Row extends StatelessWidget {
  const _Row({super.key, required this.title, required this.subtitle, required this.tags, required this.onTap});

  final String title;
  final String subtitle;
  final List<String> tags;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: MmColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(subtitle, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                if (tags.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final t in tags)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: t == 'Obligatoire' ? const Color(0xFFFFF4C2) : const Color(0xFFE2EFE3),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(t, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: MmColors.inkMuted),
        ],
      ),
    ),
  );
}

/// Valeurs d'une liste : puces à retirer et champ pour en ajouter.
class _ValuesField extends StatefulWidget {
  const _ValuesField({required this.values, required this.onChanged, this.color = false});

  final List<ChoiceValue> values;
  final ValueChanged<List<ChoiceValue>> onChanged;
  final bool color;

  @override
  State<_ValuesField> createState() => _ValuesFieldState();
}

class _ValuesFieldState extends State<_ValuesField> {
  final _add = TextEditingController();

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  void _push() {
    final v = _add.text.trim().replaceAll('·', '').replaceAll('|', '');
    _add.clear();
    if (v.isEmpty || widget.values.any((x) => x.value.toLowerCase() == v.toLowerCase())) return;
    widget.onChanged([...widget.values, ChoiceValue(v, hex: widget.color ? '#111827' : null)]);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final v in widget.values)
            InputChip(
              label: Text(v.value),
              avatar: widget.color ? ColorDot(hex: v.hex, size: 16) : null,
              onDeleted: () => widget.onChanged([...widget.values]..remove(v)),
              deleteButtonTooltipMessage: 'Retirer ${v.value}',
            ),
        ],
      ),
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('tpl-new-value'),
              controller: _add,
              maxLength: 40,
              decoration: const InputDecoration(hintText: 'Nouvelle valeur', counterText: '', isDense: true),
              onSubmitted: (_) => _push(),
            ),
          ),
          TextButton(onPressed: _push, child: const Text('Ajouter')),
        ],
      ),
    ],
  );
}

class _ChoiceSheet extends StatefulWidget {
  const _ChoiceSheet({this.choice});

  final ProductChoice? choice;

  @override
  State<_ChoiceSheet> createState() => _ChoiceSheetState();
}

class _ChoiceSheetState extends State<_ChoiceSheet> {
  late final _name = TextEditingController(text: widget.choice?.name);
  late bool _color = widget.choice?.color ?? false;
  late bool _price = widget.choice?.price ?? false;
  late List<ChoiceValue> _values = [...?widget.choice?.values];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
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
        spacing: MmSpace.s2,
        children: [
          Text(
            widget.choice == null ? 'Nouveau choix' : 'Modifier le choix',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          TextField(
            key: const ValueKey('tpl-choice-name'),
            controller: _name,
            maxLength: 40,
            decoration: const InputDecoration(labelText: 'Nom', hintText: 'Ex. Stockage, Pointure, Poids'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _color,
            onChanged: (v) => setState(() => _color = v),
            title: const Text('Couleurs avec pastille'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _price,
            onChanged: (v) => setState(() => _price = v),
            title: const Text('Le prix change selon ce choix'),
            subtitle: const Text('Proposé par défaut au vendeur'),
          ),
          const Text('Valeurs proposées', style: TextStyle(fontWeight: FontWeight.w600)),
          _ValuesField(values: _values, color: _color, onChanged: (v) => setState(() => _values = v)),
          const SizedBox(height: MmSpace.s2),
          MmButton(
            label: 'Valider',
            onPressed: () {
              final n = _name.text.trim();
              if (n.isEmpty) return;
              Navigator.pop(context, ProductChoice(name: n, color: _color, price: _price, values: _values));
            },
          ),
          if (widget.choice != null)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: MmColors.error),
              onPressed: () => Navigator.pop(context, _delete),
              child: const Text('Retirer ce choix'),
            ),
        ],
      ),
    ),
  );
}

class _FeatureSheet extends StatefulWidget {
  const _FeatureSheet({this.feature});

  final TemplateFeature? feature;

  @override
  State<_FeatureSheet> createState() => _FeatureSheetState();
}

class _FeatureSheetState extends State<_FeatureSheet> {
  late final _name = TextEditingController(text: widget.feature?.name);
  late bool _list = widget.feature?.list ?? false;
  late bool _required = widget.feature?.required ?? false;
  late List<ChoiceValue> _values = [for (final v in widget.feature?.values ?? const <String>[]) ChoiceValue(v)];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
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
        spacing: MmSpace.s2,
        children: [
          Text(
            widget.feature == null ? 'Nouvelle caractéristique' : 'Modifier la caractéristique',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          TextField(
            key: const ValueKey('tpl-feature-name'),
            controller: _name,
            maxLength: 40,
            decoration: const InputDecoration(labelText: 'Nom', hintText: 'Ex. État, Garantie, Origine'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _list,
            onChanged: (v) => setState(() => _list = v),
            title: const Text('Choix dans une liste'),
            subtitle: const Text('Sinon : texte libre'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _required,
            onChanged: (v) => setState(() => _required = v),
            title: const Text('Obligatoire'),
          ),
          if (_list) _ValuesField(values: _values, onChanged: (v) => setState(() => _values = v)),
          const SizedBox(height: MmSpace.s2),
          MmButton(
            label: 'Valider',
            onPressed: () {
              final n = _name.text.trim();
              if (n.isEmpty || (_list && _values.isEmpty)) return;
              Navigator.pop(
                context,
                TemplateFeature(
                  name: n,
                  list: _list,
                  required: _required,
                  values: _list ? [for (final v in _values) v.value] : const [],
                ),
              );
            },
          ),
          if (widget.feature != null)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: MmColors.error),
              onPressed: () => Navigator.pop(context, _delete),
              child: const Text('Retirer cette caractéristique'),
            ),
        ],
      ),
    ),
  );
}
