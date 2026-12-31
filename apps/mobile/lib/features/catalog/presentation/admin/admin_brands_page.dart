import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/supabase/providers.dart';
import '../../../../design_system/components/mm_pinned_search.dart';
import '../../../../design_system/components/mm_banner.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_text_field.dart';
import '../../../../design_system/components/mm_tile.dart';
import '../../../../design_system/components/mm_toast.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../admin/data/console_repository.dart' show consoleHeaderProvider;
import '../../../shops/admin/market_widgets.dart' show MarketGate;
import '../../data/catalog_repository.dart';
import '../../domain/catalog_helpers.dart';
import '../shop/shop_widgets.dart' show CatalogImage;
import 'catalog_admin_providers.dart';

/// Photo du téléphone choisie pour un logo, réduite (remplaçable dans les tests).
final brandLogoPickerProvider = Provider<Future<Uint8List?> Function()>(
  (ref) => () async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 400, maxHeight: 400);
    return f?.readAsBytes();
  },
);

String _articles(int n) => '$n article${n > 1 ? 's' : ''}';

/// Marques : celles que les vendeurs proposent, puis la liste où ils choisissent (même page que la console Web).
class AdminBrandsPage extends ConsumerStatefulWidget {
  const AdminBrandsPage({super.key});

  static const route = '/admin/marques';

  @override
  ConsumerState<AdminBrandsPage> createState() => _AdminBrandsPageState();
}

