import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/date_time.dart';
import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_tone.dart';
import '../../design_system/components/mm_lists.dart';
import '../../design_system/components/mm_pinned_search.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/tokens.g.dart';
import '../exports/export_document.dart';
import '../exports/export_widgets.dart';
import 'audit_repository.dart';

/// Sens des couleurs du journal (maquette L3-16) : vert = création, bleu = modification, rouge = suppression ou
/// suspension, ambre = argent, violet = droits.
(IconData, MmTone) _look(AuditItem i) => switch (i.tone) {
  'create' => (Icons.add_rounded, MmTone.ok),
  'delete' => (RegExp('suspendu|bloqué').hasMatch(i.title) ? Icons.lock_outline : Icons.delete_outline, MmTone.bad),
  'money' => (Icons.payments_outlined, MmTone.wait),
  'access' => (Icons.lock_outline, MmTone.note),
  _ => (Icons.edit_outlined, MmTone.info),
};

/// Administration › Journal des opérations (lot C7).
class AdminAuditPage extends ConsumerStatefulWidget {
  const AdminAuditPage({super.key});

  static const route = '/admin/journal';

  @override
  ConsumerState<AdminAuditPage> createState() => _AdminAuditPageState();
}

class _AdminAuditPageState extends ConsumerState<AdminAuditPage> {
  final _search = TextEditingController();
  final _items = <AuditItem>[];
  List<({String entity, String label})> _entities = const [];
  String? _entity;
  String _group = 'day';
  int? _next;
  bool _loading = false;
  String? _error;
  bool _started = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final p = await ref
          .read(auditRepositoryProvider)
          .page(entity: _entity, search: _search.text, before: more ? _next : null);
      if (!mounted) return;
      setState(() {
        if (!more) _items.clear();
        _items.addAll(p.items);
        _next = p.nextBefore;
        if (p.entities.isNotEmpty) _entities = p.entities;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('audit.read')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Journal des opérations')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.info,
            message: 'Cette page demande la permission « Consulter le journal ».',
          ),
        ),
      );
    }
    if (!_started) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.inkMuted);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Journal des opérations'),
        actions: [ExportAction<AuditItem>(load: () async => _spec(_items))],
      ),
      body: MmPinnedSearch(
        search: MmSearchRow(
          field: TextField(
            key: const ValueKey('audit-search'),
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(hintText: 'Commande, article, personne', prefixIcon: Icon(Icons.search)),
            onSubmitted: (_) => _load(),
          ),
          organize: MmOrganizeButton(filters: _entity == null ? 0 : 1, onPressed: _organize),
        ),
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
            MmGroupedList<AuditItem>(
              groups: mmGroupRows(_items, switch (_group) {
                'entity' => (i) => (id: i.entityLabel, label: i.entityLabel),
                'actor' => (i) => (id: i.actor ?? '', label: i.actor ?? 'Système'),
                _ => (i) => mmDayGroup(i.at),
              }),
              detail: (g) => '${g.rows.length} opération${g.rows.length > 1 ? 's' : ''}',
              expandAll: _search.text.isNotEmpty,
              row: (i) => _tile(i, muted),
            ),
            if (!_loading && _items.isEmpty && _error == null) Text('Aucune opération pour ces filtres.', style: muted),
            if (_loading) const Center(child: CircularProgressIndicator(color: MmColors.primary)),
            if (_next != null && !_loading)
              TextButton(onPressed: () => _load(more: true), child: const Text('Plus ancien')),
          ],
        ),
      ),
    );
  }

  static ExportSpec<AuditItem> _spec(List<AuditItem> rows) => ExportSpec(
    title: 'Journal des opérations',
    filename: exportName('journal'),
    rows: rows,
    columns: [
      ExportColumn('Date', (i) => mmDateTime(i.at), width: 17),
      ExportColumn('Par', (i) => i.actor ?? 'Système', width: 20),
      ExportColumn('Opération', (i) => i.title, width: 24),
      ExportColumn('Détail', (i) => i.detail, width: 40),
    ],
  );

  Widget _tile(AuditItem i, TextStyle? muted) {
    final (icon, tone) = _look(i);
    return ExpansionTile(
      key: PageStorageKey('audit-${i.id}'),
      tilePadding: const EdgeInsets.symmetric(horizontal: 14),
      childrenPadding: const EdgeInsets.fromLTRB(66, 0, 14, 14),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      shape: const Border(),
      leading: MmToneIcon(icon, tone: tone, size: 40),
      title: Text(i.title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(
        '${i.detail.isEmpty ? '' : '${i.detail}\n'}${i.actor ?? 'Système'}, '
        '${_group == 'day' ? mmTime(i.at) : mmDateTime(i.at)}',
        style: muted,
      ),
      children: [
        for (final r in i.rows)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text.rich(
              TextSpan(
                text: '${r.label[0].toUpperCase()}${r.label.substring(1)} : ',
                style: muted,
                children: [
                  if (r.before != null) TextSpan(text: '${r.before}, puis '),
                  TextSpan(
                    text: r.after,
                    style: const TextStyle(fontWeight: FontWeight.w700, color: MmColors.ink),
                  ),
                ],
              ),
            ),
          ),
        if (i.rows.isEmpty) Text('Aucun autre détail.', style: muted),
      ],
    );
  }

  Future<void> _organize() async {
    final v = await showMmOrganize(
      context,
      sections: [
        const MmOrganizeSection('group', 'Regrouper par', [
          ('day', 'Jour'),
          ('actor', 'Membre'),
          ('entity', 'Domaine'),
        ]),
        MmOrganizeSection('entity', 'Domaine', [('', 'Tous'), for (final e in _entities) (e.entity, e.label)]),
      ],
      value: {
        'group': {_group},
        'entity': {_entity ?? ''},
      },
      result: (_) => 'Voir les opérations',
    );
    if (v == null || !mounted) return;
    final entity = v.one('entity', '');
    final reload = entity != (_entity ?? '');
    setState(() {
      _group = v.one('group', 'day');
      _entity = entity.isEmpty ? null : entity;
    });
    if (reload) await _load();
  }
}
