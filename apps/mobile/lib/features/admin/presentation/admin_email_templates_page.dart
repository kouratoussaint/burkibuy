import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_logo.dart';
import '../../../design_system/components/mm_rich_text.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../data/admin_email_repository.dart';

/// Champ dont les balises {{famille.champ}} sont surlignées (ME2, comme la console Web).
class TagHighlightController extends TextEditingController {
  TagHighlightController({super.text});

  static final _tag = RegExp(r'\{\{[^{}\n]*\}\}');

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in _tag.allMatches(text)) {
      if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
      spans.add(
        TextSpan(
          text: m.group(0),
          style: const TextStyle(backgroundColor: MmColors.iconTint, color: MmColors.discount),
        ),
      );
      at = m.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return TextSpan(style: style, children: spans);
  }

  /// Insère le texte au curseur (ou remplace la sélection).
  void insert(String s) {
    final sel = selection.isValid ? selection : TextSelection.collapsed(offset: text.length);
    value = TextEditingValue(
      text: sel.textBefore(text) + s + sel.textAfter(text),
      selection: TextSelection.collapsed(offset: sel.start + s.length),
    );
  }
}

/// Liste des modèles d'e-mails et pied de page commun (Paramètres › E-mails à l'administrateur › Modèles).
class AdminEmailTemplatesPage extends ConsumerWidget {
  const AdminEmailTemplatesPage({super.key, this.kind = EmailKind.admin});

  static const route = '/admin/emails/modeles';
  static const clientRoute = '/admin/emails-clients/modeles';

  /// Modèles de l'équipe (ME2) ou des clients (D96).
  final EmailKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: Text(kind == EmailKind.admin ? 'Modèles des e-mails' : 'Modèles des e-mails clients')),
      body: switch (ref.watch(kind.templates)) {
        AsyncData(:final value) => _TemplateList(data: value, kind: kind),
        AsyncError(:final error) => Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.error, message: error.toString()),
        ),
        _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      },
    );
  }
}

class _TemplateList extends ConsumerStatefulWidget {
  const _TemplateList({required this.data, required this.kind});

  final EmailTemplates data;
  final EmailKind kind;

  @override
  ConsumerState<_TemplateList> createState() => _TemplateListState();
}

class _TemplateListState extends ConsumerState<_TemplateList> {
  late final _footer = TagHighlightController(text: widget.data.footer);
  bool _saving = false;

  @override
  void dispose() {
    _footer.dispose();
    super.dispose();
  }

