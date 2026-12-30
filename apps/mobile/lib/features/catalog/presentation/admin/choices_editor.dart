import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/tokens.g.dart';
import '../../domain/catalog_helpers.dart';
import '../shop/shop_widgets.dart' show ColorDot;

/// Choix en cours de saisie : valeurs proposées (modèle du type, valeurs ajoutées) et valeurs cochées.
class ChoiceDraft {
  ChoiceDraft({
    required this.name,
    this.color = false,
    this.price = false,
    List<ChoiceValue>? offered,
    List<String>? picked,
  }) : offered = offered ?? [],
       picked = picked ?? [];

  final String name;
  final bool color;
  bool price;
  final List<ChoiceValue> offered;
  final List<String> picked;

  String get key => name.toLowerCase();
  bool isPicked(String v) => picked.any((p) => p.toLowerCase() == v.toLowerCase());

  /// Valeurs cochées, dans l'ordre proposé.
  List<ChoiceValue> get pickedValues => [
    for (final v in offered)
      if (isPicked(v.value)) v,
  ];

  void addOffered(ChoiceValue v) {
    final i = offered.indexWhere((o) => o.value.toLowerCase() == v.value.toLowerCase());
    if (i < 0) {
      offered.add(v);
    } else if (offered[i].hex == null && v.hex != null) {
      offered[i] = offered[i].copyWith(hex: v.hex);
    }
  }
}

/// Choix du client, prix par combinaison et caractéristiques d'un article (maquettes V6 validées, B72).
class ChoicesController extends ChangeNotifier {
  ChoicesController([ProductOptions? options]) {
    for (final c in options?.choices ?? const <ProductChoice>[]) {
      choices.add(
        ChoiceDraft(
          name: c.name,
          color: c.color,
          price: c.price,
          offered: [...c.values],
          picked: [for (final v in c.values) v.value],
        ),
      );
    }
    for (final p in options?.prices ?? const <ComboPrice>[]) {
      _prices[p.key] = TextEditingController(text: p.price?.toString() ?? '');
      if (!p.available) _off.add(p.key);
    }
    for (final f in options?.features ?? const <ProductFeature>[]) {
      _features[f.name.toLowerCase()] = TextEditingController(text: f.value);
      _featureNames[f.name.toLowerCase()] = f.name;
    }
  }

  final List<ChoiceDraft> choices = [];
  final Map<String, TextEditingController> _prices = {};
  final Set<String> _off = {};
  final Map<String, TextEditingController> _features = {};
  final Map<String, String> _featureNames = {};
  TypeTemplate template = TypeTemplate.empty;

  /// Choix du modèle du type : valeurs proposées ajoutées, choix absents ajoutés sans valeur cochée.
  /// [replace] (nouvel article) : les choix sans valeur cochée qui ne sont plus dans le modèle sont retirés.
  void applyTemplate(TypeTemplate t, {bool replace = false}) {
    template = t;
    if (replace) {
      choices.removeWhere((d) => d.picked.isEmpty && !t.choices.any((c) => c.key == d.key));
    }
    for (final c in t.choices) {
      final d = choices.where((d) => d.key == c.key).firstOrNull;
      if (d == null) {
        choices.add(ChoiceDraft(name: c.name, color: c.color, price: c.price, offered: [...c.values]));
      } else {
        for (final v in c.values) {
          d.addOffered(v);
        }
        if (d.picked.isEmpty) d.price = c.price;
      }
    }
  }

  void changed() => notifyListeners();

  void toggle(ChoiceDraft d, String value) {
    d.isPicked(value) ? d.picked.removeWhere((p) => p.toLowerCase() == value.toLowerCase()) : d.picked.add(value);
    notifyListeners();
  }

  void addValues(ChoiceDraft d, List<ChoiceValue> values) {
    for (final v in values) {
      d.addOffered(v);
      if (!d.isPicked(v.value)) d.picked.add(v.value);
    }
    notifyListeners();
  }

  void remove(ChoiceDraft d) {
    choices.remove(d);
    notifyListeners();
  }

  /// Faux si un choix porte déjà ce nom.
  bool addChoice(String name, {required bool color, List<ChoiceValue> values = const []}) {
    final n = name.trim();
    if (n.isEmpty || choices.any((d) => d.key == n.toLowerCase())) return false;
    final d = ChoiceDraft(name: n, color: color);
    choices.add(d);
    addValues(d, values);
    return true;
  }

