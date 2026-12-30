import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;

import '../../../core/router/app_router.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_image_viewer.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../shops/presentation/options/option_parts.dart' show OptionRow;
import 'crop_sheet.dart';
import '../data/profile_repository.dart';
import '../domain/avatar_crop.dart';
import '../domain/phone.dart';
import 'preferences_pages.dart' show MyPreferencesPage;
import 'profile_providers.dart';
import 'widgets/address_fields.dart';
import 'widgets/profile_fields.dart';

/// « Compléter mon profil » (maquette validée, planche 01 + tuiles blanches).
/// « Plus tard » est permis ; le profil complet sera exigé avant la première commande.
class CompleteProfilePage extends ConsumerStatefulWidget {
  const CompleteProfilePage({super.key});

  @override
  ConsumerState<CompleteProfilePage> createState() => _CompleteProfilePageState();
}

class _CompleteProfilePageState extends ConsumerState<CompleteProfilePage> {
  final _form = GlobalKey<FormState>();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _phone = TextEditingController();
  final _address = AddressControllers();
  DialCode _dial = dialCodes.first;
  bool _hasAddress = false;
  bool _prefilled = false;
  String? _prefilledFor;
  bool _saving = false;
  bool _uploading = false;
  String? _avatarUrl;
  String? _gender, _savedGender;
  String? _error;

  @override
  void dispose() {
    _firstName.dispose();
    _lastName.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _prefill(Profile p) async {
    _prefilled = true;
    _prefilledFor = p.id;
    _firstName.text = p.firstName ?? '';
    _lastName.text = p.lastName ?? '';
    final (dial, local) = splitE164(p.whatsapp);
    _dial = dial;
    _phone.text = local;
    _gender = _savedGender = p.gender;
    final repo = ref.read(profileRepositoryProvider);
    final url = await repo.avatarUrl(p.avatarPath);
    final addresses = await repo.listAddresses().catchError((_) => <Address>[]);
    if (!mounted) return;
    setState(() {
      _avatarUrl = url;
      _hasAddress = addresses.isNotEmpty;
    });
  }

  /// Choix de la photo, puis recadrage (correction du 19/12/2026 : « repositionner ou recadrer ») avec l'écran de
  /// recadrage validé au Lot 07, carré centré au départ ; seule la partie gardée est envoyée.
  Future<void> _pickPhoto() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 90);
    if (file == null) return;
    final raw = await file.readAsBytes();
    final ui.Image image;
    try {
      image = (await (await ui.instantiateImageCodec(raw)).getNextFrame()).image;
    } catch (_) {
      if (mounted) setState(() => _error = 'Cette image ne peut pas être lue. Choisissez-en une autre.');
      return;
    }
    if (!mounted) return;
    final side = math.min(image.width, image.height).toDouble();
    final w = side / image.width, h = side / image.height;
    final crop = await showCropSheet(
      context,
      image,
      engine.CropRect(x: (1 - w) / 2, y: (1 - h) / 2, w: w, h: h),
      original: (widthPx: image.width, heightPx: image.height),
    );
    image.dispose();
    if (crop == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final repo = ref.read(profileRepositoryProvider);
      final bytes = await compute(cropAvatar, (raw, crop.x, crop.y, crop.w, crop.h));
      final path = await repo.uploadAvatar(bytes, extension: 'jpg');
      final url = await repo.avatarUrl(path);
      ref.invalidate(profileProvider);
      if (mounted) setState(() => _avatarUrl = url);
    } on ProfileFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FormatException {
      if (mounted) setState(() => _error = 'Cette image ne peut pas être lue. Choisissez-en une autre.');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final repo = ref.read(profileRepositoryProvider);
      await repo.updateProfile(
        lastName: _lastName.text,
        firstName: _firstName.text,
        whatsapp: toE164(_dial, _phone.text),
      );
      if (_gender != _savedGender) await repo.setGender(_gender);
      if (!_hasAddress) {
        await repo.saveAddress(
          Address(
            label: 'Maison',
            city: _address.city.text,
            district: _address.district.text,
            sector: _address.sector.text,
            landmark: _address.landmark.text,
          ),
          makeDefault: true,
        );
      }
      ref
        ..invalidate(profileProvider)
        ..invalidate(addressesProvider);
      if (!mounted) return;
      MmToast.show(context, 'Profil enregistré', kind: MmBannerKind.success);
      _leave();
    } on ProfileFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _later() {
    ref.read(profileReminderDismissedProvider.notifier).dismiss();
    _leave();
  }

