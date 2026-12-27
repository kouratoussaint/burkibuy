import 'package:material_ui/material_ui.dart';

import '../../../../design_system/tokens.g.dart';
import '../../../pricing/data/pricing_repository.dart' show fcfa;
import '../../domain/product_choices.dart';
import '../../domain/shop_models.dart';
import 'shop_widgets.dart' show ColorDot;

/// Valeurs choisies par défaut : un choix à une seule valeur est pris d'office, et la première couleur proposée
/// l'est aussi (la fiche montre tout de suite ses photos). [chosen] l'emporte.
Map<String, String> defaultChoices(ShopProduct product, Map<String, String> chosen) {
  final out = <String, String>{};
  var colorDone = false;
  for (final c in product.choiceList) {
    if (c.values.length == 1) {
      out[c.key] = c.values.first.value;
    } else if (c.color && !colorDone && !chosen.containsKey(c.key)) {
      final first = c.values.where((v) => product.choiceAvailable(c.name, v.value, const {})).firstOrNull;
      if (first != null) out[c.key] = first.value;
    }
    if (c.color) colorDone = true;
  }
  return {...out, ...chosen};
}

/// Premier choix sans valeur (null : tout est choisi).
ProductChoice? missingChoice(ShopProduct product, Map<String, String> selection) =>
    product.choiceList.where((c) => !selection.containsKey(c.key)).firstOrNull;

/// Nouvelle sélection après le choix de [value] : une autre valeur incompatible est remplacée par la première
/// valeur disponible de son choix (« changer de couleur ajuste la taille »), sinon retirée.
Map<String, String> pickChoice(ShopProduct product, Map<String, String> selection, ProductChoice choice, String value) {
  final next = {...selection, choice.key: value};
  if (product.variantForChoices(next)?.available ?? false) return next;
  final out = {
    choice.key: value,
    for (final e in selection.entries)
      if (e.key != choice.key && product.choiceAvailable(e.key, e.value, {choice.key: value})) e.key: e.value,
  };
  for (final c in product.choiceList) {
    if (!selection.containsKey(c.key) || out.containsKey(c.key)) continue;
    final v = c.values.where((v) => product.choiceAvailable(c.name, v.value, out)).firstOrNull;
    if (v != null) out[c.key] = v.value;
  }
  return out;
}

/// Choix du client d'un article (fiche et modification d'une ligne du panier, maquette V6-Fiche-Client) :
/// pastilles pour une couleur, cases avec prix quand le prix change selon le choix, sinon puces.
class ChoicePicker extends StatelessWidget {
  const ChoicePicker({
    super.key,
    required this.product,
    required this.selection,
    required this.onChanged,
    this.keyPrefix = 'choice',
    this.swatchNames = false,
    this.trailing,
  });

  final ShopProduct product;
  final Map<String, String> selection;
  final ValueChanged<Map<String, String>> onChanged;
  final String keyPrefix;

  /// Nom sous chaque pastille de couleur (feuille du panier).
  final bool swatchNames;