  void setPrice(ChoiceDraft d, bool on) {
    d.price = on;
    notifyListeners();
  }

  List<ChoiceDraft> get active => [
    for (final d in choices)
      if (d.picked.isNotEmpty) d,
  ];

  List<ChoiceDraft> get priceChoices => [
    for (final d in active)
      if (d.price) d,
  ];

  /// Combinaisons des choix qui changent le prix (« 512 Go + 12 Go »).
  List<List<String>> get combos {
    final p = priceChoices;
    if (p.isEmpty) return const [];
    return combinations([
      for (final d in p) [for (final v in d.pickedValues) v.value],
    ]);
  }

  static String keyOf(List<String> values) => values.map((v) => v.toLowerCase()).join('|');

  TextEditingController priceField(List<String> values) =>
      _prices.putIfAbsent(keyOf(values), TextEditingController.new);

  bool available(List<String> values) => !_off.contains(keyOf(values));

  void setAvailable(List<String> values, bool on) {
    on ? _off.remove(keyOf(values)) : _off.add(keyOf(values));
    notifyListeners();
  }

  int get combinationCount => active.fold(1, (n, d) => n * d.picked.length);

  List<ProductChoice> choicesForSave() => [
    for (final d in active) ProductChoice(name: d.name, color: d.color, price: d.price, values: d.pickedValues),
  ];

  List<ComboPrice> pricesForSave() => [
    for (final c in combos) ComboPrice(values: c, price: _fcfa(priceField(c).text), available: available(c)),
  ];

  TextEditingController featureField(String name) {
    _featureNames.putIfAbsent(name.toLowerCase(), () => name);
    return _features.putIfAbsent(name.toLowerCase(), TextEditingController.new);
  }

  String featureValue(String name) => _features[name.toLowerCase()]?.text.trim() ?? '';

  void setFeature(String name, String value) {
    featureField(name).text = value;
    notifyListeners();
  }

  /// Caractéristiques saisies hors du modèle (articles d'avant, autre type).
  List<String> get extraFeatures => [
    for (final e in _featureNames.entries)
      if (!template.features.any((f) => f.name.toLowerCase() == e.key)) e.value,
  ];

  List<ProductFeature> featuresForSave() => [
    for (final f in template.features)
      if (featureValue(f.name).isNotEmpty) ProductFeature(f.name, featureValue(f.name)),
    for (final n in extraFeatures)
      if (featureValue(n).isNotEmpty) ProductFeature(n, featureValue(n)),
  ];

  /// Caractéristique obligatoire non remplie (null : tout est bon).
  String? get missingRequired =>
      template.features.where((f) => f.required && featureValue(f.name).isEmpty).firstOrNull?.name;

  @override
  void dispose() {
    for (final c in [..._prices.values, ..._features.values]) {
      c.dispose();
    }
    super.dispose();
  }
}

/// Montant saisi (espaces et points de milliers acceptés) ; null si vide ou invalide.
int? _fcfa(String input) {
  final digits = input.replaceAll(RegExp(r'[\s\u202f.,]'), '');
  if (digits.isEmpty || !RegExp(r'^\d{1,9}$').hasMatch(digits)) return null;
  return int.parse(digits);
}

Color _hex(String? hex) {
  final h = hex == null ? null : normalizeHex(hex);
  return h == null ? MmColors.background : Color(int.parse('FF${h.substring(1)}', radix: 16));
}

Widget _hint(String t) => Text(t, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted));

/// Bloc « Choix du client » (maquettes V6-Article-Telephone et V6-Article-Poids).
class ChoicesTile extends StatelessWidget {
  const ChoicesTile({super.key, required this.controller, required this.basePrice, required this.palette});

  final ChoicesController controller;
  final int? basePrice;

