import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/image_preparer.dart';
import '../../data/imports_repository.dart';

/// Étapes d'un import, remplaçables dans les tests.
abstract class ImageImporter {
  /// Image choisie (octets d'origine, sans recompression) ou null si annulé.
  Future<Uint8List?> pick(ImageSource source);
  Future<PreparedImage> prepare(Uint8List bytes);
  Future<ImportedAsset> upload(PreparedImage image, {required bool rightsConfirmed});
}

class _DefaultImporter implements ImageImporter {
  _DefaultImporter(this._repository);
  final ImportsRepository _repository;

  @override
  Future<Uint8List?> pick(ImageSource source) async {
    // Ni réduction ni recompression ici : l'original est conservé tel quel (M14).
    final file = await ImagePicker().pickImage(source: source, requestFullMetadata: false);
    return file?.readAsBytes();
  }

  @override
  Future<PreparedImage> prepare(Uint8List bytes) => prepareImage(bytes);

  @override
  Future<ImportedAsset> upload(PreparedImage image, {required bool rightsConfirmed}) =>
      _repository.upload(image, rightsConfirmed: rightsConfirmed);
}

final imageImporterProvider = Provider<ImageImporter>(
  (ref) => _DefaultImporter(ImportsRepository(ref.watch(supabaseClientProvider))),
);

/// Panneau « Importer une image » (M14) : rappel des règles, case obligatoire sur les
/// droits, puis choix Galerie / Appareil photo. Renvoie la source choisie ou null.
Future<ImageSource?> showImportSheet(BuildContext context, {required int remaining}) =>
    showModalBottomSheet<ImageSource>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _ImportSheet(remaining: remaining),
    );

class _ImportSheet extends StatefulWidget {
  const _ImportSheet({required this.remaining});
  final int remaining;

  @override
  State<_ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends State<_ImportSheet> {
  bool _rights = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget rule(IconData icon, String label) => Padding(
      padding: const EdgeInsets.only(bottom: MmSpace.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: MmColors.inkMuted),
          const SizedBox(width: MmSpace.s2),
          Expanded(child: Text(label, style: text.bodyMedium)),
        ],
      ),
    );
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Importer une image', style: text.titleMedium),
            const SizedBox(height: MmSpace.s3),
            rule(Icons.image_outlined, 'JPEG, PNG (transparence conservée) ou WebP. Les photos HEIC sont converties.'),
            rule(Icons.straighten, '15 Mo au maximum, 300 pixels au minimum sur le plus petit côté.'),
            rule(
              Icons.collections_outlined,
              '10 images au maximum par création (encore ${widget.remaining} possible${widget.remaining > 1 ? 's' : ''}).',
            ),
            rule(
              Icons.verified_user_outlined,
              'Chaque création est vérifiée avant fabrication : les marques, logos de clubs, personnages et '
              'œuvres protégés sans autorisation, ainsi que les contenus interdits, sont refusés.',
            ),
            const SizedBox(height: MmSpace.s2),
            Material(
              color: MmColors.fieldOnTile,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(MmRadius.lg),
                side: BorderSide(color: _rights ? MmColors.primary : MmColors.border),
              ),
              child: CheckboxListTile(
                key: const Key('rights-checkbox'),
                value: _rights,
                onChanged: (v) => setState(() => _rights = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: MmColors.primary,
                checkColor: MmColors.onPrimary,
                title: Text(
                  'Je détiens les droits sur cette image ou j\'ai l\'autorisation de l\'utiliser.',
                  style: text.bodyMedium,
                ),
              ),
            ),
            const SizedBox(height: MmSpace.s4),
            Row(
              children: [
                Expanded(
                  child: MmButton(
                    label: 'Appareil photo',
                    icon: Icons.photo_camera_outlined,
                    variant: MmButtonVariant.secondary,
                    onPressed: _rights ? () => Navigator.pop(context, ImageSource.camera) : null,
                  ),
                ),
                const SizedBox(width: MmSpace.s3),
                Expanded(
                  child: MmButton(
                    label: 'Galerie',
                    icon: Icons.photo_library_outlined,
                    onPressed: _rights ? () => Navigator.pop(context, ImageSource.gallery) : null,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
