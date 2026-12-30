import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tabs.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/domain/catalog_helpers.dart';
import '../../catalog/presentation/admin/catalog_admin_providers.dart';
import '../data/announcements_repository.dart';

/// Modèles (mêmes textes que la console Web) : un texte de départ à adapter, et la page qui va avec.
const _models = [
  (
    label: 'Promo',
    icon: Icons.sell_outlined,
    title: 'Promo sur BurkiBuy',
    message: 'Des articles à prix réduit vous attendent, jusqu’à épuisement du stock.',
    target: 'promo',
  ),
  (
    label: 'Fêtes',
    icon: Icons.auto_awesome_outlined,
    title: 'Bonnes fêtes avec BurkiBuy',
    message: 'Toute l’équipe vous souhaite de belles fêtes. Trouvez vos cadeaux dans nos boutiques.',
    target: 'home',
  ),
  (
    label: 'Nouveautés',
    icon: Icons.inventory_2_outlined,
    title: 'Nouveautés sur BurkiBuy',
    message: 'De nouveaux articles viennent d’arriver. Découvrez-les.',
    target: 'new',
  ),
  (
    label: 'Livraison',
    icon: Icons.local_shipping_outlined,
    title: 'Livraison à Ouagadougou',
    message: 'Commandez aujourd’hui, vous êtes livré rapidement.',
    target: 'home',
  ),
];

/// Notifications › Annonces aux clients (lot C5 ; modèles, page ouverte et envoi programmé : lot 3).
class AnnouncementsTile extends ConsumerStatefulWidget {
  const AnnouncementsTile({super.key});

  @override
  ConsumerState<AnnouncementsTile> createState() => _AnnouncementsTileState();
}

class _AnnouncementsTileState extends ConsumerState<AnnouncementsTile> {
  final _title = TextEditingController();
  final _message = TextEditingController();
  String _audience = 'all';
  String? _product;
  String _target = 'home';

  /// Date d'envoi choisie ; vide : maintenant.
  DateTime? _at;
  bool _allSent = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  bool get _needsProduct => _audience == 'favorites' || _target == 'product';

