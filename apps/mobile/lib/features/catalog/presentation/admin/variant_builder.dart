import 'package:material_ui/material_ui.dart';

import '../../../../design_system/tokens.g.dart';
import '../../domain/catalog_helpers.dart';

const builderSizes = ['S', 'M', 'L', 'XL', 'XXL', 'XXXL', 'XXXXL'];

/// Saisie des tailles, couleurs et quantités d'un article (D72). Tenue hors du widget pour être lue à
/// l'enregistrement de l'article.
class VariantBuilderController extends ChangeNotifier {
  final List<String> sizes = [];
  final List<({TextEditingController name, String hex})> colors = [(name: TextEditingController(), hex: '#111827')];
  final Map<String, int> quantities = {};

  List<VariantDraft> get drafts =>
      builderVariants(sizes, [for (final c in colors) (name: c.name.text, hex: c.hex)], quantities);

  void toggleSize(String s) {
    if (sizes.contains(s)) {
      sizes.remove(s);
    } else {
      sizes.add(s);
      final order = [...builderSizes, ...sizes.where((x) => !builderSizes.contains(x))];
      sizes.sort((a, b) => order.indexOf(a).compareTo(order.indexOf(b)));
    }
    notifyListeners();
  }

  void addCustomSize(String raw) {
    final s = raw.trim().toUpperCase();
    if (s.isEmpty || s.length > 20 || sizes.contains(s)) return;
    sizes.add(s);
    notifyListeners();
  }

  void addColor() {
    colors.add((name: TextEditingController(), hex: '#FFFFFF'));
    notifyListeners();
  }

  void removeColor(int i) {
    colors.removeAt(i).name.dispose();
    notifyListeners();
  }

  void setHex(int i, String hex) {
    colors[i] = (name: colors[i].name, hex: hex);
    notifyListeners();
  }

  void setQuantity(String key, int q) {
    quantities[key] = q.clamp(0, 100000);
    notifyListeners();
  }

  void setAll(int q) {
    for (final d in drafts) {
      quantities[comboKey(d.size, d.colorName)] = q.clamp(0, 100000);
    }
    notifyListeners();
  }

  void changed() => notifyListeners();

  @override
  void dispose() {
    for (final c in colors) {
      c.name.dispose();
    }
    super.dispose();
  }
}

Color _color(String hex) {
  final h = normalizeHex(hex);
  return h == null ? MmColors.surfaceMuted : Color(int.parse('FF${h.substring(1)}', radix: 16));
}

/// Tailles à cocher (ou ajoutées à la main), couleurs nommées avec leur teinte, quantité par combinaison. Sans la
/// permission « Stock », les quantités sont masquées (les variantes se créent à 0).
class VariantBuilder extends StatefulWidget {
  const VariantBuilder({super.key, required this.controller, required this.canStock});

  final VariantBuilderController controller;
  final bool canStock;

  @override
  State<VariantBuilder> createState() => _VariantBuilderState();
}

class _VariantBuilderState extends State<VariantBuilder> {
  final _custom = TextEditingController();
  final _same = TextEditingController();

  VariantBuilderController get c => widget.controller;

  @override
  void dispose() {
    _custom.dispose();
    _same.dispose();
    super.dispose();
  }