  Future<void> _saveFooter() async {
    setState(() => _saving = true);
    try {
      await ref.read(widget.kind.repository).saveFooter(_footer.text);
      ref.invalidate(widget.kind.templates);
      if (mounted) MmToast.show(context, 'Pied de page enregistré.', kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, e.toString(), kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.inkMuted);
    final t = widget.data.templates;
    final groups = {for (final e in t) e.group}.toList();
    final shopTags = {
      for (final e in t)
        for (final g in e.tags.where((g) => g.family == 'boutique')) g.tag: g,
    }.values.toList();
    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        for (final g in groups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
            child: Text(g.toUpperCase(), style: muted?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.6)),
          ),
          MmTile(
            padding: EdgeInsets.zero,
            children: [
              for (final e in t.where((e) => e.group == g))
                ListTile(
                  key: ValueKey('tpl-${e.event}'),
                  title: Text(e.label),
                  trailing: Text(
                    !e.enabled
                        ? 'Coupé'
                        : e.modified
                        ? 'Modifié'
                        : 'Par défaut',
                    style: muted?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: e.modified && e.enabled ? MmColors.discount : MmColors.inkMuted,
                    ),
                  ),
                  onTap: () => context.push(widget.kind.pathFor(e.event)),
                ),
            ],
          ),
        ],
        const SizedBox(height: MmSpace.s4),
        MmTile(
          title: widget.kind.footerTitle,
          icon: Icons.notes_outlined,
          children: [
            TextField(
              key: const ValueKey('tpl-footer'),
              controller: _footer,
              minLines: 2,
              maxLines: 4,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'Pied de page'),
            ),
            _TagChips(tags: shopTags, values: const {}, onPick: _footer.insert),
            const SizedBox(height: MmSpace.s2),
            MmButton(
              label: 'Enregistrer le pied de page',
              variant: MmButtonVariant.secondary,
              loading: _saving,
              onPressed: _saving ? null : _saveFooter,
            ),
            if (widget.kind == EmailKind.client) ...[
              const SizedBox(height: MmSpace.s2),
              Text(
                'Ajouté automatiquement dessous : « Vous recevez cet e-mail parce que… » et, pour les promotions, '
                'le lien « Ne plus recevoir ces e-mails ».',
                style: muted,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Puces « Insérer une information » : familles puis informations (avec la valeur de l'exemple).
class _TagChips extends StatefulWidget {
  const _TagChips({required this.tags, required this.values, required this.onPick});

  final List<EmailTag> tags;
  final Map<String, String> values;
  final void Function(String tag) onPick;

  @override
  State<_TagChips> createState() => _TagChipsState();
}

class _TagChipsState extends State<_TagChips> {
  String? _family;

  @override
  Widget build(BuildContext context) {
    final families = [
      for (final f in emailTagFamilies.keys)
        if (widget.tags.any((t) => t.family == f)) f,
    ];
    if (families.isEmpty) return const SizedBox.shrink();
    final current = families.contains(_family) ? _family! : families.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        const Text('Insérer une information', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        if (families.length > 1)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in families)
                ChoiceChip(
                  key: ValueKey('tag-family-$f'),
                  label: Text(emailTagFamilies[f]!),
                  selected: f == current,
                  selectedColor: MmColors.ink,
                  labelStyle: TextStyle(color: f == current ? Colors.white : MmColors.ink),
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _family = f),
                ),
            ],
          ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final t in widget.tags.where((t) => t.family == current))
              ActionChip(
                key: ValueKey('tag-${t.tag}'),
                backgroundColor: MmColors.iconTint,
                side: BorderSide.none,
                tooltip: '{{${t.tag}}}',
                label: Text(t.label),
                onPressed: () => widget.onPick('{{${t.tag}}}'),
              ),
          ],
        ),
      ],
    );
  }
}

/// Modification d'un modèle : objet, texte, bouton, insertion des informations, aperçu dessous.
class AdminEmailTemplatePage extends ConsumerWidget {
  const AdminEmailTemplatePage({super.key, required this.event, this.kind = EmailKind.admin});

  static const route = '/admin/emails/modeles/:event';
  static const clientRoute = '/admin/emails-clients/modeles/:event';
  static String pathFor(String event) => EmailKind.admin.pathFor(event);

  final String event;
  final EmailKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(kind.templates);
    final template = data.value?.templates.where((t) => t.event == event).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(template?.label ?? 'Modèle d’e-mail')),
      body: switch (data) {
        AsyncData() when template != null => _TemplateEditor(
          key: ValueKey(template.event),
          template: template,
          kind: kind,
        ),
        AsyncError(:final error) => Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.error, message: error.toString()),
        ),
        AsyncData() => const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.error, message: 'Modèle introuvable.'),
        ),
        _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
      },
    );
  }
}

class _TemplateEditor extends ConsumerStatefulWidget {
  const _TemplateEditor({super.key, required this.template, required this.kind});

  final EmailTemplate template;
  final EmailKind kind;

  @override
  ConsumerState<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends ConsumerState<_TemplateEditor> {
  late final _subject = TagHighlightController(text: widget.template.subject);
  late final _body = TagHighlightController(text: widget.template.body);
  final _subjectFocus = FocusNode();
  late bool _showButton = widget.template.showButton;
  bool _toSubject = false;
  bool _busy = false;
  String? _error;
  EmailPreview? _preview;
  Timer? _debounce;

  bool get _dirty =>
      _subject.text != widget.template.subject ||
      _body.text != widget.template.body ||
      _showButton != widget.template.showButton;

  @override
  void initState() {
    super.initState();
    _subjectFocus.addListener(() {
      if (_subjectFocus.hasFocus) _toSubject = true;
    });
    _subject.addListener(_changed);
    _body.addListener(_changed);
    _refreshPreview();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _subject.dispose();
    _body.dispose();
    _subjectFocus.dispose();
    super.dispose();
  }

  void _changed() {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _refreshPreview);
  }

