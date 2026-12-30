import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_text_field.dart';
import '../../../../design_system/tokens.g.dart';
import '../../domain/phone.dart';

const _labelStyle = TextStyle(fontFamily: MmFonts.body, fontSize: 13, fontWeight: FontWeight.w500, color: MmColors.ink);

/// Numéro avec indicatif (+226 par défaut, maquette validée) et validation adaptée au pays.
class PhoneField extends StatelessWidget {
  const PhoneField({
    super.key,
    required this.label,
    required this.controller,
    required this.dial,
    required this.onDialChanged,
    this.icon = Icons.phone_outlined,
    this.iconColor = MmColors.inkMuted,
    this.required = true,
    this.helper,
  });

  final String label;
  final TextEditingController controller;
  final DialCode dial;
  final ValueChanged<DialCode> onDialChanged;
  final IconData icon;
  final Color iconColor;
  final bool required;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: _labelStyle),
        const SizedBox(height: 6),
        TextFormField(
          controller: controller,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumberNational],
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]')), LengthLimitingTextInputFormatter(17)],
          autovalidateMode: AutovalidateMode.onUserInteraction,
          validator: (v) => validateLocalNumber(v ?? '', dial, required: required),
          decoration: InputDecoration(
            hintText: '70 00 00 00',
            helperText: helper,
            prefixIcon: Padding(
              padding: const EdgeInsets.only(left: MmSpace.s3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20, color: iconColor),
                  PopupMenuButton<DialCode>(
                    tooltip: 'Choisir l\'indicatif',
                    initialValue: dial,
                    onSelected: onDialChanged,
                    itemBuilder: (_) => [
                      for (final d in dialCodes) PopupMenuItem(value: d, child: Text('${d.label}  ${d.country}')),
                    ],
                    child: Container(
                      constraints: const BoxConstraints(minHeight: MmSizes.touchTarget),
                      padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2),
                      decoration: const BoxDecoration(
                        border: Border(right: BorderSide(color: MmColors.border)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(dial.label, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15)),
                          const Icon(Icons.expand_more, size: 18, color: MmColors.inkMuted),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: MmSpace.s2),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Ville : menu des villes configurées (`address.cities`) suivi de « Autre localité »
/// (saisie libre, pour les communes rurales et villages hors liste). Sans liste
/// configurée, la saisie est libre.
class CityField extends StatefulWidget {
  const CityField({super.key, required this.controller, required this.cities});

  static const other = 'Autre localité';

  final TextEditingController controller;
  final List<String> cities;

  @override
  State<CityField> createState() => _CityFieldState();
}

class _CityFieldState extends State<CityField> {
  late bool _free = widget.controller.text.isNotEmpty && !widget.cities.contains(widget.controller.text);

  static String? _validator(String? v) => (v == null || v.trim().isEmpty) ? 'Choisissez votre ville.' : null;

  @override
  void didUpdateWidget(CityField old) {
    super.didUpdateWidget(old);
    if (old.cities.isEmpty && widget.cities.isNotEmpty) {
      final t = widget.controller.text;
      _free = t.isNotEmpty && !widget.cities.contains(t);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cities = widget.cities;
    final freeField = MmTextField(
      label: cities.isEmpty ? 'Ville' : 'Localité',
      hint: cities.isEmpty ? 'Ex. Ouagadougou' : 'Ex. Saaba',
      icon: Icons.location_city_outlined,
      controller: widget.controller,
      showLabelAbove: true,
      textInputAction: TextInputAction.next,
      validator: _validator,
    );
    if (cities.isEmpty) return freeField;

    final current = _free ? CityField.other : (cities.contains(widget.controller.text) ? widget.controller.text : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Ville', style: _labelStyle),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          initialValue: current,
          isExpanded: true,
          menuMaxHeight: 360,
          hint: const Text('Choisir une ville'),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.location_city_outlined, color: MmColors.inkMuted)),
          items: [
            for (final c in cities) DropdownMenuItem(value: c, child: Text(c)),
            const DropdownMenuItem(
              value: CityField.other,
              child: Text(CityField.other, style: TextStyle(fontWeight: FontWeight.w600)),
            ),
          ],
          onChanged: (v) => setState(() {
            _free = v == CityField.other;
            widget.controller.text = _free ? '' : (v ?? '');
          }),
          validator: (v) => v == null ? 'Choisissez votre ville.' : null,
        ),
        if (_free) ...[const SizedBox(height: 14), freeField],
      ],
    );
  }
}

/// Sexe, facultatif (lot 5, maquette L5-16) : pour les statistiques de BurkiBuy seulement.
class GenderField extends StatelessWidget {
  const GenderField({super.key, required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('Sexe (facultatif)', style: _labelStyle),
      const SizedBox(height: 6),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          for (final (code, label) in const [('female', 'Femme'), ('male', 'Homme'), (null, 'Ne pas préciser')])
            Expanded(
              child: Semantics(
                button: true,
                selected: value == code,
                child: InkWell(
                  key: ValueKey('gender-${code ?? 'none'}'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onChanged(code),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    decoration: BoxDecoration(
                      color: value == code ? const Color(0xFFF0F6F0) : null,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: value == code ? MmColors.primary : MmColors.border,
                        width: value == code ? 2 : 1,
                      ),
                    ),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 6),
      const Text(
        'Sert seulement à nos statistiques, jamais montré aux vendeurs ni aux autres clients.',
        style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
      ),
    ],
  );
}
