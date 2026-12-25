import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_setting_row.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../legal_document.dart';
import '../legal_page.dart';
import 'legal_admin_repository.dart';

String _when(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

const _icons = {
  LegalIds.terms: Icons.gavel_outlined,
  LegalIds.privacy: Icons.privacy_tip_outlined,
  LegalIds.deletion: Icons.person_remove_outlined,
  LegalIds.sellers: Icons.storefront_outlined,
};

/// Console › Textes juridiques (P2-D, C12, D104) : les textes, leur version et un brouillon éventuel.
class AdminLegalPage extends ConsumerWidget {
  const AdminLegalPage({super.key});

  static const route = '/admin/textes-juridiques';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('settings.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Textes juridiques')),
        body: const MmEmptyState(
          icon: Icons.lock_outline,
          title: 'Accès réservé',
          message: 'Cette page demande la permission « Paramètres ».',
        ),
      );
    }
    final list = ref.watch(legalAdminListProvider);
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Textes juridiques')),
      body: switch (list) {
        AsyncError(:final error) => Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.error, message: mmErrorMessage(error, 'Chargement impossible.')),
        ),
        AsyncData(:final value) => ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            for (final d in value) ...[
              MmTile(
                padding: EdgeInsets.zero,
                children: [
                  ListTile(
                    key: ValueKey('legal-${d.id}'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(10)),
                      child: Icon(_icons[d.id] ?? Icons.description_outlined, color: MmColors.ink),
                    ),
                    title: Text(d.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(
                      d.draftAt != null
                          ? 'Version du ${legalVersionDate(d.version)} · brouillon en cours'
                          : 'Version du ${legalVersionDate(d.version)}',
                      style: TextStyle(color: d.draftAt != null ? MmColors.discount : MmColors.inkMuted),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await context.push(AdminLegalEditPage.routeFor(d.id));
                      ref.invalidate(legalAdminListProvider);
                    },
                  ),
                ],
              ),
              const SizedBox(height: MmSpace.s3),
            ],
            const MmSettingNote(
              'Une nouvelle version des conditions ou de la politique de confidentialité est demandée à chaque client à '
              'sa prochaine ouverture de l’application. Une correction mineure garde la version.',
            ),
          ],
        ),
        _ => const MmListSkeleton(rows: 3),
      },
    );
  }
}

/// Modifier un texte : rédaction, aperçu, historique ; enregistrer le brouillon, publier.
class AdminLegalEditPage extends ConsumerWidget {
  const AdminLegalEditPage({super.key, required this.id});

  static const route = '/admin/textes-juridiques/:id';
  static String routeFor(String id) => '/admin/textes-juridiques/$id';

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(legalAdminDetailProvider(id));
    return switch (detail) {
      AsyncData(:final value) => _Editor(key: ValueKey('${value.version}:${value.draft?.at}'), doc: value),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(title: const Text('Texte juridique')),
        body: Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.error, message: mmErrorMessage(error, 'Chargement impossible.')),
        ),
      ),
      _ => Scaffold(
        appBar: AppBar(title: const Text('Texte juridique')),
        body: const MmListSkeleton(rows: 4),
      ),
    };
  }
}

class _Editor extends ConsumerStatefulWidget {
  const _Editor({super.key, required this.doc});

  final LegalDetail doc;

  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  late final _title = TextEditingController(text: widget.doc.draft?.title ?? widget.doc.title);
  late final _body = TextEditingController(text: widget.doc.draft?.body ?? widget.doc.body);
  bool _busy = false;

  LegalDetail get d => widget.doc;
  bool get _dirty => _title.text != (d.draft?.title ?? d.title) || _body.text != (d.draft?.body ?? d.body);
  bool get _changed => _title.text != d.title || _body.text != d.body;