  Future<void> _refreshPreview() async {
    try {
      final p = await ref.read(widget.kind.repository).preview(widget.template.event, _subject.text, _body.text);
      if (mounted) setState(() => _preview = p);
    } catch (_) {
      // L'aperçu garde sa dernière version.
    }
  }

  Future<void> _run(Future<void> Function() op, String done) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await op();
      if (mounted) MmToast.show(context, done, kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() => _run(() async {
    await ref.read(widget.kind.repository).save(widget.template.event, _subject.text, _body.text, _showButton);
    ref.invalidate(widget.kind.templates);
  }, 'Modèle enregistré : les prochains e-mails l’utilisent.');

  Future<void> _reset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Revenir au texte d’origine ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Revenir')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      await ref.read(widget.kind.repository).reset(widget.template.event);
      ref.invalidate(widget.kind.templates);
    }, 'Texte d’origine rétabli.');
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.template;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.inkMuted);
    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        MmTile(
          children: [
            if (widget.kind == EmailKind.client)
              SwitchListTile(
                key: const ValueKey('tpl-enabled'),
                contentPadding: EdgeInsets.zero,
                title: const Text('E-mail envoyé aux clients'),
                value: t.enabled,
                activeThumbColor: Colors.white,
                activeTrackColor: MmColors.success,
                onChanged: _busy
                    ? null
                    : (v) => _run(() async {
                        await ref.read(widget.kind.repository).setEnabled(t.event, v);
                        ref.invalidate(widget.kind.templates);
                      }, v ? 'E-mail activé : il part aux clients.' : 'E-mail coupé : il ne part plus aux clients.'),
              ),
            TextField(
              key: const ValueKey('tpl-subject'),
              controller: _subject,
              focusNode: _subjectFocus,
              maxLength: 150,
              decoration: const InputDecoration(labelText: 'Objet'),
            ),
            Focus(
              onFocusChange: (has) {
                if (has) _toSubject = false;
              },
              child: MmRichTextField(controller: _body, label: 'Texte', maxLength: 5000, minLines: 8),
            ),
            const SizedBox(height: MmSpace.s2),
            _TagChips(
              tags: t.tags,
              values: _preview?.values ?? const {},
              onPick: (tag) => (_toSubject ? _subject : _body).insert(tag),
            ),
            SwitchListTile(
              key: const ValueKey('tpl-button'),
              contentPadding: EdgeInsets.zero,
              title: Text('Bouton « ${widget.kind.button} »'),
              value: _showButton,
              activeThumbColor: Colors.white,
              activeTrackColor: MmColors.success,
              onChanged: (v) => setState(() => _showButton = v),
            ),
            Text(widget.kind.hint, style: muted),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: MmSpace.s3),
          MmBanner(kind: MmBannerKind.error, message: _error!),
        ],
        const SizedBox(height: MmSpace.s3),
        MmButton(
          key: const ValueKey('tpl-save'),
          label: 'Enregistrer le modèle',
          icon: Icons.check,
          loading: _busy,
          onPressed: _busy || !_dirty ? null : _save,
        ),
        const SizedBox(height: MmSpace.s2),
        MmButton(
          key: const ValueKey('tpl-test'),
          label: 'Envoyer ce modèle en test',
          icon: Icons.mail_outline,
          variant: MmButtonVariant.secondary,
          onPressed: _busy || _dirty
              ? null
              : () => _run(() => ref.read(widget.kind.repository).test(t.event), 'E-mail de test mis en file.'),
        ),
        if (t.modified)
          TextButton(
            key: const ValueKey('tpl-reset'),
            onPressed: _busy ? null : _reset,
            child: const Text('Revenir au texte d’origine'),
          ),
        const SizedBox(height: MmSpace.s4),
        Row(
          children: [
            const Icon(Icons.visibility_outlined, size: 18),
            const SizedBox(width: 8),
            Text('Aperçu', style: Theme.of(context).textTheme.titleSmall),
            const Spacer(),
            if (_preview?.values['commande.numero'] case final n?) Text('avec la commande $n', style: muted),
          ],
        ),
        const SizedBox(height: MmSpace.s2),
        if (_preview case final p?) EmailPreviewCard(preview: p, showButton: _showButton, button: widget.kind.button),
      ],
    );
  }
}

