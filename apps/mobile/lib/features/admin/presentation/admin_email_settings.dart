import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../data/admin_email_repository.dart';
import 'admin_email_templates_page.dart';
import '../../../design_system/components/mm_v2.dart';

/// Paramètres › E-mails à l'administrateur : adresses, expéditeur Brevo, actions à recevoir, test.
class AdminEmailSettingsView extends ConsumerWidget {
  const AdminEmailSettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(adminEmailProvider)) {
    AsyncData(:final value) => _EmailForm(initial: value),
    AsyncError(:final error) => Padding(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      child: MmBanner(kind: MmBannerKind.error, message: mmErrorMessage(error, 'Chargement impossible.')),
    ),
    _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
  };
}

class _EmailForm extends ConsumerStatefulWidget {
  const _EmailForm({required this.initial});

  final AdminEmailSettings initial;

  @override
  ConsumerState<_EmailForm> createState() => _EmailFormState();
}

class _EmailFormState extends ConsumerState<_EmailForm> {
  late final _recipients = TextEditingController(text: widget.initial.recipients.join('\n'));
  late final _sender = TextEditingController(text: widget.initial.sender ?? '');
  late final _events = {for (final e in widget.initial.events) e.code: e.enabled};
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _recipients.dispose();
    _sender.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(adminEmailRepositoryProvider)
          .save(recipients: parseRecipients(_recipients.text), sender: _sender.text, events: _events);
      ref.invalidate(adminEmailProvider);
      if (mounted) MmToast.show(context, 'Réglages des e-mails enregistrés.', kind: MmBannerKind.success);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _test() async {
    try {
      await ref.read(adminEmailRepositoryProvider).test();
      if (mounted) MmToast.show(context, 'E-mail de test mis en file.', kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, e.toString(), kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.initial;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.inkMuted);
    final groups = {for (final e in s.events) e.group}.toList();
    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        if (!s.configured) ...[
          const MmBanner(
            kind: MmBannerKind.info,
            message:
                'Envoi pas encore activé : la clé API Brevo doit être ajoutée au secret GitHub « BREVO_API_KEY ». '
                'Les réglages peuvent être faits dès maintenant.',
          ),
          const SizedBox(height: MmSpace.s3),
        ],
        MmTile(
          title: 'Adresses',
          icon: Icons.alternate_email,
          children: [
            TextField(
              key: const ValueKey('mail-recipients'),
              controller: _recipients,
              minLines: 2,
              maxLines: 5,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Destinataires (une adresse par ligne)'),
            ),
            const SizedBox(height: MmSpace.s2),
            TextField(
              key: const ValueKey('mail-sender'),
              controller: _sender,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Adresse d’expédition (validée dans Brevo)'),
            ),
            const SizedBox(height: MmSpace.s2),
            Text(
              '${s.sent7d} envoyé${s.sent7d > 1 ? 's' : ''} sur 7 jours · ${s.pending} en attente'
              '${s.failed7d > 0 ? ' · ${s.failed7d} en échec' : ''}',
              style: muted,
            ),
            if (s.lastError != null) Text('Dernière erreur : ${s.lastError}', style: muted),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: _test, child: const Text('Envoyer un e-mail de test')),
            ),
          ],
        ),
        const SizedBox(height: MmSpace.s3),
        MmTile(
          title: 'Modèles des e-mails',
          icon: Icons.edit_note,
          children: [
            Text(
              'Objet, texte avec les informations du client, de la commande et de la boutique, pied de page.',
              style: muted,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('mail-templates'),
                onPressed: () => context.push(AdminEmailTemplatesPage.route),
                child: const Text('Modifier les modèles'),
              ),
            ),
          ],
        ),
        const SizedBox(height: MmSpace.s3),
        MmTile(
          title: 'Actions à recevoir',
          icon: Icons.mark_email_unread_outlined,
          children: [
            for (final g in groups) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(g, style: muted?.copyWith(fontWeight: FontWeight.w700)),
              ),
              for (final e in s.events.where((e) => e.group == g))
                CheckboxListTile(
                  key: ValueKey('mail-event-${e.code}'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(e.label),
                  value: _events[e.code] ?? true,
                  onChanged: (v) => setState(() => _events[e.code] = v ?? true),
                ),
            ],
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: MmSpace.s3),
          MmBanner(kind: MmBannerKind.error, message: _error!),
        ],
        const SizedBox(height: MmSpace.s3),
        MmButton(
          key: const ValueKey('mail-save'),
          label: 'Enregistrer les e-mails',
          loading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}
