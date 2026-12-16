import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/features.dart';
import '../../../../design_system/tokens.g.dart';
import '../../domain/shop_models.dart';
import 'shop_providers.dart';
import 'shop_widgets.dart';

/// Recherche plein écran (lot 10.3, maquette V2-Recherche) : récentes, tendances, catégories, puis suggestions
/// pendant la saisie (articles et catégories, fautes tolérées). Renvoie le terme validé (ou un article choisi
/// via [onOpenProduct]) ; la page appelante affiche les résultats.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initial = '', this.onOpenProduct});

  final String initial;

  /// Ouvre la fiche d'un article suggéré.
  final ValueChanged<ShopProduct>? onOpenProduct;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

/// Résultat de la recherche : un terme (résultats) ou une catégorie.
typedef SearchResult = ({String query, String? categoryId});

class _SearchPageState extends ConsumerState<SearchPage> {
  late final _controller = TextEditingController(text: widget.initial);
  final _focus = FocusNode();
  Timer? _debounce;
  String _typed = '';

  @override
  void initState() {
    super.initState();
    _typed = widget.initial;
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit(String term, {String? categoryId}) async {
    final t = term.trim();
    final repo = ref.read(shopRepositoryProvider);
    if (t.isNotEmpty) {
      unawaited(repo.addRecentSearch(t).catchError((_) {}));
      unawaited(repo.logSearch(t).catchError((_) {}));
    }
    if (mounted) Navigator.of(context).pop<SearchResult>((query: t, categoryId: categoryId));
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(shopCatalogProvider).value;
    final words = foldText(_typed).split(' ').where((w) => w.isNotEmpty).toList();
    final forSale = !personalizationEnabled(ref);
    return Scaffold(
      backgroundColor: MmColors.tile,
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          key: const ValueKey('search-field'),
          controller: _controller,
          focusNode: _focus,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Rechercher un article, une catégorie…',
            isDense: true,
            filled: true,
            fillColor: MmColors.surfaceMuted,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
            prefixIcon: const Icon(Icons.search, color: MmColors.inkMuted),
            suffixIcon: _typed.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Effacer',
                    icon: const Icon(Icons.close, color: MmColors.ink),
                    onPressed: () {
                      _controller.clear();
                      setState(() => _typed = '');
                    },
                  ),
          ),
          onChanged: (v) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 120), () {
              if (mounted) setState(() => _typed = v);
            });
          },
          onSubmitted: _submit,
        ),
        actions: [const SizedBox(width: 8)],
      ),
      body: words.isEmpty ? _idle(catalog) : _suggestions(catalog, words, forSale),
    );
  }

  Widget _idle(ShopCatalog? catalog) {
    final recent = ref.watch(recentSearchesProvider).value ?? const <String>[];
    final trending = ref.watch(trendingSearchesProvider).value ?? const <String>[];
    Widget chip(String label, {IconData? icon}) => ActionChip(
      avatar: icon == null ? null : Icon(icon, size: 16, color: MmColors.inkMuted),
      label: Text(label),
      backgroundColor: MmColors.surfaceMuted,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      onPressed: () => _submit(label),
    );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (recent.isNotEmpty) ...[
          Row(
            children: [
              const Expanded(child: _Heading('Recherches récentes')),
              TextButton(
                onPressed: () async {
                  await ref.read(shopRepositoryProvider).clearRecentSearches();
                  ref.invalidate(recentSearchesProvider);
                },
                child: const Text('Effacer'),
              ),
            ],
          ),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final r in recent) chip(r, icon: Icons.history)]),
          const SizedBox(height: 20),
        ],
        if (trending.isNotEmpty) ...[
          const _Heading('Tendances'),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final t in trending) chip(t, icon: Icons.trending_up)]),
          const SizedBox(height: 20),
        ],
        if (catalog != null && catalog.usedCategories.isNotEmpty) ...[
          const _Heading('Catégories'),
          const SizedBox(height: 4),
          for (final c in catalog.usedCategories)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: MmColors.iconTint,
                child: Icon(categoryIcon(c), color: MmColors.ink, size: 20),
              ),
              title: Text(c.name),
              trailing: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
              onTap: () => Navigator.of(context).pop<SearchResult>((query: '', categoryId: c.id)),
            ),
        ],
      ],
    );
  }

  Widget _suggestions(ShopCatalog? catalog, List<String> words, bool forSale) {
    if (catalog == null) return const SizedBox.shrink();
    final products = ShopFilter(query: _typed).apply(catalog, forSaleOnly: forSale);
    final categories = [
      for (final c in catalog.usedCategories)
        if (searchScore(words, name: c.name) > 0) c,
    ];
    return ListView(
      children: [
        ListTile(
          key: const ValueKey('search-all'),
          leading: const Icon(Icons.search, color: MmColors.ink),
          title: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Rechercher « '),
                TextSpan(
                  text: _typed.trim(),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: ' » · ${products.length} article${products.length > 1 ? 's' : ''}'),
              ],
            ),
          ),
          onTap: () => _submit(_typed),
        ),
        for (final c in categories)
          ListTile(
            leading: Icon(categoryIcon(c), color: MmColors.inkMuted),
            title: Text(c.name),
            subtitle: const Text('Catégorie'),
            onTap: () => _submit('', categoryId: c.id),
          ),
        if (products.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Aucun article ne correspond. Essayez un autre mot ou une catégorie.',
              textAlign: TextAlign.center,
              style: TextStyle(color: MmColors.inkMuted),
            ),
          ),
        for (final p in products.take(8))
          ListTile(
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox.square(
                dimension: 44,
                child: ColoredBox(
                  color: MmColors.surfaceMuted,
                  child: CatalogImage(path: p.thumbPath, decodeWidth: 120),
                ),
              ),
            ),
            title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: p.fromPrice(DateTime.now()) == null
                ? null
                : Text('${p.hasVariablePrice ? 'Dès ' : ''}${_amount(p.fromPrice(DateTime.now())!.current)} FCFA'),
            onTap: () {
              unawaited(ref.read(shopRepositoryProvider).addRecentSearch(_typed).catchError((_) {}));
              Navigator.of(context).pop();
              widget.onOpenProduct?.call(p);
            },
          ),
      ],
    );
  }

  static String _amount(int v) {
    final s = v.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
      b.write(s[i]);
    }
    return b.toString();
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 15),
  );
}