  /// Élément à droite du titre d'un choix (guide des tailles).
  final Widget? Function(ProductChoice choice)? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: MmSpace.s3,
      children: [
        for (final c in product.choiceList)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: MmSpace.s2,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: c.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (selection[c.key] != null) TextSpan(text: ' : ${selection[c.key]}'),
                        ],
                      ),
                      style: text.bodyMedium,
                    ),
                  ),
                  ?trailing?.call(c),
                ],
              ),
              _values(c, now),
            ],
          ),
      ],
    );
  }

  Widget _values(ProductChoice c, DateTime now) {
    void pick(String v) => onChanged(pickChoice(product, selection, c, v));
    bool usable(String v) => product.choiceAvailable(c.name, v, const {});
    bool fits(String v) => product.choiceAvailable(c.name, v, selection);
    if (c.color) {
      return Wrap(
        spacing: MmSpace.s2,
        runSpacing: MmSpace.s2,
        children: [
          for (final v in c.values)
            _Swatch(
              key: ValueKey('$keyPrefix-${c.key}-${v.value}'),
              value: v,
              selected: selection[c.key] == v.value,
              enabled: usable(v.value),
              dimmed: !fits(v.value),
              showName: swatchNames,
              onTap: () => pick(v.value),
            ),
        ],
      );
    }
    final prices = {for (final v in c.values) v.value: product.choicePrice(c.name, v.value, selection, now)};
    final priced = c.price && {for (final p in prices.values.nonNulls) p.current}.length > 1;
    if (priced) {
      return LayoutBuilder(
        builder: (context, box) {
          final w = ((box.maxWidth - MmSpace.s2) / 2).floorToDouble();
          return Wrap(
            spacing: MmSpace.s2,
            runSpacing: MmSpace.s2,
            children: [
              for (final v in c.values)
                SizedBox(
                  width: w,
                  child: _PriceBox(
                    key: ValueKey('$keyPrefix-${c.key}-${v.value}'),
                    label: v.value,
                    price: prices[v.value] == null ? 'Indisponible' : fcfa(prices[v.value]!.current),
                    selected: selection[c.key] == v.value,
                    enabled: usable(v.value),
                    dimmed: !fits(v.value),
                    onTap: () => pick(v.value),
                  ),
                ),
            ],
          );
        },
      );
    }
    return Wrap(
      spacing: MmSpace.s2,
      runSpacing: MmSpace.s2,
      children: [
        for (final v in c.values)
          _Chip(
            key: ValueKey('$keyPrefix-${c.key}-${v.value}'),
            choice: c.name,
            label: v.value,
            selected: selection[c.key] == v.value,
            enabled: usable(v.value),
            dimmed: !fits(v.value),
            onTap: () => pick(v.value),
          ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    super.key,
    required this.value,
    required this.selected,
    required this.enabled,
    required this.dimmed,
    required this.showName,
    required this.onTap,
  });

  final ChoiceValue value;
  final bool selected;
  final bool enabled;
  final bool dimmed;
  final bool showName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    enabled: enabled,
    label: enabled ? value.value : '${value.value}, indisponible',
    excludeSemantics: true,
    child: Opacity(
      opacity: enabled && !dimmed ? 1 : .4,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: enabled ? onTap : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: selected ? MmColors.primary : MmColors.border, width: selected ? 2 : 1),
              ),
              child: ColorDot(hex: value.hex, size: 36),
            ),
            if (showName) ...[const SizedBox(height: 2), Text(value.value, style: const TextStyle(fontSize: 11))],
          ],
        ),
      ),
    ),
  );
}

class _PriceBox extends StatelessWidget {
  const _PriceBox({
    super.key,
    required this.label,
    required this.price,
    required this.selected,
    required this.enabled,
    required this.dimmed,
    required this.onTap,
  });

  final String label;
  final String price;
  final bool selected;
  final bool enabled;
  final bool dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final off = !enabled || dimmed;
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: enabled ? '$label, $price' : '$label, indisponible',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(MmRadius.md),
        onTap: enabled ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFE2EFE3) : (off ? MmColors.surfaceMuted : MmColors.tile),
            borderRadius: BorderRadius.circular(MmRadius.md),
            border: Border.all(color: selected ? MmColors.primary : MmColors.border, width: selected ? 2 : 1),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w700, color: off ? MmColors.disabled : MmColors.ink),
              ),
              Text(
                price,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: off ? MmColors.disabled : MmColors.inkMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.choice,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.dimmed,
    required this.onTap,
  });

  final String choice;
  final String label;
  final bool selected;
  final bool enabled;
  final bool dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final off = !enabled || dimmed;
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: enabled && !dimmed ? '$choice $label' : '$choice $label, indisponible',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(MmRadius.md),
        onTap: enabled ? onTap : null,
        child: Container(
          constraints: const BoxConstraints(minWidth: MmSizes.touchTarget, minHeight: MmSizes.touchTarget - 4),
          padding: const EdgeInsets.symmetric(horizontal: MmSpace.s3),
          decoration: BoxDecoration(
            color: selected ? MmColors.ink : (off ? MmColors.surfaceMuted : MmColors.tile),
            borderRadius: BorderRadius.circular(MmRadius.md),
            border: Border.all(color: selected ? MmColors.ink : (off ? MmColors.surfaceMuted : MmColors.border)),
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: MmSpace.s2),
              child: Text(
                label,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? Colors.white : (off ? MmColors.disabled : MmColors.ink),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Caractéristiques de l'article (fiche client, maquette V6-Fiche-Client).
class FeatureRows extends StatelessWidget {
  const FeatureRows({super.key, required this.features, this.brand});

  final List<ProductFeature> features;
  final String? brand;

  @override
  Widget build(BuildContext context) {
    final rows = [
      for (final f in features) (f.name, f.value),
      if (brand != null && !features.any((f) => f.name.toLowerCase() == 'marque')) ('Marque', brand!),
    ];
    return Column(
      spacing: 8,
      children: [
        for (final (k, v) in rows)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(k, style: const TextStyle(color: MmColors.inkMuted)),
              ),
              const SizedBox(width: MmSpace.s3),
              Flexible(
                child: Text(
                  v,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
