import 'package:material_ui/material_ui.dart';

import '../tokens.g.dart';

/// Champ de saisie du Design System : normal, focus, valide, erreur, mot de passe.
class MmTextField extends StatefulWidget {
  const MmTextField({
    super.key,
    required this.label,
    required this.icon,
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
  });

  final String label;
  final IconData icon;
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

    return TextFormField(
      controller: widget.controller,
      validator: widget.validator,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      autofillHints: widget.autofillHints,
      obscureText: _hidden,
      enableSuggestions: !widget.obscure,
      autocorrect: false,
      enabled: widget.enabled,
      onChanged: widget.onChanged,
      onFieldSubmitted: widget.onSubmitted,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      decoration: InputDecoration(
        hintText: widget.label,
        labelText: widget.label,
        floatingLabelBehavior: FloatingLabelBehavior.never,
        prefixIcon: Icon(widget.icon, color: MmColors.inkMuted),
        suffixIcon: suffix,
        enabledBorder: widget.showValid
            ? OutlineInputBorder(
                borderRadius: BorderRadius.circular(MmRadius.md),
                borderSide: const BorderSide(color: MmColors.success),
              )
            : null,
      ),
    );
  }
}