/// Aperçu de l'e-mail (maquette ME-M-Email) : logo officiel, titre, texte, articles, bouton, pied de page.
class EmailPreviewCard extends StatelessWidget {
  const EmailPreviewCard({
    super.key,
    required this.preview,
    required this.showButton,
    this.button = 'Ouvrir dans la console',
  });

  final EmailPreview preview;
  final bool showButton;
  final String button;

  @override
  Widget build(BuildContext context) {
    final shop = preview.values['boutique.nom'] ?? 'MON MOOD.';
    final subject = unmarkEmail(preview.subject);
    final title = subject.startsWith('$shop · ') ? subject.substring(shop.length + 3) : subject;
    const text = TextStyle(fontSize: 14, height: 1.5, color: MmColors.ink);
    final parts = unmarkEmail(preview.body).split(RegExp(r'^\s*\[\[articles\]\]\s*$', multiLine: true));
    return Container(
      key: const ValueKey('tpl-preview'),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: MmColors.surfaceMuted, borderRadius: BorderRadius.circular(14)),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: MmColors.primary, width: 3)),
              ),
              child: const Row(
                children: [
                  MmLogo(height: 44),
                  SizedBox(width: 12),
                  Text(
                    'MON MOOD.',
                    style: TextStyle(fontWeight: FontWeight.w700, color: MmColors.inkMuted),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.35)),
                  for (final (i, part) in parts.indexed) ...[
                    if (i > 0 && preview.articles.isNotEmpty) _Articles(articles: preview.articles),
                    if (part.trim().isNotEmpty) MmRichText(part.trim(), style: text),
                  ],
                  if (showButton)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(999)),
                      child: Text(
                        button,
                        style: const TextStyle(fontWeight: FontWeight.w700, color: MmColors.onPrimary),
                      ),
                    ),
                ],
              ),
            ),
            if (preview.footer.trim().isNotEmpty || preview.notice != null)
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: MmColors.border)),
                ),
                child: Text(
                  [
                    if (preview.footer.trim().isNotEmpty) unmarkEmail(preview.footer.trim()),
                    ?preview.notice,
                    if (preview.unsubscribe) 'Ne plus recevoir ces e-mails',
                  ].join('\n'),
                  style: const TextStyle(fontSize: 12, color: MmColors.inkMuted, height: 1.5),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Articles extends StatelessWidget {
  const _Articles({required this.articles});

  final List<EmailArticle> articles;

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(fontSize: 12, color: MmColors.inkMuted);
    const cell = TextStyle(fontSize: 13, color: MmColors.ink);
    Widget row(Widget a, Widget q, Widget p) => Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: MmColors.border)),
      ),
      child: Row(
        children: [
          Expanded(child: a),
          SizedBox(width: 40, child: Center(child: q)),
          SizedBox(
            width: 96,
            child: Align(alignment: Alignment.centerRight, child: p),
          ),
        ],
      ),
    );
    return Column(
      children: [
        row(const Text('Article', style: head), const Text('Qté', style: head), const Text('Prix', style: head)),
        for (final a in articles)
          row(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.article, style: cell),
                if (a.variante case final v?) Text(v, style: head.copyWith(fontSize: 11)),
              ],
            ),
            Text('${a.quantite}', style: cell),
            Text(a.prix, style: cell),
          ),
      ],
    );
  }
}
