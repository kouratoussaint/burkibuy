import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../catalog/data/catalog_repository.dart';
import '../../../catalog/domain/catalog_helpers.dart';
import '../../../catalog/presentation/admin/catalog_admin_providers.dart';

/// Article choisi : produit, combinaison couleur/taille, quantité.
typedef PickedArticle = ({
  String productId,
  String productName,
  String variantId,
  String? color,
  String? size,
  int quantity,
});

/// Choix d'un article publié, de sa couleur, de sa taille et de la quantité (lots C1 et C2).
class ArticlePicker extends ConsumerStatefulWidget {
  const ArticlePicker({required this.onAdd, super.key});

  /// Ajoute l'article ; une erreur levée s'affiche sous le bouton (ex. stock insuffisant).
  final Future<void> Function(PickedArticle) onAdd;

  @override
  ConsumerState<ArticlePicker> createState() => _ArticlePickerState();
}

class _ArticlePickerState extends ConsumerState<ArticlePicker> {
  String? _productId;
  String? _color;
  String? _size;
  int _qty = 1;
  String? _error;
  bool _busy = false;

  Future<void> _add(List<ProductSummary> products, ProductVariant v) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onAdd((
        productId: _productId!,
        productName: products.firstWhere((p) => p.id == _productId).name,
        variantId: v.id!,
        color: v.colorName,
        size: v.size,
        quantity: _qty,
      ));
      if (mounted) {
        setState(() {
          _color = null;
          _size = null;
          _qty = 1;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final products =
        ref
            .watch(
              adminProductsProvider((search: '', status: PublicationStatus.published, sort: 'name', platform: true)),
            )
            .value ??
        const <ProductSummary>[];
    final variants = _productId == null
        ? const <ProductVariant>[]
        : (ref.watch(adminVariantsProvider(_productId!)).value ?? const <ProductVariant>[])
              .where((v) => v.available)
              .toList();
    final colors = {for (final v in variants) v.colorName ?? ''}.toList();
    final sizes = {for (final v in variants.where((v) => (v.colorName ?? '') == _color)) v.size ?? ''}.toList();
    final variant = variants.where((v) => (v.colorName ?? '') == _color && (v.size ?? '') == _size).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          key: const ValueKey('pick-product'),
          initialValue: _productId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Article'),
          items: [for (final p in products) DropdownMenuItem(value: p.id, child: Text(p.name))],
          onChanged: (v) => setState(() {
            _productId = v;
            _color = null;
            _size = null;
          }),
        ),
        if (_productId != null) ...[
          const SizedBox(height: MmSpace.s2),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey('pick-color-$_productId'),
                  initialValue: _color,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Couleur'),
                  items: [for (final c in colors) DropdownMenuItem(value: c, child: Text(c.isEmpty ? 'Unique' : c))],
                  onChanged: (v) => setState(() {
                    _color = v;
                    _size = null;
                  }),
                ),
              ),
              const SizedBox(width: MmSpace.s2),
              Expanded(
                child: DropdownButtonFormField<String>(
                  key: ValueKey('pick-size-$_productId-$_color'),
                  initialValue: _size,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Taille'),
                  items: [for (final s in sizes) DropdownMenuItem(value: s, child: Text(s.isEmpty ? 'Unique' : s))],
                  onChanged: (v) => setState(() => _size = v),
                ),
              ),
            ],
          ),
          const SizedBox(height: MmSpace.s2),
          Row(
            children: [
              Text('Quantité', style: text.bodyMedium),
              const Spacer(),
              IconButton(
                tooltip: 'Une de moins',
                icon: const Icon(Icons.remove),
                onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
              ),
              Text('$_qty', key: const ValueKey('pick-qty'), style: text.titleMedium),
              IconButton(
                tooltip: 'Une de plus',
                icon: const Icon(Icons.add),
                onPressed: _qty < 99 ? () => setState(() => _qty++) : null,
              ),
            ],
          ),
          MmButton(
            key: const ValueKey('add-line'),
            label: 'Ajouter',
            variant: MmButtonVariant.secondary,
            loading: _busy,
            onPressed: variant == null || _busy ? null : () => _add(products, variant),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: MmSpace.s2),
          MmBanner(kind: MmBannerKind.error, message: _error!),
        ],
      ],
    );
  }
}