  /// Teintes proposées pour une couleur ajoutée (Paramètres › Catalogue).
  final List<String> palette;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final fromTemplate = c.template.choices.isNotEmpty;
    return MmTile(
      title: 'Choix du client',
      icon: Icons.tune,
      children: [
        _hint(
          fromTemplate
              ? 'Proposés pour ce type de produit. Gardez ceux qui servent, ajoutez une valeur avec « Autre ».'
              : c.choices.isEmpty
              ? 'Aucun choix proposé pour ce type : l’article se vend tel quel.'
              : 'Cochez les valeurs que vous vendez.',
        ),
        for (final d in c.choices) _ChoiceBox(draft: d, controller: c, palette: palette),
        OutlinedButton.icon(
          key: const ValueKey('add-choice'),
          onPressed: () => _addChoice(context),
          icon: const Icon(Icons.add, size: 18),
          label: Text(c.choices.isEmpty ? 'Ajouter un choix (taille, couleur, poids…)' : 'Ajouter un choix'),
        ),
        if (c.combinationCount > 300)
          Text(
            '${c.combinationCount} combinaisons : 300 au plus. Retirez des valeurs.',
            style: const TextStyle(color: MmColors.error, fontWeight: FontWeight.w600),
          ),
        if (c.active.isNotEmpty) _PriceBlock(controller: c, basePrice: basePrice),
      ],
    );
  }

  Future<void> _addChoice(BuildContext context) async {
    final r = await showDialog<({String name, bool color, List<ChoiceValue> values})>(
      context: context,
      builder: (_) => const _NewChoiceDialog(),
    );
    if (r == null || r.name.trim().isEmpty) return;
    if (!controller.addChoice(r.name, color: r.color, values: r.values)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Le choix « ${r.name.trim()} » existe déjà.')));
      }
      return;
    }
    // Des couleurs : chacune a sa teinte, on les ajoute dans la foulée.
    if (r.color && context.mounted) await _askValues(context, controller, controller.choices.last, palette);
  }
}

Future<void> _askValues(BuildContext context, ChoicesController controller, ChoiceDraft d, List<String> palette) async {
  final r = await showDialog<List<ChoiceValue>>(
    context: context,
    builder: (_) => d.color ? _ColorsDialog(choice: d.name, palette: palette) : _ValuesDialog(choice: d.name),
  );
  if (r != null && r.isNotEmpty) controller.addValues(d, r);
}

/// Champ « Valeurs, séparées par ; » et aperçu de ce qui sera ajouté (maquette L1-1).
class _ValuesField extends StatelessWidget {
  const _ValuesField({required this.controller, required this.onChanged, this.autofocus = false});

  final TextEditingController controller;
  final VoidCallback onChanged;
  final bool autofocus;

  static bool tooLong(List<String> values) => values.any((v) => v.length > 40);

  @override
  Widget build(BuildContext context) {
    final values = splitValues(controller.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('other-value'),
          controller: controller,
          autofocus: autofocus,
          maxLines: 3,
          minLines: 1,
          onChanged: (_) => onChanged(),
          decoration: InputDecoration(
            labelText: 'Valeurs, séparées par ;',
            hintText: 'Ex. S ; M ; L ; XL',
            errorText: tooLong(values) ? '40 caractères au plus par valeur.' : null,
          ),
        ),
        if (values.isNotEmpty) ...[
          const SizedBox(height: 10),
          _hint(values.length == 1 ? '1 valeur sera ajoutée' : '${values.length} valeurs seront ajoutées'),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final v in values) _Ready(v)]),
        ],
      ],
    );
  }
}

class _Ready extends StatelessWidget {
  const _Ready(this.label, {this.hex});

  final String label;
  final String? hex;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(999)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        hex == null ? const Icon(Icons.check, size: 15, color: MmColors.primary) : ColorDot(hex: hex, size: 15),
        Flexible(
          child: Text(label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
        ),
      ],
    ),
  );
}

/// Nom d'un nouveau choix et ses valeurs ; ou des couleurs, ajoutées juste après.
class _NewChoiceDialog extends StatefulWidget {
  const _NewChoiceDialog();

  @override
  State<_NewChoiceDialog> createState() => _NewChoiceDialogState();
}

class _NewChoiceDialogState extends State<_NewChoiceDialog> {
  final _name = TextEditingController();
  final _values = TextEditingController();
  bool _color = false;

