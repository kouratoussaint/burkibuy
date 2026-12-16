import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../legal/legal_document.dart';
import '../legal/legal_page.dart';
import '../notifications/presentation/notifications_page.dart' show notificationsRepositoryProvider;
import '../orders/data/orders_repository.dart';
import '../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import '../payments/mobile_money_widgets.dart' show proofPickerProvider, PickedProof;
import 'returns.dart';

/// Centre d'aide (lot 10.7) : questions fréquentes (réglables), contact WhatsApp, conditions.
class HelpCenterPage extends ConsumerWidget {
  const HelpCenterPage({super.key});

  static const route = '/aide';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final faq = ref.watch(faqProvider);
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Aide et contact')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Material(
            color: MmColors.tile,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.chat_outlined, color: MmColors.successInk),
                  title: const Text('Écrire à la boutique sur WhatsApp', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('Réponse sous 48 heures ouvrées'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final n = await ref.read(notificationsRepositoryProvider).supportWhatsapp().catchError((_) => null);
                    final ok =
                        n != null &&
                        await ref.read(externalLinkLauncherProvider)(
                          Uri.parse('https://wa.me/${n.replaceAll('+', '')}'),
                        );
                    if (!ok && context.mounted) {
                      MmToast.show(context, 'WhatsApp indisponible : contact@fasosoft.com', kind: MmBannerKind.warning);
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.assignment_return_outlined),
                  title: const Text('Retourner un article', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('Ouvrez la commande, puis « Retourner un article » (7 jours après réception)'),
                  onTap: () => context.go('/accueil'),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.policy_outlined),
                  title: const Text('Conditions de vente et de retour'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(LegalPage.routeFor(LegalIds.terms)),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
            child: Text(
              'Questions fréquentes',
              style: TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 16),
            ),
          ),
          switch (faq) {
            AsyncError(:final error) => MmErrorState(
              message: mmErrorMessage(error, 'Questions indisponibles.'),
              offline: mmIsOffline(error),
              onRetry: () => ref.invalidate(faqProvider),
            ),
            AsyncData(:final value) => Material(
              color: MmColors.tile,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final e in value)
                    ExpansionTile(
                      title: Text(e.q, style: const TextStyle(fontWeight: FontWeight.w600)),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [Text(e.a, style: const TextStyle(color: MmColors.inkMuted, height: 1.4))],
                    ),
                ],
              ),
            ),
            _ => const MmListSkeleton(rows: 4, thumbnail: false),
          },
        ],
      ),
    );
  }
}

/// Demandes de retour d'une commande et bouton « Retourner un article » (7 jours après réception).
class OrderReturnsSection extends ConsumerWidget {
  const OrderReturnsSection({super.key, required this.order});

  final OrderDetail order;

  bool get _received => const {'delivered', 'collected', 'closed'}.contains(order.status);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final returns = ref.watch(orderReturnsProvider(order.id)).value ?? const <ReturnRequest>[];
    if (!_received && returns.isEmpty) return const SizedBox.shrink();
    String itemTitle(String id) => order.items.where((i) => i.id == id).firstOrNull?.title ?? 'Article';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          const Text('Retours', style: TextStyle(fontWeight: FontWeight.w700)),
          for (final r in returns)
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${itemTitle(r.orderItemId)} · ${returnWishes[r.wish]}'),
                      Text(
                        returnReasons[r.reason] ?? r.reason,
                        style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                      ),
                      if (r.staffNote != null) Text('Boutique : ${r.staffNote}', style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
                MmStatusPill(
                  label: returnStatuses[r.status] ?? r.status,
                  kind: switch (r.status) {
                    'accepted' => MmPillKind.ok,
                    'rejected' => MmPillKind.bad,
                    'closed' => MmPillKind.mute,
                    _ => MmPillKind.warn,
                  },
                ),
              ],
            ),
          if (_received)
            OutlinedButton.icon(
              key: const ValueKey('return-start'),
              style: OutlinedButton.styleFrom(
                foregroundColor: MmColors.ink,
                minimumSize: const Size.fromHeight(44),
                shape: const StadiumBorder(),
              ),
              icon: const Icon(Icons.assignment_return_outlined),
              label: const Text('Retourner un article'),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                backgroundColor: MmColors.tile,
                builder: (_) => ReturnRequestSheet(order: order),
              ),
            ),
          if (_received)
            const Text(
              'Dans les 7 jours suivant la réception : article non porté, non lavé, avec ses étiquettes.',
              style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
            ),
        ],
      ),
    );
  }
}

