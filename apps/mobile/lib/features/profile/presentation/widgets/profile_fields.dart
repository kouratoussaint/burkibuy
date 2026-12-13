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

/// Ville : menu si la liste des villes desservies est configurée, saisie libre sinon.
class CityField extends StatelessWidget {
  const CityField({super.key, required this.controller, required this.cities});

  final TextEditingController controller;
  final List<String> cities;

  @override
  Widget build(BuildContext context) {
    String? validator(String? v) => (v == null || v.trim().isEmpty) ? 'Choisissez votre ville.' : null;
    if (cities.isEmpty) {
      return MmTextField(
        label: 'Ville',
        hint: 'Ex. Ouagadougou',
        icon: Icons.location_city_outlined,
        controller: controller,
        showLabelAbove: true,
        textInputAction: TextInputAction.next,
        validator: validator,
      );
    }
    final current = cities.contains(controller.text) ? controller.text : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Ville', style: _labelStyle),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          initialValue: current,
          isExpanded: true,
          hint: const Text('Choisir une ville'),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.location_city_outlined, color: MmColors.inkMuted)),
          items: [for (final c in cities) DropdownMenuItem(value: c, child: Text(c))],
          onChanged: (v) => controller.text = v ?? '',
          validator: validator,
        ),
      ],
    );
  }
}
