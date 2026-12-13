import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_text_field.dart';
import '../profile_providers.dart';
import 'profile_fields.dart';

/// Contrôleurs du format d'adresse validé (M9) : ville, quartier, secteur, repère.
class AddressControllers {
  final city = TextEditingController();
  final district = TextEditingController();
  final sector = TextEditingController();
  final landmark = TextEditingController();

  void dispose() {
    city.dispose();
    district.dispose();
    sector.dispose();
    landmark.dispose();
  }
}

/// Champs de localisation, communs à « Compléter mon profil » et « Nouvelle adresse ».
class AddressLocationFields extends ConsumerWidget {
  const AddressLocationFields({super.key, required this.controllers});

  final AddressControllers controllers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cities = ref.watch(citiesProvider).value ?? const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CityField(controller: controllers.city, cities: cities),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: MmTextField(
                label: 'Quartier',
                hint: 'Ex. Tampouy',
                controller: controllers.district,
                showLabelAbove: true,
                textInputAction: TextInputAction.next,
                validator: _required('Indiquez le quartier.'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: MmTextField(
                label: 'Secteur',
                hint: 'Ex. 21',
                controller: controllers.sector,
                showLabelAbove: true,
                textInputAction: TextInputAction.next,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        MmTextField(
          label: 'Repère',
          hint: 'Ex. Près du marché, portail bleu',
          icon: Icons.place_outlined,
          controller: controllers.landmark,
          showLabelAbove: true,
          maxLines: 2,
          validator: _required('Indiquez un repère.'),
        ),
        const SizedBox(height: 6),
        Text('Un repère précis aide le livreur à vous trouver.', style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  static FormFieldValidator<String> _required(String message) =>
      (v) => (v == null || v.trim().isEmpty) ? message : null;
}