class ReturnRequestSheet extends ConsumerStatefulWidget {
  const ReturnRequestSheet({super.key, required this.order});

  final OrderDetail order;

  @override
  ConsumerState<ReturnRequestSheet> createState() => _ReturnRequestSheetState();
}

class _ReturnRequestSheetState extends ConsumerState<ReturnRequestSheet> {
  late String? _item = widget.order.items.length == 1 ? widget.order.items.first.id : null;
  String _reason = 'size';
  String _wish = 'exchange';
  final _description = TextEditingController();
  PickedProof? _photo;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_item == null) return setState(() => _error = 'Choisissez l\'article.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(returnsRepositoryProvider)
          .create(
            orderId: widget.order.id,
            orderItemId: _item!,
            reason: _reason,
            wish: _wish,
            description: _description.text.trim().isEmpty ? null : _description.text.trim(),
            photo: _photo?.bytes,
            photoExtension: _photo?.extension ?? 'jpg',
          );
      ref.invalidate(orderReturnsProvider(widget.order.id));
      if (!mounted) return;
      Navigator.pop(context);
      MmToast.show(
        context,
        'Demande envoyée. La boutique vous répond sous 48 heures ouvrées.',
        kind: MmBannerKind.success,
      );
    } catch (e) {
      setState(() => _error = mmErrorMessage(e, 'Envoi impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text('Retourner un article', style: Theme.of(context).textTheme.titleLarge),
          if (widget.order.items.length > 1)
            DropdownButtonFormField<String>(
              initialValue: _item,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Article', border: OutlineInputBorder()),
              items: [
                for (final i in widget.order.items)
                  DropdownMenuItem(
                    value: i.id,
                    child: Text(i.title, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => setState(() => _item = v),
            ),
          const Text('Motif', style: TextStyle(fontWeight: FontWeight.w600)),
          RadioGroup<String>(
            groupValue: _reason,
            onChanged: (v) => setState(() => _reason = v ?? _reason),
            child: Column(
              children: [
                for (final e in returnReasons.entries)
                  RadioListTile<String>(contentPadding: EdgeInsets.zero, value: e.key, title: Text(e.value)),
              ],
            ),
          ),
          SegmentedButton<String>(
            segments: [for (final e in returnWishes.entries) ButtonSegment(value: e.key, label: Text(e.value))],
            selected: {_wish},
            onSelectionChanged: (s) => setState(() => _wish = s.first),
          ),
          TextField(
            controller: _description,
            maxLength: 1000,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Précisions (facultatif)', border: OutlineInputBorder()),
          ),
          if (_photo != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(_photo!.bytes, height: 160, fit: BoxFit.contain),
            ),
          OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    final p = await ref.read(proofPickerProvider)(camera: true).catchError((_) => null);
                    if (p != null) setState(() => _photo = p);
                  },
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(_photo == null ? 'Ajouter une photo (facultatif)' : 'Changer la photo'),
          ),
          if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
          FilledButton(
            key: const ValueKey('return-send'),
            style: FilledButton.styleFrom(
              backgroundColor: MmColors.primary,
              foregroundColor: MmColors.onPrimary,
              minimumSize: const Size.fromHeight(48),
              shape: const StadiumBorder(),
            ),
            onPressed: _busy ? null : _send,
            child: const Text('Envoyer la demande', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    ),
  );
}
