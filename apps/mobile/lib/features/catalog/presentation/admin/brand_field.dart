import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_text_field.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/catalog_repository.dart';
import '../../domain/catalog_helpers.dart';
import 'catalog_admin_providers.dart';

/// Marque d'un article : choisie dans la liste, ou proposée par le vendeur quand elle n'y est pas.
class BrandField extends StatelessWidget {
  const BrandField({super.key, required this.brand, required this.canPropose, required this.onChanged});

  final Brand? brand;
  final bool canPropose;
  final ValueChanged<Brand?> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      InkWell(
        key: const ValueKey('brand-field'),
        borderRadius: BorderRadius.circular(MmRadius.md),
        onTap: () async {
          final picked = await showModalBottomSheet<Brand>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            backgroundColor: MmColors.tile,
            builder: (_) => _BrandSheet(canPropose: canPropose),
          );
          if (picked != null) onChanged(picked);
        },
        child: InputDecorator(
          isEmpty: brand == null,
          decoration: InputDecoration(
            labelText: 'Marque (facultatif)',
            suffixIcon: brand == null
                ? const Icon(Icons.arrow_drop_down)
                : IconButton(
                    tooltip: 'Retirer la marque',
                    icon: const Icon(Icons.close),
                    onPressed: () => onChanged(null),
                  ),
          ),
          child: brand == null ? null : Text(brand!.name, overflow: TextOverflow.ellipsis),
        ),
      ),
      if (brand?.pending ?? false)
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
            'BurkiBuy vérifie cette marque. En attendant, votre article se vend normalement.',
            style: TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
          ),
        ),
    ],
  );
}

class _BrandSheet extends ConsumerStatefulWidget {
  const _BrandSheet({required this.canPropose});

  final bool canPropose;

  @override
  ConsumerState<_BrandSheet> createState() => _BrandSheetState();
}

class _BrandSheetState extends ConsumerState<_BrandSheet> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brands = ref.watch(brandChoicesProvider);
    final all = brands.value ?? const <Brand>[];
    final typed = _search.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final key = slugify(typed);
    final found = [
      for (final b in all)
        if (slugify(b.name).contains(key)) b,
    ];
    final known = all.any((b) => slugify(b.name) == key);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s2),
              child: MmTextField(
                key: const ValueKey('brand-search'),
                label: 'Chercher une marque',
                icon: Icons.search,
                controller: _search,
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (brands.hasError)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: MmSizes.pageGutter),
                child: MmBanner(kind: MmBannerKind.error, message: 'La liste des marques n’a pas pu être lue.'),
              ),
            Expanded(
              child: ListView(
                children: [
                  if (key.isNotEmpty && !known && widget.canPropose && brands.hasValue)
                    ListTile(
                      key: const ValueKey('brand-propose'),
                      leading: const Icon(Icons.add, color: MmColors.primary),
                      title: Text('Proposer « $typed »', style: const TextStyle(fontWeight: FontWeight.w700)),
                      onTap: () => Navigator.pop(context, Brand(name: typed, pending: true)),
                    ),
                  for (final b in found)
                    ListTile(
                      title: Text(b.name),
                      subtitle: b.pending ? const Text('En attente') : null,
                      onTap: () => Navigator.pop(context, b),
                    ),
                  if (brands.hasValue && found.isEmpty && !(widget.canPropose && key.isNotEmpty))
                    Padding(
                      padding: const EdgeInsets.all(MmSizes.pageGutter),
                      child: Text(
                        key.isNotEmpty
                            ? 'Cette marque n’est pas dans la liste.'
                            : widget.canPropose
                            ? 'Écrivez le nom de la marque.'
                            : 'Aucune marque pour le moment.',
                      ),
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
