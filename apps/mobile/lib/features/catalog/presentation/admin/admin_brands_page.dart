import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'catalog_admin_providers.dart';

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
    final name = await _ask(
      title: b == null ? 'Nouvelle marque' : 'Modifier la marque',
      label: 'Nom',
      action: 'Enregistrer',
      initial: b?.name ?? '',
    );
    if (name == null) return;
    await _run((r) => r.saveBrand(id: b?.id, name: name, visible: b?.visible ?? true), 'Marque enregistrée');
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

/// Feuille d'une seule saisie : nom d'une marque ou motif d'un refus.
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
