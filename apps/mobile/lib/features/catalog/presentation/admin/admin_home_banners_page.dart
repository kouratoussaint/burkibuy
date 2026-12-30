import '../../../../design_system/components/mm_rich_text.dart';

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../data/banners_repository.dart';
import '../../../../core/format/date_time.dart';
import '../../../banners/banner_design.dart';
import '../../../banners/banner_editor.dart';
import '../../domain/shop_models.dart';
import '../shop/shop_providers.dart';
import '../shop/shop_widgets.dart';
import 'search_trends_card.dart';
import 'category_items.dart';

final bannersRepositoryProvider = Provider<BannersRepository>(
  (ref) => BannersRepository(ref.watch(supabaseClientProvider)),
);

final adminBannersProvider = FutureProvider.autoDispose<List<HomeBanner>>(
  (ref) => ref.watch(bannersRepositoryProvider).list(),
);

/// Sélecteur d'image (remplaçable dans les tests) : octets et extension.
typedef PickedImage = ({List<int> bytes, String extension});
final bannerImagePickerProvider = Provider<Future<PickedImage?> Function()>(
  (ref) => () async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1400, imageQuality: 82);
    if (f == null) return null;
    return (bytes: await f.readAsBytes(), extension: f.name.split('.').last);
  },
);

/// Console · « Accueil de la boutique » (lot 10.3, maquette ADM-M-Accueil-boutique) : bannières de l'accueil
/// (titre, image, lien, période), ordre, activation.
class AdminHomeBannersPage extends ConsumerWidget {
  const AdminHomeBannersPage({super.key});

