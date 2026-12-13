import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../data/profile_repository.dart';
import '../domain/phone.dart';
import 'profile_providers.dart';
import 'widgets/address_fields.dart';
import 'widgets/profile_fields.dart';

/// « Nouvelle adresse » / modification (maquette validée).
class AddressFormPage extends ConsumerStatefulWidget {
  const AddressFormPage({super.key, this.address});

  static const route = '/profil/adresses/edition';

  final Address? address;

  @override
  ConsumerState<AddressFormPage> createState() => _AddressFormPageState();
}

const _presetLabels = ['Maison', 'Bureau', 'Autre'];

class _AddressFormPageState extends ConsumerState<AddressFormPage> {
  final _form = GlobalKey<FormState>();
  final _fields = AddressControllers();
  final _otherLabel = TextEditingController();
  final _phone = TextEditingController();
  late DialCode _dial;
  String _label = 'Maison';
  bool _makeDefault = false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.address != null;

  @override
  void initState() {
    super.initState();
    final a = widget.address;
    final (dial, local) = splitE164(a?.phone);
    _dial = dial;
    _phone.text = local;
    if (a != null) {
      _label = _presetLabels.contains(a.label) ? a.label : 'Autre';
      if (_label == 'Autre' && a.label != 'Autre') _otherLabel.text = a.label;
      _fields.city.text = a.city;
      _fields.district.text = a.district ?? '';
      _fields.sector.text = a.sector ?? '';
      _fields.landmark.text = a.landmark ?? '';
      _makeDefault = a.isDefault;
    }
  }

  @override
  void dispose() {
    _fields.dispose();
    _otherLabel.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final label = _label == 'Autre' && _otherLabel.text.trim().isNotEmpty ? _otherLabel.text.trim() : _label;
      await ref
          .read(profileRepositoryProvider)
          .saveAddress(
            Address(
              id: widget.address?.id,
              label: label,
              city: _fields.city.text,
              district: _fields.district.text,
              sector: _fields.sector.text,
              landmark: _fields.landmark.text,
              phone: digitsOnly(_phone.text).isEmpty ? null : toE164(_dial, _phone.text),
            ),
            makeDefault: _makeDefault && !(widget.address?.isDefault ?? false),
          );
      ref.invalidate(addressesProvider);
      if (mounted) context.pop();
    } on ProfileFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Modifier l\'adresse' : 'Nouvelle adresse')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 4, MmSizes.pageGutter, MmSpace.s6),
          children: [
            if (_error != null) ...[
              MmBanner(kind: MmBannerKind.error, message: _error!),
              const SizedBox(height: MmSpace.s4),
            ],
            MmTile(
              title: 'Nom de l\'adresse',
              icon: Icons.bookmark_border,
              children: [
                Wrap(
                  spacing: MmSpace.s2,
                  runSpacing: MmSpace.s2,
                  children: [
                    for (final l in _presetLabels)
                      ChoiceChip(
                        label: Text(l),
                        selected: _label == l,
                        selectedColor: MmColors.primary,
                        labelStyle: TextStyle(
                          color: MmColors.ink,
                          fontWeight: _label == l ? FontWeight.w600 : FontWeight.w500,
                        ),
                        onSelected: (_) => setState(() => _label = l),
                      ),
                  ],
                ),
                if (_label == 'Autre')
                  MmTextField(
                    label: 'Nom personnalisé',
                    hint: 'Ex. Chez maman',
                    controller: _otherLabel,
                    showLabelAbove: true,
                  ),
              ],
            ),
            const SizedBox(height: MmSpace.s4),
            MmTile(
              title: 'Localisation',
              icon: Icons.location_on_outlined,
              children: [AddressLocationFields(controllers: _fields)],
            ),
            const SizedBox(height: MmSpace.s4),
            MmTile(
              title: 'Contact sur place',
              icon: Icons.phone_outlined,
              trailing: Text('(facultatif)', style: Theme.of(context).textTheme.bodySmall),
              children: [
                PhoneField(
                  label: 'Téléphone',
                  controller: _phone,
                  dial: _dial,
                  required: false,
                  onDialChanged: (d) => setState(() => _dial = d),
                ),
              ],
            ),
            const SizedBox(height: MmSpace.s4),
            MmTile(
              padding: const EdgeInsets.symmetric(horizontal: MmSizes.tilePadding, vertical: 4),
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _makeDefault,
                  activeThumbColor: MmColors.primary,
                  onChanged: (widget.address?.isDefault ?? false) ? null : (v) => setState(() => _makeDefault = v),
                  title: const Text('Adresse par défaut', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('Proposée automatiquement à la commande'),
                ),
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [MmButton(label: 'Enregistrer l\'adresse', loading: _saving, onPressed: _saving ? null : _save)],
      ),
    );
  }
}
