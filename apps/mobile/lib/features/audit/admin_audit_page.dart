import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_lists.dart';
import '../../design_system/components/mm_pinned_search.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/tokens.g.dart';
import 'audit_repository.dart';

String _at(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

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
      appBar: AppBar(title: const Text('Journal des opérations')),
      body: MmPinnedSearch(
        search: MmSearchRow(
          field: TextField(
            key: const ValueKey('audit-search'),
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'N° de commande, article, code…',
              prefixIcon: Icon(Icons.search),
            ),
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

  Widget _tile(AuditItem i, TextStyle? muted) => ExpansionTile(
    tilePadding: const EdgeInsets.symmetric(horizontal: 14),
    title: Text('${i.actionLabel}, ${i.entityLabel}'),
    subtitle: Text('${_at(i.at)}, ${i.actor ?? 'Système'}${i.summary.isEmpty ? '' : '\n${i.summary}'}', style: muted),
    children: [
      for (final c in i.changes.entries)
        ListTile(
          dense: true,
          title: Text(c.key),
          subtitle: Text('${auditValue(c.value.$1)} → ${auditValue(c.value.$2)}'),
        ),
      if (i.changes.isEmpty)
        for (final r in i.record.entries)
          ListTile(dense: true, title: Text(r.key), subtitle: Text(auditValue(r.value))),
    ],
  );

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