  Future<void> _pickAt() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 90)),
      initialDate: _at ?? now.add(const Duration(days: 1)),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: _at == null ? const TimeOfDay(hour: 9, minute: 0) : TimeOfDay.fromDateTime(_at!),
    );
    if (t != null && mounted) setState(() => _at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Future<bool> _ask(String title, String text, String confirm) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Retour')),
            FilledButton(
              key: const ValueKey('ann-confirm'),
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(confirm),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _cancel(AnnouncementItem a) async {
    if (!await _ask('Annuler cette annonce ?', '« ${a.title} » ne sera pas envoyée.', 'Annuler l’annonce')) return;
    try {
      await ref.read(announcementsRepositoryProvider).cancel(a.id);
      if (mounted) MmToast.show(context, 'Annonce annulée.', kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Annulation impossible.'), kind: MmBannerKind.error);
    }
    ref.invalidate(announcementsProvider);
  }

  Future<void> _send() async {
    final at = _at;
    final audience = announcementAudiences[_audience]!.toLowerCase();
    if (!await _ask(
      at == null ? 'Envoyer cette annonce ?' : 'Programmer cette annonce ?',
      '« ${_title.text.trim()} », $audience'
      '${at == null ? '. Une fois envoyée, elle ne peut plus être reprise.' : ', le ${mmDateTime(at)}. Vous pourrez l’annuler avant l’envoi.'}',
      at == null ? 'Envoyer' : 'Programmer',
    )) {
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final n = await ref
          .read(announcementsRepositoryProvider)
          .send(
            title: _title.text,
            message: _message.text,
            audience: _audience,
            productId: _needsProduct ? _product : null,
            target: _target,
            at: at,
          );
      _title.clear();
      _message.clear();
      _at = null;
      ref
        ..invalidate(announcementsProvider)
        ..invalidate(announcementPreviewProvider);
      if (mounted) {
        MmToast.show(
          context,
          at == null
              ? 'Annonce envoyée à $n client${n > 1 ? 's' : ''}.'
              : 'Annonce programmée pour le ${mmDateTime(at)}.',
          kind: MmBannerKind.success,
        );
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.inkMuted);
    final needsProduct = _needsProduct;
    final favorites = _audience == 'favorites';
    final preview = favorites && _product == null
        ? null
        : ref.watch(announcementPreviewProvider((audience: _audience, productId: favorites ? _product : null))).value;
    final products = needsProduct
        ? (ref
                  .watch(
                    adminProductsProvider((
                      search: '',
                      status: PublicationStatus.published,
                      sort: 'name',
                      platform: true,
                    )),
                  )
                  .value ??
              const <ProductSummary>[])
        : const <ProductSummary>[];
    final history = ref.watch(announcementsProvider).value ?? const [];
    // Une annonce programmée peut tomber une autre semaine : le serveur vérifie la limite à sa date.
    final full = _at == null && preview != null && preview.sentThisWeek >= preview.weeklyMax;
    final ready =
        _title.text.trim().length >= 3 &&
        _message.text.trim().length >= 5 &&
        (!needsProduct || _product != null) &&
        !full &&
        !_sending;
    return MmTile(
      title: 'Annonces aux clients',
      icon: Icons.campaign_outlined,
      children: [
        Text('Notification « Promotions » : les clients qui les ont coupées ne la reçoivent pas.', style: muted),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final m in _models)
              ActionChip(
                avatar: Icon(m.icon, size: 18, color: MmColors.primary),
                label: Text(m.label),
                onPressed: () => setState(() {
                  _title.text = m.title;
                  _message.text = m.message;
                  _target = m.target;
                }),
              ),
          ],
        ),
        const SizedBox(height: MmSpace.s2),
        TextField(
          key: const ValueKey('ann-title'),
          controller: _title,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'Titre'),
          onChanged: (_) => setState(() {}),
        ),
        TextField(
          key: const ValueKey('ann-message'),
          controller: _message,
          maxLength: 300,
          minLines: 5,
          maxLines: 8,
          decoration: const InputDecoration(labelText: 'Message'),
          onChanged: (_) => setState(() {}),
        ),
        DropdownButtonFormField<String>(
          initialValue: _audience,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Pour qui ?'),
          items: [for (final e in announcementAudiences.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _audience = v ?? 'all'),
        ),
        const SizedBox(height: MmSpace.s2),
        DropdownButtonFormField<String>(
          key: ValueKey('ann-target-$_target'),
          initialValue: _target,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Ouvre'),
          items: [for (final e in announcementTargets.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _target = v ?? 'home'),
        ),
        if (needsProduct) ...[
          const SizedBox(height: MmSpace.s2),
          DropdownButtonFormField<String>(
            initialValue: _product,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Article'),
            items: [for (final p in products) DropdownMenuItem(value: p.id, child: Text(p.name))],
            onChanged: (v) => setState(() => _product = v),
          ),
        ],
        ListTile(
          key: const ValueKey('ann-when'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.schedule_rounded, color: MmColors.primary),
          title: Text(_at == null ? 'Envoyée maintenant' : 'Le ${mmDateTime(_at!)}'),
          subtitle: Text(_at == null ? 'Toucher pour choisir une date' : 'À dix minutes près', style: muted),
          trailing: _at == null
              ? null
              : IconButton(
                  tooltip: 'Envoyer maintenant',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _at = null),
                ),
          onTap: _pickAt,
        ),
        if (preview != null) ...[
          const SizedBox(height: MmSpace.s2),
          Text(
            '${preview.recipients} ${preview.recipients > 1 ? 'personnes peuvent' : 'personne peut'} la recevoir. '
            '${preview.sentThisWeek} annonce${preview.sentThisWeek > 1 ? 's' : ''} sur ${preview.weeklyMax} '
            'ces 7 derniers jours${full ? ' : limite atteinte, réglable dans Paramètres.' : '.'}',
            key: const ValueKey('ann-preview'),
            style: muted,
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: MmSpace.s2),
          MmBanner(kind: MmBannerKind.error, message: _error!),
        ],
        const SizedBox(height: MmSpace.s3),
        MmButton(
          key: const ValueKey('ann-send'),
          label: _at == null ? 'Envoyer l’annonce' : 'Programmer l’annonce',
          loading: _sending,
          onPressed: ready ? _send : null,
        ),
        if (history.isNotEmpty) ...[
          const SizedBox(height: MmSpace.s3),
          const Text('Dernières annonces', style: TextStyle(fontWeight: FontWeight.w700)),
          for (final a in _allSent ? history : history.take(3))
            MmPanelRow(
              leading: const MmToneIcon(Icons.notifications_none_rounded, tone: MmTone.note),
              title: Text(a.title),
              subtitle:
                  '${mmDateTime(a.sentAt)}, ${announcementAudiences[a.audience]!.toLowerCase()}'
                  '${a.product == null ? '' : ', ${a.product}'}'
                  '${a.scheduled ? '' : '\n${a.read} lue${a.read > 1 ? 's' : ''} sur ${a.received}'}',
              pill: a.scheduled ? const MmStatusPill(label: 'Programmée', kind: MmPillKind.warn) : null,
              trailing: a.scheduled
                  ? IconButton(
                      key: ValueKey('ann-cancel-${a.id}'),
                      tooltip: 'Annuler l’annonce ${a.title}',
                      icon: const Icon(Icons.delete_outline, color: MmColors.error),
                      onPressed: () => _cancel(a),
                    )
                  : null,
            ),
          if (history.length > 3)
            TextButton(
              onPressed: () => setState(() => _allSent = !_allSent),
              child: Text(_allSent ? 'Moins d’annonces' : 'Tous les envois'),
            ),
        ],
      ],
    );
  }
}