class _AdminBrandsPageState extends ConsumerState<AdminBrandsPage> {
  final _search = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(CatalogRepository) action, String done) async {
    setState(() => _busy = true);
    try {
      await action(ref.read(catalogRepositoryProvider));
      ref
        ..invalidate(adminBrandsProvider)
        ..invalidate(brandChoicesProvider)
        ..invalidate(consoleHeaderProvider);
      if (mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, e.toString(), kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _ask({required String title, required String label, required String action, String initial = ''}) =>
      showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: MmColors.tile,
        builder: (_) => _TextSheet(title: title, label: label, action: action, initial: initial),
      );

  Future<void> _edit(Brand? b) async {
    final v = await showModalBottomSheet<({String name, String? logo})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: MmColors.tile,
      builder: (_) => _BrandSheet(brand: b),
    );
    if (v == null) return;
    await _run(
      (r) => r.saveBrand(
        id: b?.id,
        name: v.name,
        visible: b?.visible ?? true,
        logo: v.logo == b?.logoPath ? null : (path: v.logo),
      ),
      'Marque enregistrée',
    );
  }

  Future<void> _refuse(Brand b) async {
    final reason = await _ask(title: 'Refuser ${b.name} ?', label: 'Motif envoyé au vendeur', action: 'Refuser');
    if (reason == null) return;
    await _run((r) => r.decideBrand(b.id!, 'refuse', reason: reason), 'Marque refusée ; le vendeur est prévenu.');
  }

  Future<void> _merge(Brand b, List<Brand> others) async {
    final into = await showDialog<Brand>(
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('Réunir ${b.name} avec'),
        children: [
          for (final o in others)
            if (o.id != b.id) SimpleDialogOption(onPressed: () => Navigator.pop(c, o), child: Text(o.name)),
        ],
      ),
    );
    if (into == null) return;
    await _run((r) => r.decideBrand(b.id!, 'merge', into: into.id), 'Articles passés à la marque ${into.name}');
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('catalog.manage')) {
      return const MarketGate(title: 'Marques', right: 'Gérer le catalogue', allowed: false, child: SizedBox.shrink());
    }
    final brands = ref.watch(adminBrandsProvider);
    final all = brands.value ?? const <Brand>[];
    final pending = [
      for (final b in all)
        if (b.pending) b,
    ];
    final known = [
      for (final b in all)
        if (!b.pending) b,
    ];
    final key = slugify(_search.text);
    return Scaffold(
      appBar: AppBar(title: const Text('Marques')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: MmColors.primary,
        foregroundColor: MmColors.onPrimary,
        icon: const Icon(Icons.add),
        label: const Text('Marque'),
        onPressed: _busy ? null : () => _edit(null),
      ),
      body: MmPinnedSearch(
        search: known.isEmpty
            ? null
            : MmTextField(
                label: 'Chercher une marque',
                icon: Icons.search,
                controller: _search,
                onChanged: (_) => setState(() {}),
              ),
        child: RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(adminBrandsProvider.future),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, MmSizes.pageGutter, MmSizes.pageGutter, 96),
            children: [
              if (brands.hasError && !brands.hasValue)
                MmErrorState(
                  message: brands.error is CatalogFailure ? '${brands.error}' : 'Chargement impossible.',
                  onRetry: () => ref.invalidate(adminBrandsProvider),
                )
              else if (!brands.hasValue)
                const MmListSkeleton(rows: 5, padding: EdgeInsets.zero)
              else ...[
                if (pending.isNotEmpty) ...[
                  MmTile(
                    title: 'À vérifier',
                    icon: Icons.loyalty_outlined,
                    trailing: MmStatusPill(label: '${pending.length}', kind: MmPillKind.warn),
                    children: [
                      const Text('Les articles sont déjà en vente ; la marque s’affiche une fois acceptée.'),
                      for (final b in pending)
                        Column(
                          key: ValueKey('pending-${b.name}'),
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                            Text(
                              [?b.shopName, _articles(b.products)].join(', '),
                              style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                FilledButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _run((r) => r.decideBrand(b.id!, 'accept'), 'Marque acceptée'),
                                  child: const Text('Accepter'),
                                ),
                                OutlinedButton(
                                  onPressed: _busy || known.isEmpty ? null : () => _merge(b, known),
                                  child: const Text('Réunir…'),
                                ),
                                OutlinedButton(
                                  onPressed: _busy ? null : () => _refuse(b),
                                  child: const Text('Refuser'),
                                ),
                              ],
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: MmSpace.s4),
                ],
                if (known.isEmpty)
                  const MmEmptyState(
                    icon: Icons.loyalty_outlined,
                    title: 'Aucune marque pour le moment',
                    message: 'Ajoutez celles que vos vendeurs proposent le plus.',
                  )
                else ...[
                  Material(
                    color: MmColors.tile,
                    borderRadius: BorderRadius.circular(MmRadius.tile),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (final b in known)
                          if (slugify(b.name).contains(key))
                            ListTile(
                              key: ValueKey('brand-${b.name}'),
                              leading: _Logo(b.logoPath),
                              title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: Text('${_articles(b.products)}${b.visible ? '' : ', cachée'}'),
                              onTap: _busy ? null : () => _edit(b),
                              onLongPress: _busy ? null : () => _merge(b, known),
                              trailing: Switch(
                                value: b.visible,
                                onChanged: _busy
                                    ? null
                                    : (v) => _run(
                                        (r) => r.saveBrand(id: b.id, name: b.name, visible: v),
                                        v ? 'Marque visible' : 'Marque cachée',
                                      ),
                              ),
                            ),
                      ],
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: MmSpace.s2),
                    child: Text(
                      'Appui long : réunir avec une autre marque.',
                      style: TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Logo sur fond blanc ; repère gris s'il manque.
class _Logo extends StatelessWidget {
  const _Logo(this.path, {this.size = 44});

  final String? path;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    padding: const EdgeInsets.all(5),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: MmColors.border),
    ),
    child: path == null
        ? const Icon(Icons.add_photo_alternate_outlined, size: 20, color: MmColors.inkMuted)
        : CatalogImage(path: path, decodeWidth: 160, fit: BoxFit.contain),
  );
}

/// Nom et logo d'une marque, comme dans la console Web.
class _BrandSheet extends ConsumerStatefulWidget {
  const _BrandSheet({required this.brand});

  final Brand? brand;

  @override
  ConsumerState<_BrandSheet> createState() => _BrandSheetState();
}

class _BrandSheetState extends ConsumerState<_BrandSheet> {
  late final _name = TextEditingController(text: widget.brand?.name ?? '');
  late String? _logo = widget.brand?.logoPath;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final bytes = await ref.read(brandLogoPickerProvider)();
      if (bytes == null) return;
      final path = await ref.read(catalogRepositoryProvider).uploadBrandLogo(bytes);
      if (mounted) setState(() => _logo = path);
    } catch (e) {
      if (mounted) setState(() => _error = mmErrorMessage(e, 'Envoi du logo impossible. Réessayez.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      MmSizes.pageGutter,
      0,
      MmSizes.pageGutter,
      MediaQuery.viewInsetsOf(context).bottom + MmSpace.s4,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: MmSpace.s4,
        children: [
          Text(
            widget.brand == null ? 'Nouvelle marque' : 'Modifier la marque',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          MmTextField(
            key: const ValueKey('sheet-text'),
            label: 'Nom',
            controller: _name,
            showLabelAbove: true,
            onChanged: (_) => setState(() {}),
          ),
          Row(
            spacing: 12,
            children: [
              _Logo(_logo, size: 72),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Logo (facultatif)', style: TextStyle(fontWeight: FontWeight.w600)),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton(
                          key: const ValueKey('brand-logo'),
                          onPressed: _busy ? null : _pick,
                          child: Text(
                            _busy
                                ? 'Envoi…'
                                : _logo == null
                                ? 'Ajouter une image'
                                : 'Changer',
                          ),
                        ),
                        if (_logo != null)
                          TextButton(
                            key: const ValueKey('brand-logo-remove'),
                            onPressed: _busy ? null : () => setState(() => _logo = null),
                            child: const Text('Retirer'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_error case final e?) MmBanner(kind: MmBannerKind.error, message: e),
          MmButton(
            label: 'Enregistrer',
            onPressed: _busy || _name.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, (name: _name.text.trim(), logo: _logo)),
          ),
        ],
      ),
    ),
  );
}

/// Feuille d'une seule saisie : motif d'un refus.
class _TextSheet extends StatefulWidget {
  const _TextSheet({required this.title, required this.label, required this.action, required this.initial});

  final String title;
  final String label;
  final String action;
  final String initial;

  @override
  State<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<_TextSheet> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      MmSizes.pageGutter,
      0,
      MmSizes.pageGutter,
      MediaQuery.viewInsetsOf(context).bottom + MmSpace.s4,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: MmSpace.s4,
      children: [
        Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
        MmTextField(
          key: const ValueKey('sheet-text'),
          label: widget.label,
          controller: _text,
          showLabelAbove: true,
          onChanged: (_) => setState(() {}),
        ),
        MmButton(
          label: widget.action,
          onPressed: _text.text.trim().isEmpty ? null : () => Navigator.pop(context, _text.text.trim()),
        ),
      ],
    ),
  );
}