  @override
  void dispose() {
    _name.dispose();
    _values.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final values = _color ? const <String>[] : splitValues(_values.text);
    return AlertDialog(
      title: const Text('Nouveau choix'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('new-choice-name'),
              controller: _name,
              autofocus: true,
              maxLength: 40,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Nom', hintText: 'Ex. Pointure, Contenance, Parfum'),
            ),
            if (!_color) _ValuesField(controller: _values, onChanged: () => setState(() {})),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _color,
              onChanged: (v) => setState(() => _color = v),
              title: const Text('Ce sont des couleurs'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          key: const ValueKey('new-choice-add'),
          onPressed: _name.text.trim().isEmpty || _ValuesField.tooLong(values)
              ? null
              : () => Navigator.pop(context, (
                  name: _name.text,
                  color: _color,
                  values: [for (final v in values) ChoiceValue(v)],
                )),
          child: Text(
            _color
                ? 'Choisir les couleurs'
                : values.length > 1
                ? 'Ajouter les ${values.length}'
                : 'Ajouter',
          ),
        ),
      ],
    );
  }
}

class _ChoiceBox extends StatelessWidget {
  const _ChoiceBox({required this.draft, required this.controller, required this.palette});

  final ChoiceDraft draft;
  final ChoicesController controller;
  final List<String> palette;

  @override
  Widget build(BuildContext context) {
    final d = draft;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 2, 4, 12),
      decoration: BoxDecoration(
        border: Border.all(color: MmColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              ),
              TextButton(
                key: ValueKey('remove-choice-${d.key}'),
                style: TextButton.styleFrom(foregroundColor: MmColors.error),
                onPressed: () => controller.remove(d),
                child: Text('Retirer', semanticsLabel: 'Retirer le choix ${d.name}'),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final v in d.offered)
                  FilterChip(
                    key: ValueKey('value-${d.key}-${v.value}'),
                    label: Text(v.value),
                    avatar: d.color ? ColorDot(hex: v.hex, size: 16) : null,
                    showCheckmark: !d.color,
                    selected: d.isPicked(v.value),
                    onSelected: (_) => controller.toggle(d, v.value),
                  ),
                ActionChip(
                  key: ValueKey('other-${d.key}'),
                  avatar: const Icon(Icons.add, size: 16),
                  label: const Text('Autre'),
                  onPressed: () => _askValues(context, controller, d, palette),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Autres valeurs d'un choix, en une fois.
class _ValuesDialog extends StatefulWidget {
  const _ValuesDialog({required this.choice});

  final String choice;

  @override
  State<_ValuesDialog> createState() => _ValuesDialogState();
}

class _ValuesDialogState extends State<_ValuesDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final values = splitValues(_text.text);
    return AlertDialog(
      title: Text('${widget.choice} : autres valeurs'),
      content: SingleChildScrollView(
        child: _ValuesField(controller: _text, autofocus: true, onChanged: () => setState(() {})),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          onPressed: values.isEmpty || _ValuesField.tooLong(values)
              ? null
              : () => Navigator.pop(context, [for (final v in values) ChoiceValue(v)]),
          child: Text(values.length > 1 ? 'Ajouter les ${values.length}' : 'Ajouter'),
        ),
      ],
    );
  }
}

/// Couleurs : la fenêtre reste ouverte, chacune a son nom et sa teinte (maquette L1-2).
class _ColorsDialog extends StatefulWidget {
  const _ColorsDialog({required this.choice, required this.palette});

  final String choice;
  final List<String> palette;

  @override
  State<_ColorsDialog> createState() => _ColorsDialogState();
}

class _ColorsDialogState extends State<_ColorsDialog> {
  final _name = TextEditingController();
  final _ready = <ChoiceValue>[];
  String _hexValue = '#111827';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add() {
    final v = _name.text.replaceAll(RegExp('[·|;]'), '').trim();
    if (v.isEmpty) return;
    _ready
      ..removeWhere((r) => r.value.toLowerCase() == v.toLowerCase())
      ..add(ChoiceValue(v, hex: _hexValue));
    _name.clear();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.choice} : autres valeurs'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (_ready.isNotEmpty) ...[
            _hint(_ready.length == 1 ? '1 couleur prête' : '${_ready.length} couleurs prêtes'),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final r in _ready) _Ready(r.value, hex: r.hex)]),
          ],
          TextField(
            key: const ValueKey('color-name'),
            controller: _name,
            autofocus: true,
            maxLength: 40,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => setState(_add),
            decoration: const InputDecoration(labelText: 'Nom de la couleur'),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final h in widget.palette)
                Semantics(
                  button: true,
                  selected: normalizeHex(h) == _hexValue,
                  label: 'Teinte $h',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _hexValue = normalizeHex(h) ?? _hexValue),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: _hex(h),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: normalizeHex(h) == _hexValue ? MmColors.primary : MmColors.border,
                          width: normalizeHex(h) == _hexValue ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          OutlinedButton.icon(
            key: const ValueKey('color-add'),
            onPressed: _name.text.trim().isEmpty ? null : () => setState(_add),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Ajouter cette couleur'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(
        key: const ValueKey('colors-done'),
        // Un nom déjà tapé compte aussi.
        onPressed: _ready.isEmpty && _name.text.trim().isEmpty
            ? null
            : () {
                _add();
                Navigator.pop(context, _ready);
              },
        child: const Text('Terminer'),
      ),
    ],
  );
}

