import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_v2.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import 'announcements_tile.dart';
import '../data/notifications_repository.dart';
import 'notifications_page.dart';

final notificationTemplatesProvider = FutureProvider.autoDispose<List<NotificationTemplate>>(
  (ref) => ref.watch(notificationsRepositoryProvider).templates(),
);
final notificationChannelsProvider = FutureProvider.autoDispose<Map<String, bool>>(
  (ref) => ref.watch(notificationsRepositoryProvider).channels(),
);

/// Ce qu'il manque à chaque canal pour être réellement envoyé (M10).
const _channelProviders = <String, String>{
  'push': 'Projet Firebase à fournir (T5)',
  'whatsapp': 'Fournisseur WhatsApp Business à choisir',
  'sms': 'Fournisseur SMS à choisir',
  'email': 'Clé d’envoi Brevo à fournir',
};

/// Administration des notifications (lot 6.6) : canaux et modèles de messages.
class AdminNotificationsPage extends ConsumerStatefulWidget {
  const AdminNotificationsPage({super.key});

  static const route = '/admin/notifications';

  @override
  ConsumerState<AdminNotificationsPage> createState() => _AdminNotificationsPageState();
}

class _AdminNotificationsPageState extends ConsumerState<AdminNotificationsPage> {
  bool _busy = false;

  Future<void> _setChannel(Map<String, bool> current, String channel, bool on) async {
    setState(() => _busy = true);
    try {
      await ref.read(notificationsRepositoryProvider).setChannels({...current, channel: on});
      ref.invalidate(notificationChannelsProvider);
    } on CatalogFailure catch (e) {
      if (mounted) MmToast.show(context, e.message, kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('notifications.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Notifications')),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(
            kind: MmBannerKind.info,
            message: 'Cette page demande la permission « Gérer les modèles et canaux de notification ».',
          ),
        ),
      );
    }
    final channels = ref.watch(notificationChannelsProvider).value;
    final templates = ref.watch(notificationTemplatesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications et annonces')),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          const AnnouncementsTile(),
          const SizedBox(height: MmSpace.s3),
          MmTile(
            title: 'Canaux',
            icon: Icons.campaign_outlined,
            children: [
              Text('Notifications dans l’application : toujours actives.', style: text.bodyMedium),
              const SizedBox(height: MmSpace.s2),
              for (final e in notificationChannels.entries)
                SwitchListTile(
                  key: ValueKey('channel-${e.key}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(e.value),
                  subtitle: Text(_channelProviders[e.key]!),
                  value: channels?[e.key] ?? false,
                  onChanged: channels == null || _busy ? null : (v) => _setChannel(channels, e.key, v),
                ),
              Text(
                'Un canal activé met les messages en file d’envoi ; ils partent dès que son fournisseur est branché.',
                style: muted,
              ),
            ],
          ),
          const SizedBox(height: MmSpace.s4),
          Text('Modèles de messages', style: text.titleMedium),
          Text('Variables : {{numero}} (numéro de commande), {{total}} (montant, équipe).', style: muted),
          const SizedBox(height: MmSpace.s2),
          switch (templates) {
            AsyncError(:final error) => MmBanner(
              kind: MmBannerKind.error,
              message: error is CatalogFailure ? error.message : 'Chargement impossible.',
            ),
            AsyncData(:final value) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final audience in const ['client', 'team']) ...[
                  MmTile(
                    title: audience == 'client' ? 'Clients' : 'Équipe',
                    icon: audience == 'client' ? Icons.person_outline : Icons.groups_outlined,
                    children: [
                      for (final t in value.where((t) => t.audience == audience))
                        ListTile(
                          key: ValueKey('template-${t.code}'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(t.title, style: t.active ? null : const TextStyle(color: MmColors.disabled)),
                          subtitle: Text('${t.description}${t.active ? '' : ' · désactivé'}'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () async {
                            final saved = await showModalBottomSheet<bool>(
                              context: context,
                              isScrollControlled: true,
                              showDragHandle: true,
                              backgroundColor: MmColors.tile,
                              builder: (_) => _TemplateSheet(template: t),
                            );
                            if (saved ?? false) {
                              ref.invalidate(notificationTemplatesProvider);
                              if (context.mounted) {
                                MmToast.show(context, 'Modèle enregistré.', kind: MmBannerKind.success);
                              }
                            }
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: MmSpace.s3),
                ],
              ],
            ),
            _ => const MmListSkeleton(),
          },
        ],
      ),
    );
  }
}

class _TemplateSheet extends ConsumerStatefulWidget {
  const _TemplateSheet({required this.template});

  final NotificationTemplate template;

  @override
  ConsumerState<_TemplateSheet> createState() => _TemplateSheetState();
}

class _TemplateSheetState extends ConsumerState<_TemplateSheet> {
  late final _title = TextEditingController(text: widget.template.title);
  late final _body = TextEditingController(text: widget.template.body);
  late final _push = TextEditingController(text: widget.template.pushBody);
  late bool _active = widget.template.active;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _push.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final title = _title.text.trim(), body = _body.text.trim(), push = _push.text.trim();
    if (title.isEmpty || body.isEmpty || push.isEmpty) {
      setState(() => _error = 'Titre, message et texte de l’écran verrouillé sont obligatoires.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(notificationsRepositoryProvider)
          .updateTemplate(widget.template.code, title: title, body: body, pushBody: push, active: _active);
      if (mounted) Navigator.pop(context, true);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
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
          children: [
            Text(widget.template.description, style: text.titleLarge),
            const SizedBox(height: MmSpace.s3),
            if (_error != null) ...[
              MmBanner(kind: MmBannerKind.error, message: _error!),
              const SizedBox(height: MmSpace.s3),
            ],
            MmTextField(label: 'Titre', controller: _title, showLabelAbove: true),
            const SizedBox(height: MmSpace.s3),
            MmTextField(label: 'Message', controller: _body, maxLines: 3, showLabelAbove: true),
            const SizedBox(height: MmSpace.s3),
            MmTextField(label: 'Texte de l’écran verrouillé (push)', controller: _push, showLabelAbove: true),
            Text(
              'Sans donnée personnelle : il peut s’afficher sur un téléphone verrouillé.',
              style: text.bodySmall?.copyWith(color: MmColors.inkMuted),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Modèle actif'),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
            MmButton(label: 'Enregistrer', loading: _saving, onPressed: _saving ? null : _save),
          ],
        ),
      ),
    );
  }
}