  void _leave() => context.canPop() ? context.pop() : context.go(Routes.home);

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileProvider);
    // Pré-remplir avec le profil frais du compte connecté, pas celui d'une session précédente (D70).
    if (profile.hasValue && !profile.isLoading && (!_prefilled || profile.requireValue.id != _prefilledFor)) {
      _prefill(profile.requireValue);
    }

    final complete = profile.value?.isComplete ?? false;
    return Scaffold(
      appBar: AppBar(title: Text(complete ? 'Mes informations' : 'Compléter mon profil')),
      body: (profile.isLoading || !profile.hasValue) && !_prefilled
          ? const Center(child: CircularProgressIndicator(color: MmColors.primary))
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 4, MmSizes.pageGutter, MmSpace.s6),
                children: [
                  Text(
                    'Ces informations nous permettent de vous livrer et de vous contacter au sujet de vos commandes.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: MmColors.inkMuted),
                  ),
                  const SizedBox(height: MmSpace.s4),
                  if (_error != null) ...[
                    MmBanner(message: _error!, kind: MmBannerKind.error),
                    const SizedBox(height: MmSpace.s4),
                  ],
                  MmTile(
                    title: 'Vos informations',
                    icon: Icons.person_outline,
                    children: [
                      _AvatarRow(url: _avatarUrl, uploading: _uploading, onTap: _pickPhoto),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: MmTextField(
                              label: 'Nom',
                              hint: 'Ex. Ouédraogo',
                              controller: _lastName,
                              showLabelAbove: true,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.familyName],
                              validator: (v) => (v == null || v.trim().isEmpty) ? 'Indiquez votre nom.' : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: MmTextField(
                              label: 'Prénom (facultatif)',
                              hint: 'Ex. Awa',
                              controller: _firstName,
                              showLabelAbove: true,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.givenName],
                            ),
                          ),
                        ],
                      ),
                      PhoneField(
                        label: 'Numéro WhatsApp',
                        icon: Icons.chat_outlined,
                        iconColor: MmColors.success,
                        controller: _phone,
                        dial: _dial,
                        onDialChanged: (d) => setState(() => _dial = d),
                        helper: 'Pour le suivi de vos commandes.',
                      ),
                      GenderField(value: _gender, onChanged: (v) => setState(() => _gender = v)),
                    ],
                  ),
                  if (complete) ...[
                    const SizedBox(height: MmSpace.s4),
                    MmTile(
                      children: [
                        OptionRow(
                          key: const ValueKey('my-preferences'),
                          divider: false,
                          icon: Icons.tune_rounded,
                          tone: MmTone.info,
                          label: 'Mes préférences',
                          value: 'Paiement, ville, adresse par défaut',
                          onTap: () => context.push(MyPreferencesPage.route),
                        ),
                      ],
                    ),
                  ],
                  if (!_hasAddress) ...[
                    const SizedBox(height: MmSpace.s4),
                    MmTile(
                      title: 'Adresse de livraison',
                      icon: Icons.location_on_outlined,
                      children: [AddressLocationFields(controllers: _address)],
                    ),
                  ],
                ],
              ),
            ),
      bottomNavigationBar: MmActionBar(
        children: [
          MmButton(label: 'Enregistrer', loading: _saving, onPressed: _saving ? null : _save),
          if (!complete) ...[
            const SizedBox(height: 4),
            MmButton(label: 'Plus tard', variant: MmButtonVariant.text, onPressed: _saving ? null : _later),
          ],
        ],
      ),
    );
  }
}

class _AvatarRow extends StatelessWidget {
  const _AvatarRow({required this.url, required this.uploading, required this.onTap});

  final String? url;
  final bool uploading;

  /// Changer la photo (le rond l'affiche en grand quand il y en a une).
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Photo de profil, facultative',
      child: InkWell(
        onTap: uploading ? null : onTap,
        borderRadius: BorderRadius.circular(MmRadius.md),
        child: Row(
          children: [
            Stack(
              children: [
                GestureDetector(
                  key: const ValueKey('profile-avatar-view'),
                  onTap: url == null || uploading
                      ? null
                      : () => showMmImageViewer(context, url: url!, title: 'Photo de profil'),
                  child: CircleAvatar(
                    radius: 32,
                    backgroundColor: MmColors.iconTint,
                    foregroundImage: url == null ? null : NetworkImage(url!),
                    child: uploading
                        ? const CircularProgressIndicator(color: MmColors.primary, strokeWidth: 2)
                        : const Icon(Icons.person, size: 32, color: MmColors.ink),
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: MmColors.primary,
                      shape: BoxShape.circle,
                      border: Border.all(color: MmColors.tile, width: 2),
                    ),
                    child: const Icon(Icons.photo_camera_outlined, size: 13, color: MmColors.onPrimary),
                  ),
                ),
              ],
            ),
            const SizedBox(width: MmSpace.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Photo de profil',
                    style: TextStyle(fontWeight: FontWeight.w600, color: MmColors.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Facultative. Elle s\'affiche seulement dans votre compte.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