  Future<void> _pickHex(int i) async {
    final hex = TextEditingController(text: c.colors[i].hex);
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Teinte de la couleur'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final h in const [
                  '#111827',
                  '#FFFFFF',
                  '#6B7280',
                  '#DC2626',
                  '#F97316',
                  '#FACC15',
                  '#16A34A',
                  '#0EA5E9',
                  '#1D4ED8',
                  '#7C3AED',
                  '#DB2777',
                  '#92400E',
                ])
                  InkWell(
                    onTap: () => Navigator.pop(ctx, h),
                    customBorder: const CircleBorder(),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: _color(h),
                        shape: BoxShape.circle,
                        border: Border.all(color: MmColors.border),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: hex,
              decoration: const InputDecoration(labelText: 'Code #RRGGBB', border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(ctx, normalizeHex(hex.text)), child: const Text('Choisir')),
        ],
      ),
    );
    hex.dispose();
    if (picked != null) c.setHex(i, picked);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: c,
    builder: (context, _) {
      final text = Theme.of(context).textTheme;
      final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
      final title = text.titleSmall?.copyWith(fontWeight: FontWeight.w700);
      final all = [...builderSizes, ...c.sizes.where((s) => !builderSizes.contains(s))];
      final drafts = c.drafts;
      final units = drafts.fold<int>(0, (a, d) => a + d.quantity);
      final named = cleanColors([for (final x in c.colors) (name: x.name.text, hex: x.hex)]);
      final rows = named.isEmpty ? <BuilderColor?>[null] : <BuilderColor?>[...named];
      final cols = c.sizes.isEmpty ? <String?>[null] : <String?>[...c.sizes];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Tailles', style: title),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in all)
                FilterChip(
                  key: ValueKey('vb-size-$s'),
                  label: Text(s),
                  selected: c.sizes.contains(s),
                  showCheckmark: false,
                  selectedColor: MmColors.primary,
                  onSelected: (_) => c.toggleSize(s),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('vb-custom-size'),
                  controller: _custom,
                  maxLength: 20,
                  decoration: const InputDecoration(
                    hintText: 'Autre taille (ex. 38)',
                    counterText: '',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (v) {
                    c.addCustomSize(v);
                    _custom.clear();
                  },
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () {
                  c.addCustomSize(_custom.text);
                  _custom.clear();
                },
                child: const Text('Ajouter'),
              ),
            ],
          ),
          Text('Aucune taille cochée : article sans taille (sac, accessoire…).', style: muted),
          const SizedBox(height: 16),
          Text('Couleurs disponibles', style: title),
          const SizedBox(height: 6),
          for (var i = 0; i < c.colors.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Semantics(
                    button: true,
                    label: 'Teinte de la couleur ${i + 1}',
                    child: InkWell(
                      key: ValueKey('vb-hex-$i'),
                      onTap: () => _pickHex(i),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: _color(c.colors[i].hex),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: MmColors.border),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: ValueKey('vb-color-$i'),
                      controller: c.colors[i].name,
                      maxLength: 40,
                      onChanged: (_) => c.changed(),
                      decoration: const InputDecoration(
                        hintText: 'Nom de la couleur (ex. Noir)',
                        counterText: '',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Retirer la couleur',
                    onPressed: () => c.removeColor(i),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('vb-add-color'),
              onPressed: c.addColor,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Ajouter une couleur'),
            ),
          ),
          Text('Aucune couleur nommée : article d’une seule couleur.', style: muted),
          const SizedBox(height: 16),
          Text(
            widget.canStock
                ? 'Quantité en stock (${drafts.length} variante${drafts.length > 1 ? 's' : ''}, '
                      '$units pièce${units > 1 ? 's' : ''})'
                : 'Variantes (${drafts.length})',
            key: const ValueKey('vb-summary'),
            style: title,
          ),
          const SizedBox(height: 6),
          if (!widget.canStock)
            Text(
              'Les quantités se saisissent dans Stock (permission « Stock » requise). Les variantes seront créées à 0.',
              style: muted,
            )
          else ...[
            if (drafts.length > 1)
              Row(
                children: [
                  SizedBox(
                    width: 80,
                    child: TextField(
                      key: const ValueKey('vb-same'),
                      controller: _same,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.right,
                      decoration: const InputDecoration(hintText: 'Qté', isDense: true, border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: TextButton(
                      key: const ValueKey('vb-same-apply'),
                      onPressed: () {
                        final q = int.tryParse(_same.text.trim());
                        if (q != null) c.setAll(q);
                      },
                      child: const Text('Même quantité partout', overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 8),
            for (final color in rows)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: MmColors.fieldOnTile,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: MmColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (color != null) ...[
                          Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: _color(color.hex),
                              shape: BoxShape.circle,
                              border: Border.all(color: MmColors.border),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(color?.name ?? 'Unique', style: const TextStyle(fontWeight: FontWeight.w600)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        for (final s in cols)
                          _QtyField(
                            key: ValueKey('vb-qty-${comboKey(s, color?.name)}'),
                            label: s,
                            value: c.quantities[comboKey(s, color?.name)] ?? 0,
                            onChanged: (q) => c.setQuantity(comboKey(s, color?.name), q),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ],
      );
    },
  );
}

class _QtyField extends StatefulWidget {
  const _QtyField({super.key, required this.label, required this.value, required this.onChanged});

  final String? label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<_QtyField> createState() => _QtyFieldState();
}

class _QtyFieldState extends State<_QtyField> {
  late final _text = TextEditingController(text: widget.value == 0 ? '' : '${widget.value}');

  @override
  void didUpdateWidget(_QtyField old) {
    super.didUpdateWidget(old);
    final current = int.tryParse(_text.text) ?? 0;
    if (current != widget.value) _text.text = widget.value == 0 ? '' : '${widget.value}';
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.label == null ? 120 : 78,
    child: TextField(
      controller: _text,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.right,
      onChanged: (v) => widget.onChanged(int.tryParse(v.replaceAll(RegExp(r'\D'), '')) ?? 0),
      decoration: InputDecoration(
        labelText: widget.label ?? 'Quantité',
        hintText: '0',
        isDense: true,
        filled: true,
        fillColor: MmColors.surface,
        border: const OutlineInputBorder(),
      ),
    ),
  );
}
