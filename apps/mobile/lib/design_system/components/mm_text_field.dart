import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../tokens.g.dart';

/// Champ de saisie du Design System : normal, focus, valide, erreur, mot de passe.
class MmTextField extends StatefulWidget {
  const MmTextField({
    super.key,
    required this.label,
    this.icon,
    this.controller,
    this.validator,
    this.keyboardType,
    this.textInputAction,
    this.autofillHints,
    this.obscure = false,
    this.showValid = false,
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
    this.hint,
    this.maxLines = 1,
    this.showLabelAbove = false,
  });

  final String label;
  final IconData? icon;
  final TextEditingController? controller;
  final String? Function(String?)? validator;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Iterable<String>? autofillHints;
  final bool obscure;
  final bool showValid;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;

  /// Exemple affiché dans le champ vide (par défaut : le libellé).
  final String? hint;
  final int maxLines;

  /// Libellé au-dessus du champ (formulaires sur tuile, règle UI-01).
  final bool showLabelAbove;

  @override
  State<MmTextField> createState() => _MmTextFieldState();
}

class _MmTextFieldState extends State<MmTextField> {
  late bool _hidden = widget.obscure;

  @override
  Widget build(BuildContext context) {
    Widget? suffix;
    if (widget.obscure) {
      suffix = IconButton(
        tooltip: _hidden ? 'Afficher le mot de passe' : 'Masquer le mot de passe',
        icon: Icon(_hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: MmColors.inkMuted),
        onPressed: () => setState(() => _hidden = !_hidden),
      );
    } else if (widget.showValid) {
      suffix = const Icon(Icons.check_circle, color: MmColors.success, semanticLabel: 'Valide');
    }

    final field = TextFormField(
      controller: widget.controller,
      validator: widget.validator,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      autofillHints: widget.autofillHints,
      obscureText: _hidden,
      enableSuggestions: !widget.obscure,
      autocorrect: false,
      enabled: widget.enabled,
      // Texte long : cinq lignes visibles au moins, environ 120 px (B98).
      minLines: !widget.obscure && widget.maxLines >= 3 ? 5 : null,
      maxLines: widget.obscure
          ? 1
          : widget.maxLines >= 3
          ? math.max(8, widget.maxLines)
          : widget.maxLines,
      onChanged: widget.onChanged,
      onFieldSubmitted: widget.onSubmitted,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      decoration: InputDecoration(
        hintText: widget.hint ?? widget.label,
        labelText: widget.showLabelAbove ? null : widget.label,
        floatingLabelBehavior: FloatingLabelBehavior.never,
        prefixIcon: widget.icon == null ? null : Icon(widget.icon, color: MmColors.inkMuted),
        suffixIcon: suffix,
        enabledBorder: widget.showValid
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(MmRadius.md),
                borderSide: const BorderSide(color: MmColors.success),
              )
            : null,
      ),
    );
    if (!widget.showLabelAbove) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.label,
          style: const TextStyle(
            fontFamily: MmFonts.body,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: MmColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        field,
      ],
    );
  }
}
