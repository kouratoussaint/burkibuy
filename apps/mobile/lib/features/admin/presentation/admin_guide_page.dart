import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/rules/app_guide.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_setting_row.dart';
import '../../../design_system/components/mm_tabs.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart' show mmErrorMessage;
import '../../../design_system/tokens.g.dart';
import '../../shops/presentation/options/option_parts.dart';
import '../data/rules_repository.dart';

/// Parties du guide, dans l'ordre d'affichage.
enum _Part {
  order('Comment se passe une commande', '4 étapes'),
  protection('Protection de l’acheteur', '3 garanties et un avertissement'),
  bubbles('Bulles sur l’accueil', 'Recherche, Articles, Panier, Compte');

  const _Part(this.label, this.hint);
  final String label;
  final String hint;

  GuidePart of(AppGuide g) => switch (this) {
    order => g.order,
    protection => g.protection,
    bubbles => g.bubbles,
  };
  AppGuide put(AppGuide g, GuidePart p) => switch (this) {
    order => g.copyWith(order: p),
    protection => g.copyWith(protection: p),
    bubbles => g.copyWith(bubbles: p),
  };
}

/// Console › Paramètres › Guide de démarrage (maquette DG-10) : le couper en tout ou en partie, changer ses textes, le
/// montrer de nouveau à tout le monde.
class AdminGuidePage extends ConsumerStatefulWidget {
  const AdminGuidePage({super.key});

  static const route = '/admin/parametres/guide';
  static const title = 'Guide de démarrage';

  @override
  ConsumerState<AdminGuidePage> createState() => _AdminGuidePageState();
}