  @override
  void initState() {
    super.initState();
    _title.addListener(_refresh);
    _body.addListener(_refresh);
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<bool> _run(Future<void> Function() op, String done) async {
    setState(() => _busy = true);
    try {
      await op();
      if (mounted) MmToast.show(context, done, kind: MmBannerKind.success);
      return true;
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Action impossible.'), kind: MmBannerKind.error);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _reload() {
    ref
      ..invalidate(legalAdminDetailProvider(d.id))
      ..invalidate(legalAdminListProvider)
      ..invalidate(legalDocumentProvider(d.id));
  }

  Future<void> _saveDraft() async {
    if (await _run(
      () => ref.read(legalAdminRepositoryProvider).saveDraft(d.id, _title.text.trim(), _body.text),
      'Brouillon enregistré.',
    )) {
      _reload();
    }
  }

  Future<void> _publish() async {
    final choice = await showModalBottomSheet<({bool minor, String note})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PublishSheet(doc: d),
    );
    if (choice == null) return;
    final repo = ref.read(legalAdminRepositoryProvider);
    if (await _run(() async {
      if (_dirty) await repo.saveDraft(d.id, _title.text.trim(), _body.text);
      await repo.publish(d.id, minor: choice.minor, note: choice.note);
    }, choice.minor ? 'Correction publiée.' : 'Nouvelle version publiée.')) {
      _reload();
    }
  }

  void _mark(String m) {
    final v = _body.value;
    final a = v.selection.isValid ? v.selection.start : v.text.length;
    final b = v.selection.isValid ? v.selection.end : v.text.length;
    final t = v.text;
    if (m == 'bold') {
      final sel = t.substring(a, b).isEmpty ? 'texte' : t.substring(a, b);
      final next = '${t.substring(0, a)}**$sel**${t.substring(b)}';
      _body.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: a + sel.length + 4),
      );
      return;
    }
    final start = a == 0 ? 0 : t.lastIndexOf('\n', a - 1) + 1;
    final endIdx = t.indexOf('\n', b);
    final end = endIdx == -1 ? t.length : endIdx;
    final lines = t.substring(start, end).split('\n');
    final out = [
      for (final (i, l) in lines.indexed)
        switch (m) {
          'h2' => '## ${l.replaceFirst(RegExp(r'^(## |- |\d+\. )'), '')}',
          'ul' => '- ${l.replaceFirst(RegExp(r'^(## |- |\d+\. )'), '')}',
          _ => '${i + 1}. ${l.replaceFirst(RegExp(r'^(## |- |\d+\. )'), '')}',
        },
    ].join('\n');
    _body.value = TextEditingValue(
      text: t.substring(0, start) + out + t.substring(end),
      selection: TextSelection.collapsed(offset: start + out.length),
    );
  }

  Widget _write() => ListView(
    padding: const EdgeInsets.all(MmSizes.pageGutter),
    children: [
      MmBanner(
        kind: d.draft != null ? MmBannerKind.warning : MmBannerKind.info,
        message: d.draft != null
            ? 'Brouillon du ${_when(d.draft!.at)}${d.draft!.by != null ? ' par ${d.draft!.by}' : ''}. Les clients '
                  'voient toujours la version du ${legalVersionDate(d.version)}.'
            : 'Version du ${legalVersionDate(d.version)}, publiée le ${_when(d.publishedAt)}'
                  '${d.publishedBy != null ? ' par ${d.publishedBy}' : ''}.',
      ),
      const SizedBox(height: MmSpace.s3),
      MmTextField(key: const ValueKey('legal-title'), label: 'Titre', controller: _title, showLabelAbove: true),
      const SizedBox(height: MmSpace.s3),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (m, label) in const [
            ('h2', 'Intertitre'),
            ('bold', 'Gras'),
            ('ul', '• Liste'),
            ('ol', '1. Liste'),
          ])
            ActionChip(
              key: ValueKey('mark-$m'),
              label: Text(label),
              visualDensity: VisualDensity.compact,
              labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onPressed: () => _mark(m),
            ),
        ],
      ),
      const SizedBox(height: MmSpace.s2),
      TextField(
        key: const ValueKey('legal-body'),
        controller: _body,
        minLines: 16,
        maxLines: null,
        keyboardType: TextInputType.multiline,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 13.5, height: 1.5),
        decoration: InputDecoration(
          filled: true,
          fillColor: MmColors.surface,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      const SizedBox(height: MmSpace.s2),
      const MmSettingNote(
        '« ## » en début de ligne : intertitre. « - » ou « 1. » : liste (deux espaces devant pour une sous-liste). '
        '**mot** : gras. Tableau : lignes commençant par « | ».',
      ),
      if (d.draft != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _busy
                ? null
                : () async {
                    if (await _run(
                      () => ref.read(legalAdminRepositoryProvider).discardDraft(d.id),
                      'Brouillon abandonné.',
                    )) {
                      _reload();
                    }
                  },
            child: const Text('Abandonner le brouillon'),
          ),
        ),
    ],
  );

  Widget _history() => ListView(
    padding: const EdgeInsets.all(MmSizes.pageGutter),
    children: [
      for (final v in d.versions) ...[
        MmTile(
          padding: EdgeInsets.zero,
          children: [
            ListTile(
              title: Text(
                'Version du ${legalVersionDate(v.version)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                [
                  v.minor ? 'Correction mineure' : 'Nouvelle version',
                  _when(v.publishedAt),
                  ?v.publishedBy,
                  ?v.note,
                ].join(' · '),
              ),
              trailing: const Icon(Icons.visibility_outlined),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _VersionPage(versionId: v.id, docId: d.id),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: MmSpace.s2),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(
        title: Text(d.title, overflow: TextOverflow.ellipsis),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Rédiger'),
            Tab(text: 'Aperçu'),
            Tab(text: 'Historique'),
          ],
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          Row(
            children: [
              Expanded(
                child: MmButton(
                  key: const ValueKey('legal-save'),
                  label: _dirty ? 'Enregistrer' : 'Enregistré',
                  variant: MmButtonVariant.secondary,
                  onPressed: _busy || !_dirty ? null : _saveDraft,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: MmButton(
                  key: const ValueKey('legal-publish'),
                  label: 'Publier…',
                  loading: _busy,
                  onPressed: _busy || !_changed || _body.text.trim().isEmpty ? null : _publish,
                ),
              ),
            ],
          ),
        ],
      ),
      body: TabBarView(
        children: [
          _write(),
          LegalDocumentView(
            LegalDocument(id: d.id, title: _title.text, version: d.version, blocks: parseLegal(_body.text)),
          ),
          _history(),
        ],
      ),
    ),
  );
}

