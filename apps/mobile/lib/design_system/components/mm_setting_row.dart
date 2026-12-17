import 'package:material_ui/material_ui.dart';

import '../tokens.g.dart';

/// Ligne de réglage de la console (D105) : libellé et aide à gauche, valeur à droite, alignés d'une ligne à
/// l'autre. Grisée et inactive si `enabled` est faux (critère coupé).
class MmSettingRow extends StatelessWidget {
  const MmSettingRow({super.key, required this.label, this.hint, required this.child, this.enabled = true});

  final String label;
  final String? hint;
  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: enabled ? 1 : .45,
    child: IgnorePointer(
      ignoring: !enabled,
      child: Row(
        children: [
          Expanded(
            child: _Label(label: label, hint: hint),
          ),
          const SizedBox(width: MmSpace.s3),
          child,
        ],
      ),
    ),
  );
}

/// Interrupteur de réglage, au même alignement que [MmSettingRow].
class MmSettingSwitch extends StatelessWidget {
  const MmSettingSwitch({
    super.key,
    required this.label,
    this.hint,
    required this.value,
    required this.onChanged,
    this.strong = false,
  });

  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// Titre d'un groupe (critère qui active les lignes suivantes).
  final bool strong;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(8),
    onTap: () => onChanged(!value),
    child: Row(
      children: [
        Expanded(
          child: _Label(label: label, hint: hint, strong: strong),
        ),
        const SizedBox(width: MmSpace.s3),
        Switch(value: value, activeThumbColor: Colors.white, activeTrackColor: MmColors.success, onChanged: onChanged),
      ],
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label({required this.label, this.hint, this.strong = false});

  final String label;
  final String? hint;
  final bool strong;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          fontSize: strong ? 14.5 : 14,
          fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
          color: MmColors.ink,
        ),
      ),
      if (hint != null)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(hint!, style: const TextStyle(fontSize: 12, height: 1.3, color: MmColors.inkMuted)),
        ),
    ],
  );
}

/// Champ numérique compact avec son unité (« FCFA », « points », « % »…), aligné à droite.
class MmNumberField extends StatelessWidget {
  const MmNumberField({super.key, required this.controller, this.unit, this.width = 120, this.label});

  final TextEditingController controller;
  final String? unit;
  final double width;

  /// Libellé lu par les lecteurs d'écran (le libellé visible est celui de la ligne).
  final String? label;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Semantics(
      label: label,
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.right,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: MmColors.ink),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: MmColors.surfaceMuted,
          suffixText: unit,
          suffixStyle: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: MmColors.primary, width: 1.5),
          ),
        ),
      ),
    ),
  );
}

/// Séparation fine entre deux groupes d'une même tuile.
class MmSettingDivider extends StatelessWidget {
  const MmSettingDivider({super.key});

  @override
  Widget build(BuildContext context) => const Divider(height: 1, thickness: 1, color: MmColors.border);
}

/// Note de bas de tuile (règle de calcul, précision).
class MmSettingNote extends StatelessWidget {
  const MmSettingNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: const TextStyle(fontSize: 12, height: 1.35, color: MmColors.inkMuted));
}