class _AdminGuidePageState extends ConsumerState<AdminGuidePage> {
  AppGuide? _guide;
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await ref.read(rulesRepositoryProvider).save({'app.guide': _guide!.toJson()});
      ref
        ..invalidate(rulesSettingsProvider)
        ..invalidate(appGuideProvider);
      if (!mounted) return;
      MmToast.show(context, 'Guide enregistré.', kind: MmBannerKind.success);
      context.pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      MmToast.show(context, mmErrorMessage(e, 'Enregistrement impossible.'), kind: MmBannerKind.error);
    }
  }

  Future<void> _again() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Montrer de nouveau le guide ?'),
        content: const Text('Chaque personne le verra une fois, à sa prochaine ouverture de l’application.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Annuler')),
          FilledButton(
            key: const ValueKey('guide-again-go'),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Montrer'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final version = await ref.read(rulesRepositoryProvider).showGuideAgain();
      ref.invalidate(appGuideProvider);
      if (!mounted) return;
      setState(() => _guide = _guide?.copyWith(version: version));
      MmToast.show(context, 'Le guide sera montré à la prochaine ouverture.', kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Demande impossible.'), kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(_Part part) async {
    final r = await Navigator.of(context).push<GuidePart>(
      MaterialPageRoute(
        builder: (_) => _TextsPage(part: part, value: part.of(_guide!)),
      ),
    );
    if (r != null && mounted) setState(() => _guide = part.put(_guide!, r));
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider);
    final settings = ref.watch(rulesSettingsProvider);
    if (settings.value case final v? when _guide == null) _guide = AppGuide.fromJson(v['app.guide']);
    final g = _guide;
    final allowed = !perms.hasValue || perms.value!.contains('settings.manage');
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text(AdminGuidePage.title)),
      bottomNavigationBar: g == null || !allowed
          ? null
          : BottomAction(label: 'Enregistrer', loading: _busy, onPressed: _busy ? null : _save),
      body: !allowed
          ? ListView(
              padding: const EdgeInsets.all(MmSizes.pageGutter),
              children: const [
                MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Paramètres ».'),
              ],
            )
          : g == null
          ? OptionBody<Map<String, dynamic>>(
              value: settings,
              retry: () => ref.invalidate(rulesSettingsProvider),
              builder: (_) => const SizedBox.shrink(),
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                MmPanel(
                  children: [
                    SwitchRow(
                      key: const ValueKey('guide-on'),
                      divider: false,
                      label: 'Afficher le guide',
                      value: g.on,
                      onChanged: (v) => setState(() => _guide = g.copyWith(on: v)),
                    ),
                    for (final p in _Part.values)
                      DecoratedBox(
                        decoration: const BoxDecoration(
                          border: Border(top: BorderSide(color: MmColors.border)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                key: ValueKey('guide-edit-${p.name}'),
                                onTap: () => _edit(p),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(p.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                                            Text(
                                              p.hint,
                                              style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const Icon(Icons.chevron_right, size: 20, color: MmColors.inkMuted),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Semantics(
                              label: p.label,
                              child: Switch(
                                key: ValueKey('guide-${p.name}'),
                                activeTrackColor: MmColors.primary,
                                value: p.of(g).on,
                                onChanged: g.on
                                    ? (v) => setState(() => _guide = p.put(g, p.of(g).copyWith(on: v)))
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                MmPanel(
                  children: [
                    MmSettingRow(
                      label: 'Montrer de nouveau',
                      hint: 'À tout le monde, une fois',
                      child: OutlinedButton(
                        key: const ValueKey('guide-again'),
                        onPressed: _busy ? null : _again,
                        child: const Text('Montrer'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const MmSettingNote(
                  'Affiché une fois à la première ouverture. Chacun peut le passer, puis le revoir depuis Compte.',
                ),
              ],
            ),
    );
  }
}

/// Textes d'une partie du guide.
class _TextsPage extends StatefulWidget {
  const _TextsPage({required this.part, required this.value});

  final _Part part;
  final GuidePart value;

  @override
  State<_TextsPage> createState() => _TextsPageState();
}

class _TextsPageState extends State<_TextsPage> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.value.title);
  late final _items = [
    for (final i in widget.value.items)
      (title: TextEditingController(text: i.title), text: TextEditingController(text: i.text)),
  ];
  late final _warningTitle = TextEditingController(text: widget.value.warningTitle);
  late final _warning = TextEditingController(text: widget.value.warning);

  @override
  void dispose() {
    for (final c in [
      _title,
      _warningTitle,
      _warning,
      for (final i in _items) ...[i.title, i.text],
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _done() {
    if (!(_form.currentState?.validate() ?? false)) return;
    Navigator.pop(
      context,
      widget.value.copyWith(
        title: _title.text.trim(),
        items: [for (final i in _items) (title: i.title.text.trim(), text: i.text.text.trim())],
        warningTitle: _warningTitle.text.trim(),
        warning: _warning.text.trim(),
      ),
    );
  }

  Widget _field(String key, String label, TextEditingController c, int max, {bool long = false}) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      key: ValueKey(key),
      controller: c,
      maxLength: max,
      minLines: long ? 3 : 1,
      maxLines: long ? 5 : 1,
      decoration: InputDecoration(labelText: label),
      validator: (v) => v == null || v.trim().isEmpty ? 'À remplir' : null,
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MmColors.surfaceMuted,
    appBar: AppBar(title: Text(widget.part.label)),
    bottomNavigationBar: BottomAction(label: 'Valider les textes', onPressed: _done),
    body: Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (widget.part != _Part.bubbles)
              MmPanel(children: [_field('guide-title', 'Titre de la page', _title, 50)]),
            for (final (n, i) in _items.indexed)
              MmPanel(
                title: switch (widget.part) {
                  _Part.order => 'Étape ${n + 1}',
                  _Part.protection => 'Garantie ${n + 1}',
                  _Part.bubbles => const ['Recherche', 'Bouton Articles', 'Panier', 'Compte'][n],
                },
                children: [
                  _field('guide-item-$n-title', 'Titre', i.title, 40),
                  _field('guide-item-$n-text', 'Texte', i.text, 140, long: true),
                ],
              ),
            if (widget.part == _Part.protection) ...[
              MmPanel(
                title: 'Avertissement',
                children: [
                  _field('guide-warning-title', 'Titre', _warningTitle, 50),
                  _field('guide-warning-text', 'Texte', _warning, 200, long: true),
                ],
              ),
              const MmSettingNote('« {jours} » est remplacé par votre délai de retour, par exemple « 7 jours ».'),
            ],
          ],
        ),
      ),
    ),
  );
}