  static const route = '/admin/accueil-boutique';

  Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function() action, String done) async {
    try {
      await action();
      ref
        ..invalidate(adminBannersProvider)
        ..invalidate(homeBannersProvider);
      if (context.mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } catch (e) {
      if (context.mounted) MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
    }
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, {HomeBanner? banner, int position = 0}) async {
    final design = BannerDesign.fromJson(banner?.view ?? banner?.design);
    final bool? saved;
    if (banner == null) {
      saved = await Navigator.of(context)
          .push<bool>(MaterialPageRoute(builder: (_) => _TemplatesPage(position: position)));
    } else if (design != null) {
      saved = await openHomeBannerEditor(context, design, banner: banner, position: position);
    } else {
      saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: MmColors.tile,
        builder: (_) => _BannerSheet(banner: banner, position: position),
      );
    }
    if (saved ?? false) {
      ref
        ..invalidate(adminBannersProvider)
        ..invalidate(homeBannersProvider);
      if (context.mounted) MmToast.show(context, 'Bannière enregistrée.', kind: MmBannerKind.success);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final banners = ref.watch(adminBannersProvider);
    final repo = ref.read(bannersRepositoryProvider);
    if (!perms.contains('catalog.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Accueil de la boutique')),
        body: const MmEmptyState(
          icon: Icons.lock_outline,
          title: 'Accès réservé',
          message: 'Cette page demande la permission « Catalogue ».',
        ),
      );
    }
    final list = banners.value ?? const <HomeBanner>[];
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Accueil de la boutique')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: MmColors.primary,
        foregroundColor: MmColors.onPrimary,
        icon: const Icon(Icons.add),
        label: const Text('Bannière', style: TextStyle(fontWeight: FontWeight.w700)),
        onPressed: () => _edit(context, ref, position: list.isEmpty ? 0 : list.last.position + 1),
      ),
      body: switch (banners) {
        AsyncError(:final error) when banners.value == null => MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(adminBannersProvider),
        ),
        _ when banners.value == null => const MmListSkeleton(rows: 3),
        _ when list.isEmpty => ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
          children: [
            SizedBox(
              height: 320,
              child: MmEmptyState(
                icon: Icons.view_carousel_outlined,
                title: 'Aucune bannière',
                message: 'Les bannières défilent en haut de l\'accueil : promotions, nouveautés, catégories.',
                actionLabel: 'Créer une bannière',
                onAction: () => _edit(context, ref),
              ),
            ),
            const SearchTrendsCard(),
          ],
        ),
        _ => ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Ordre d\'affichage de haut en bas. Une bannière inactive ou hors période n\'est pas montrée.',
                style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
              ),
            ),
            for (var i = 0; i < list.length; i++)
              Card(
                margin: const EdgeInsets.only(bottom: 10),
                color: MmColors.tile,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 96,
                              height: 40,
                              child: BannerDesign.fromJson(list[i].view ?? list[i].design) != null
                                  ? DesignBanner(BannerDesign.fromJson(list[i].view ?? list[i].design)!, fill: true)
                                  : list[i].imagePath == null
                                  ? ColoredBox(
                                      color: Color(int.parse('FF${list[i].background.substring(1)}', radix: 16)),
                                    )
                                  : CatalogImage(path: list[i].imagePath, decodeWidth: 300),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(list[i].title, style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text(
                                  _linkLabel(list[i]),
                                  style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: list[i].active,
                            activeTrackColor: MmColors.primary,
                            onChanged: (v) => _run(
                              context,
                              ref,
                              () => repo.setActive(list[i].id, v),
                              v ? 'Bannière affichée.' : 'Bannière masquée.',
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          MmStatusPill(
                            label: list[i].isLive(DateTime.now())
                                ? 'En ligne'
                                : list[i].active
                                ? 'Programmée ou terminée'
                                : 'Inactive',
                            kind: list[i].isLive(DateTime.now()) ? MmPillKind.ok : MmPillKind.mute,
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: 'Monter',
                            onPressed: i == 0
                                ? null
                                : () => _run(context, ref, () => repo.swap(list[i], list[i - 1]), 'Ordre modifié.'),
                            icon: const Icon(Icons.arrow_upward),
                          ),
                          IconButton(
                            tooltip: 'Descendre',
                            onPressed: i == list.length - 1
                                ? null
                                : () => _run(context, ref, () => repo.swap(list[i], list[i + 1]), 'Ordre modifié.'),
                            icon: const Icon(Icons.arrow_downward),
                          ),
                          IconButton(
                            tooltip: 'Modifier',
                            onPressed: () => _edit(context, ref, banner: list[i]),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                          IconButton(
                            tooltip: 'Supprimer',
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  title: const Text('Supprimer la bannière ?'),
                                  content: Text('« ${list[i].title} » ne sera plus affichée.'),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Garder')),
                                    TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Supprimer')),
                                  ],
                                ),
                              );
                              if ((ok ?? false) && context.mounted) {
                                await _run(context, ref, () => repo.delete(list[i]), 'Bannière supprimée.');
                              }
                            },
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            const SearchTrendsCard(),
          ],
        ),
      },
    );
  }

  static String _linkLabel(HomeBanner b) => switch (b.linkKind) {
    'category' => 'Ouvre une catégorie',
    'product' => 'Ouvre un article',
    'promo' => 'Ouvre les promotions',
    'newest' => 'Ouvre les nouveautés',
    'shop' => 'Ouvre une boutique',
    'shops' => 'Ouvre les boutiques',
    _ => 'Sans lien',
  };
}

List<BannerProduct> _bannerProducts(ShopCatalog? c) => [
  for (final p in c?.products ?? const <ShopProduct>[])
    if (p.thumbPath != null) (id: p.id, name: p.name, thumb: p.thumbPath, price: p.fromPrice(DateTime.now())?.current),
];

/// Les huit modèles, ou une image (maquette L4-22).
class _TemplatesPage extends ConsumerWidget {
  const _TemplatesPage({required this.position});