class _PublishSheet extends StatefulWidget {
  const _PublishSheet({required this.doc});

  final LegalDetail doc;

  @override
  State<_PublishSheet> createState() => _PublishSheetState();
}

class _PublishSheetState extends State<_PublishSheet> {
  bool _minor = false;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Widget _choice(bool minor, String title, String hint) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: InkWell(
      key: ValueKey(minor ? 'publish-minor' : 'publish-version'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _minor = minor),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: _minor == minor ? MmColors.iconTint : MmColors.surface,
          border: Border.all(color: _minor == minor ? MmColors.primary : MmColors.border, width: 1.5),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              _minor == minor ? Icons.radio_button_checked : Icons.radio_button_off,
              color: _minor == minor ? MmColors.primary : MmColors.inkMuted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                  MmSettingNote(hint),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final d = widget.doc;
    final now = DateTime.now();
    final today = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Publier « ${d.title} »',
              style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            _choice(
              false,
              'Nouvelle version ($today)',
              d.requiresAcceptance
                  ? 'Chaque client devra accepter ce texte à sa prochaine ouverture de l’application.'
                  : 'Aucune acceptation demandée aux clients pour ce texte.',
            ),
            _choice(
              true,
              'Correction mineure, sans nouvelle acceptation',
              'Faute de frappe, mise en forme, coordonnée : la version du ${legalVersionDate(d.version)} est gardée.',
            ),
            MmTextField(
              key: const ValueKey('publish-note'),
              label: 'Note pour l’historique (facultatif)',
              controller: _note,
              showLabelAbove: true,
            ),
            const SizedBox(height: 12),
            MmButton(
              key: const ValueKey('publish-confirm'),
              label: 'Publier',
              onPressed: () => Navigator.pop(context, (minor: _minor, note: _note.text)),
            ),
          ],
        ),
      ),
    );
  }
}

class _VersionPage extends ConsumerWidget {
  const _VersionPage({required this.versionId, required this.docId});

  final String versionId;
  final String docId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Version publiée')),
    body: FutureBuilder(
      future: ref.read(legalAdminRepositoryProvider).version(versionId),
      builder: (context, snap) => switch (snap) {
        AsyncSnapshot(:final data?) => LegalDocumentView(
          LegalDocument(id: docId, title: data.title, version: data.version, blocks: parseLegal(data.body)),
        ),
        AsyncSnapshot(:final error?) => Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.error, message: mmErrorMessage(error, 'Chargement impossible.')),
        ),
        _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      },
    ),
  );
}