class _PriceBlock extends StatelessWidget {
  const _PriceBlock({required this.controller, required this.basePrice});

  final ChoicesController controller;
  final int? basePrice;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final combos = c.combos;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: MmColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          const Text('Prix selon le choix', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const Text('Le prix change selon', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in c.active)
                FilterChip(
                  key: ValueKey('price-by-${d.key}'),
                  label: Text(d.name),
                  selected: d.price,
                  onSelected: (v) => c.setPrice(d, v),
                ),
            ],
          ),
          if (combos.isEmpty)
            _hint('Un seul prix : celui de l’article.')
          else ...[
            _hint('Une ligne par combinaison. Laissé vide : prix de l’article. Coupez ce que vous n’avez pas.'),
            for (final v in combos)
              Row(
                children: [
                  Expanded(
                    child: Text(v.join(' + '), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      key: ValueKey('combo-price-${ChoicesController.keyOf(v)}'),
                      controller: c.priceField(v),
                      enabled: c.available(v),
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.right,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: !c.available(v)
                            ? 'Indisponible'
                            : basePrice == null
                            ? 'Prix'
                            : '$basePrice F',
                      ),
                    ),
                  ),
                  Semantics(
                    label: 'Disponible : ${v.join(' + ')}',
                    child: Switch(
                      key: ValueKey('combo-on-${ChoicesController.keyOf(v)}'),
                      value: c.available(v),
                      onChanged: (on) => c.setAvailable(v, on),
                    ),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

/// Bloc « Caractéristiques » (maquettes V6) : liste ou texte libre, obligatoires marquées d'un astérisque.
class FeaturesTile extends StatelessWidget {
  const FeaturesTile({super.key, required this.controller});

  final ChoicesController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = c.template;
    if (t.features.isEmpty && c.extraFeatures.isEmpty) return const SizedBox.shrink();
    Widget label(String name, {bool required = false}) => Text.rich(
      TextSpan(
        children: [
          TextSpan(text: name),
          if (required)
            const TextSpan(
              text: ' *',
              style: TextStyle(color: MmColors.error),
            )
          else
            const TextSpan(
              text: ' (facultatif)',
              style: TextStyle(fontWeight: FontWeight.w400, color: MmColors.inkMuted),
            ),
        ],
      ),
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    );
    return MmTile(
      title: 'Caractéristiques',
      icon: Icons.info_outline,
      children: [
        for (final f in t.features)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              label(f.name, required: f.required),
              if (f.list)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final v in f.values)
                      ChoiceChip(
                        key: ValueKey('feature-${f.name}-$v'),
                        label: Text(v),
                        selected: c.featureValue(f.name) == v,
                        onSelected: (on) => c.setFeature(f.name, on ? v : ''),
                      ),
                  ],
                )
              else
                TextField(
                  key: ValueKey('feature-${f.name}'),
                  controller: c.featureField(f.name),
                  maxLength: 200,
                  decoration: const InputDecoration(isDense: true, counterText: ''),
                ),
            ],
          ),
        for (final n in c.extraFeatures)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              label(n),
              TextField(
                key: ValueKey('feature-$n'),
                controller: c.featureField(n),
                maxLength: 200,
                decoration: const InputDecoration(isDense: true, counterText: ''),
              ),
            ],
          ),
        _hint('Affichées sur la fiche de l’article.'),
      ],
    );
  }
}