  final int position;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Nouvelle bannière')),
    body: BannerGallery(
      templates: BannerTemplate.values,
      products: _bannerProducts(ref.watch(shopCatalogProvider).value),
      onPick: (d) async {
        final saved = await openHomeBannerEditor(context, d, position: position);
        if ((saved ?? false) && context.mounted) Navigator.pop(context, true);
      },
      onOwnImage: () async {
        final saved = await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          backgroundColor: MmColors.tile,
          builder: (_) => _BannerSheet(position: position),
        );
        if ((saved ?? false) && context.mounted) Navigator.pop(context, true);
      },
    ),
  );
}

/// Modifie une bannière de l'accueil faite d'un modèle : la boutique, la catégorie, la page ouverte et le début.
Future<bool?> openHomeBannerEditor(BuildContext context, BannerDesign d, {HomeBanner? banner, int position = 0}) =>
    Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _HomeBannerEditor(design: d, banner: banner, position: position),
      ),
    );

class _HomeBannerEditor extends ConsumerStatefulWidget {
  const _HomeBannerEditor({required this.design, this.banner, required this.position});

  final BannerDesign design;
  final HomeBanner? banner;
  final int position;

  @override
  ConsumerState<_HomeBannerEditor> createState() => _HomeBannerEditorState();
}

class _HomeBannerEditorState extends ConsumerState<_HomeBannerEditor> {
  late String _link =
      widget.banner?.linkKind ??
      switch (widget.design.template) {
        BannerTemplate.promo => 'promo',
        BannerTemplate.star => 'product',
        BannerTemplate.shop => 'shop',
        BannerTemplate.category => 'category',
        BannerTemplate.notice => 'none',
        _ => 'newest',
      };
  late String? _category = _link == 'category' ? widget.banner?.linkValue : null;
  late DateTime? _starts = widget.banner?.startsAt?.toLocal();

  String? _value(BannerDesign d) => switch (_link) {
    'category' => _category,
    'product' => d.productIds.firstOrNull,
    'shop' => d.shopId,
    _ => null,
  };

  Future<void> _save(BannerDesign d) => ref
      .read(bannersRepositoryProvider)
      .save(
        HomeBanner(
          id: widget.banner?.id ?? '',
          // Titre, texte et fond gardés pour les anciennes versions de l'application.
          title: d.heading.length > 60 ? d.heading.substring(0, 60) : d.heading,
          subtitle: d.text,
          background:
              '#${(bannerColors[d.color]!.background.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
          linkKind: _link,
          linkValue: _value(d),
          startsAt: _starts,
          endsAt: d.endsAt,
          position: widget.banner?.position ?? widget.position,
          active: widget.banner?.active ?? true,
          design: d.toJson(),
        ),
        id: widget.banner?.id,
      );

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(shopCatalogProvider).value;
    final shops = ref.watch(shopsListProvider).value ?? const <ShopCardInfo>[];
    final categories = catalog?.usedCategories ?? const <ShopCategory>[];
    return BannerEditorPage(
      initial: widget.design,
      products: _bannerProducts(catalog),
      links: const {},
      onSave: _save,
      canSave: (d) => !const {'category', 'product', 'shop'}.contains(_link) || _value(d) != null,
      extra: (context, d, change) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          if (d.template == BannerTemplate.shop)
            DropdownButtonFormField<String>(
              key: const ValueKey('banner-shop'),
              isExpanded: true,
              initialValue: shops.any((s) => s.id == d.shopId) ? d.shopId : null,
              decoration: const InputDecoration(labelText: 'Boutique'),
              items: [for (final s in shops) DropdownMenuItem(value: s.id, child: Text(s.name))],
              onChanged: (id) {
                final s = shops.firstWhere((s) => s.id == id);
                change(
                  d.copyWith(
                    shop: (id: s.id, name: s.name, logo: s.logoPath, rating: s.rating, reviews: s.reviews),
                    products: [
                      for (final p in _bannerProducts(catalog))
                        if (catalog!.products.any((x) => x.id == p.id && x.seller?.id == id)) p,
                    ].take(3).toList(),
                  ),
                );
              },
            ),
          DropdownButtonFormField<String>(
            key: const ValueKey('banner-home-link'),
            isExpanded: true,
            initialValue: _link,
            decoration: const InputDecoration(labelText: 'Ouvre'),
            items: [
              for (final (v, l) in [
                ('promo', 'La page Promo'),
                ('newest', 'Les nouveautés'),
                ('shops', 'Les boutiques'),
                ('category', 'Une catégorie'),
                if (d.productIds.isNotEmpty || _link == 'product') ('product', 'L’article choisi'),
                if (d.template == BannerTemplate.shop) ('shop', 'La boutique'),
                ('none', 'Rien'),
              ])
                DropdownMenuItem(value: v, child: Text(l)),
            ],
            onChanged: (v) => setState(() => _link = v ?? 'none'),
          ),
          if (_link == 'category')
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: categories.any((c) => c.id == _category) ? _category : null,
              decoration: const InputDecoration(labelText: 'Catégorie'),
              items: shopCategoryItems(categories),
              onChanged: (v) => setState(() => _category = v),
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule_rounded, color: MmColors.primary),
            title: Text(_starts == null ? 'Affichée tout de suite' : 'À partir du ${mmDateTime(_starts!)}'),
            trailing: _starts == null
                ? null
                : IconButton(
                    tooltip: 'Afficher tout de suite',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _starts = null),
                  ),
            onTap: () async {
              final at = await pickMoment(context, initial: _starts);
              if (at != null && mounted) setState(() => _starts = at);
            },
          ),
        ],
      ),
    );
  }
}

