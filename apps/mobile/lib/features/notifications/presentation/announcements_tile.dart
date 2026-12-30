import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/domain/catalog_helpers.dart';
import '../../catalog/presentation/admin/catalog_admin_providers.dart';
import '../data/announcements_repository.dart';

/// Notifications › Annonces aux clients (lot C5).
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
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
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
            productId: _audience == 'favorites' ? _product : null,
          );
      _title.clear();
      _message.clear();
      ref
        ..invalidate(announcementsProvider)
        ..invalidate(announcementPreviewProvider);
      if (mounted) {
        MmToast.show(context, 'Annonce envoyée à $n client${n > 1 ? 's' : ''}.', kind: MmBannerKind.success);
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
    final needsProduct = _audience == 'favorites';
    final preview = needsProduct && _product == null
        ? null
        : ref
              .watch(announcementPreviewProvider((audience: _audience, productId: needsProduct ? _product : null)))
              .value;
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
    final full = preview != null && preview.sentThisWeek >= preview.weeklyMax;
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
          decoration: const InputDecoration(labelText: 'Public'),
          items: [for (final e in announcementAudiences.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _audience = v ?? 'all'),
        ),
        if (needsProduct) ...[
          const SizedBox(height: MmSpace.s2),
          DropdownButtonFormField<String>(
            initialValue: _product,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Article en favori'),
            items: [for (final p in products) DropdownMenuItem(value: p.id, child: Text(p.name))],
            onChanged: (v) => setState(() => _product = v),
          ),
        ],
        if (preview != null) ...[
          const SizedBox(height: MmSpace.s2),
          Text(
            '${preview.recipients} destinataire${preview.recipients > 1 ? 's' : ''} · '
            '${preview.sentThisWeek} annonce${preview.sentThisWeek > 1 ? 's' : ''} sur ${preview.weeklyMax} '
            'ces 7 derniers jours${full ? ' : limite atteinte (réglable dans Paramètres).' : '.'}',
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
          label: 'Envoyer l’annonce',
          loading: _sending,
          onPressed: ready ? _send : null,
        ),
        for (final a in history)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(a.title),
            subtitle: Text(
              '${a.sentAt.day.toString().padLeft(2, '0')}/${a.sentAt.month.toString().padLeft(2, '0')} · '
              '${announcementAudiences[a.audience]}${a.product != null ? ' (${a.product})' : ''} · '
              '${a.recipients} destinataire${a.recipients > 1 ? 's' : ''}',
            ),
          ),
      ],
    );
  }
}
