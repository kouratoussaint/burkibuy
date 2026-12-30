import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_tabs.dart';
import '../../orders/presentation/order_parts.dart' show mmF;
import '../../../design_system/tokens.g.dart';
import '../data/stats.dart';

const _colors = {'female': Color(0xFFB45309), 'male': MmColors.primary, 'unknown': Color(0xFF9CA3AF)};
const _names = {'female': 'Femmes', 'male': 'Hommes'};
const _hint = TextStyle(fontSize: 13, color: MmColors.inkMuted);

/// Sexe des acheteurs, panier moyen et catégories (maquette L5-22).
class GenderCards extends StatelessWidget {
  const GenderCards({super.key, required this.g, required this.finance});

  final GenderStats g;
  final bool finance;

  int _percent(int n) => g.buyers == 0 ? 0 : (n * 100 / g.buyers).round();

  @override
  Widget build(BuildContext context) {
    final silent = g.of('unknown');
    Widget pair(String Function(String key) value, {String Function(String key)? note}) => Row(
      children: [
        for (final MapEntry(key: k, value: name) in _names.entries)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(color: _colors[k], borderRadius: BorderRadius.circular(3)),
                    ),
                    Text(name, style: _hint),
                  ],
                ),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: value(k),
                        style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 19, fontWeight: FontWeight.w700),
                      ),
                      if (note != null) TextSpan(text: ' ${note(k)}', style: _hint),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    return Column(
      key: const ValueKey('gender-stats'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        MmPanel(
          title: 'Sexe des acheteurs',
          trailing: Text('${g.buyers} acheteur${g.buyers > 1 ? 's' : ''}', style: _hint),
          children: [
            _Bar(parts: [for (final k in _colors.keys) (_colors[k]!, g.of(k))], height: 18),
            const SizedBox(height: 10),
            pair(
              (k) => (g.groups[k]?.hidden ?? false) ? 'Moins de ${g.minGroup}' : '${g.of(k)}',
              note: (k) => (g.groups[k]?.hidden ?? false) ? '' : '${_percent(g.of(k))} %',
            ),
            if (silent > 0) ...[
              const SizedBox(height: 8),
              Text(
                '$silent acheteur${silent > 1 ? 's n’ont' : ' n’a'} rien précisé, ${_percent(silent)} %.',
                style: _hint,
              ),
            ],
          ],
        ),
        if (finance)
          MmPanel(
            title: 'Panier moyen',
            children: [
              pair(
                (k) => switch (g.groups[k]) {
                  (basketFcfa: final v?, buyers: final n?, hidden: _, orders: _, cashedFcfa: _, backPercent: _)
                      when n > 0 =>
                    mmF(v),
                  _ => '—',
                },
              ),
            ],
          ),
        MmPanel(
          title: 'Par catégorie',
          children: [
            if (g.categories.isEmpty) const Text('Pas encore assez d’acheteurs par catégorie.', style: _hint),
            for (final c in g.categories)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 5,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                        Text('${c.female} % / ${c.male} %', style: _hint),
                      ],
                    ),
                    _Bar(parts: [(_colors['female']!, c.female), (_colors['male']!, c.male)], height: 11),
                  ],
                ),
              ),
            if (g.anyHidden || g.categories.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Un groupe de moins de ${g.minGroup} personnes n’est pas détaillé.', style: _hint),
              ),
          ],
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.parts, required this.height});

  final List<(Color, int)> parts;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        height: height,
        child: parts.every((p) => p.$2 == 0)
            ? const ColoredBox(color: MmColors.surfaceMuted)
            : Row(
                spacing: 2,
                children: [
                  for (final (color, n) in parts)
                    if (n > 0)
                      Expanded(
                        flex: n,
                        child: ColoredBox(color: color, child: const SizedBox.expand()),
                      ),
                ],
              ),
      ),
    ),
  );
}