const bannerBackgrounds = <(String, String)>[
  ('#306E35', 'Vert BurkiBuy'),
  ('#111827', 'Noir'),
  ('#047857', 'Émeraude'),
  ('#E2EFE3', 'Vert clair'),
];

class _BannerSheet extends ConsumerStatefulWidget {
  const _BannerSheet({this.banner, this.position = 0});

  final HomeBanner? banner;
  final int position;

  @override
  ConsumerState<_BannerSheet> createState() => _BannerSheetState();
}

class _BannerSheetState extends ConsumerState<_BannerSheet> {
  late final _title = TextEditingController(text: widget.banner?.title);
  late final _subtitle = TextEditingController(text: widget.banner?.subtitle);
  late String _background = widget.banner?.background ?? '#306E35';
  late String _linkKind = widget.banner?.linkKind ?? 'promo';
  late String? _linkValue = widget.banner?.linkValue;
  late String? _imagePath = widget.banner?.imagePath;
  late DateTime? _endsAt = widget.banner?.endsAt;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picked = await ref.read(bannerImagePickerProvider)();
    if (picked == null) return;
    setState(() => _busy = true);
    try {
      final path = await ref
          .read(bannersRepositoryProvider)
          .uploadImage(Uint8List.fromList(picked.bytes), picked.extension);
      setState(() => _imagePath = path);
    } catch (e) {
      setState(() => _error = mmErrorMessage(e, 'Envoi de l\'image impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) return setState(() => _error = 'Le titre est obligatoire.');
    if ((_linkKind == 'category' || _linkKind == 'product') && _linkValue == null) {
      return setState(() => _error = 'Choisissez la destination du lien.');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(bannersRepositoryProvider)
          .save(
            HomeBanner(
              id: widget.banner?.id ?? '',
              title: title,
              subtitle: _subtitle.text.trim().isEmpty ? null : _subtitle.text.trim(),
              imagePath: _imagePath,
              background: _background,
              linkKind: _linkKind,
              linkValue: (_linkKind == 'category' || _linkKind == 'product') ? _linkValue : null,
              startsAt: widget.banner?.startsAt,
              endsAt: _endsAt,
              position: widget.banner?.position ?? widget.position,
              active: widget.banner?.active ?? true,
            ),
            id: widget.banner?.id,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = mmErrorMessage(e, 'Enregistrement impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(shopCatalogProvider).value;
    final categories = catalog?.usedCategories ?? const <ShopCategory>[];
    final products = catalog?.products ?? const <ShopProduct>[];
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(
              widget.banner == null ? 'Nouvelle bannière' : 'Modifier la bannière',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            TextField(
              key: const ValueKey('banner-title'),
              controller: _title,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Titre', border: OutlineInputBorder()),
            ),
            MmRichTextField(controller: _subtitle, label: 'Sous-titre (facultatif)', maxLength: 120, minLines: 2),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _pickImage,
                    icon: const Icon(Icons.image_outlined),
                    label: Text(_imagePath == null ? 'Ajouter une image' : 'Changer l\'image'),
                  ),
                ),
                if (_imagePath != null)
                  IconButton(
                    tooltip: 'Retirer l\'image',
                    onPressed: () => setState(() => _imagePath = null),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            if (_imagePath == null)
              Wrap(
                spacing: 8,
                children: [
                  for (final (hex, label) in bannerBackgrounds)
                    ChoiceChip(
                      avatar: CircleAvatar(backgroundColor: Color(int.parse('FF${hex.substring(1)}', radix: 16))),
                      label: Text(label),
                      selected: _background == hex,
                      onSelected: (_) => setState(() => _background = hex),
                    ),
                ],
              ),
            DropdownButtonFormField<String>(
              initialValue: _linkKind,
              decoration: const InputDecoration(labelText: 'Au toucher', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'promo', child: Text('Ouvrir les promotions')),
                DropdownMenuItem(value: 'newest', child: Text('Ouvrir les nouveautés')),
                DropdownMenuItem(value: 'category', child: Text('Ouvrir une catégorie')),
                DropdownMenuItem(value: 'product', child: Text('Ouvrir un article')),
                DropdownMenuItem(value: 'none', child: Text('Rien (information)')),
              ],
              onChanged: (v) => setState(() {
                _linkKind = v ?? 'none';
                _linkValue = null;
              }),
            ),
            if (_linkKind == 'category')
              DropdownButtonFormField<String>(
                initialValue: categories.any((c) => c.id == _linkValue) ? _linkValue : null,
                decoration: const InputDecoration(labelText: 'Catégorie', border: OutlineInputBorder()),
                items: shopCategoryItems(categories),
                onChanged: (v) => setState(() => _linkValue = v),
              ),
            if (_linkKind == 'product')
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: products.any((p) => p.id == _linkValue) ? _linkValue : null,
                decoration: const InputDecoration(labelText: 'Article', border: OutlineInputBorder()),
                items: [
                  for (final p in products)
                    DropdownMenuItem(
                      value: p.id,
                      child: Text(p.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => _linkValue = v),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(
                _endsAt == null ? 'Sans date de fin' : 'Fin : ${_endsAt!.day}/${_endsAt!.month}/${_endsAt!.year}',
              ),
              trailing: _endsAt == null
                  ? null
                  : IconButton(
                      tooltip: 'Retirer la date de fin',
                      onPressed: () => setState(() => _endsAt = null),
                      icon: const Icon(Icons.close),
                    ),
              onTap: () async {
                final now = DateTime.now();
                final d = await showDatePicker(
                  context: context,
                  firstDate: now,
                  lastDate: now.add(const Duration(days: 365)),
                  initialDate: _endsAt ?? now.add(const Duration(days: 7)),
                );
                if (d != null) setState(() => _endsAt = DateTime(d.year, d.month, d.day, 23, 59));
              },
            ),
            if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
            FilledButton(
              key: const ValueKey('banner-save'),
              style: FilledButton.styleFrom(
                backgroundColor: MmColors.primary,
                foregroundColor: MmColors.onPrimary,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _busy ? null : _save,
              child: const Text('Enregistrer', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}
