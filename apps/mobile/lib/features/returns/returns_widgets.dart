import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config/contact.dart';
import '../../core/format/date_time.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_rich_text.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../legal/legal_document.dart';
import '../legal/legal_page.dart';
import '../notifications/presentation/notifications_page.dart' show notificationsRepositoryProvider;
import '../orders/data/orders_repository.dart';
import '../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import '../payments/mobile_money_widgets.dart' show proofPickerProvider, PickedProof;
import 'returns.dart';
import '../catalog/presentation/shop/shop_providers.dart' show shopDisplay, deliveryLeadProvider;
import '../payments/payment_logos.dart';
import '../auth/presentation/guest_widgets.dart' show requireAccount;

/// Centre d'aide (lot 10.7) : questions fréquentes (réglables), contact WhatsApp, conditions.
class HelpCenterPage extends ConsumerWidget {
  const HelpCenterPage({super.key});

  static const route = '/aide';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final faq = ref.watch(faqProvider);
    final display = shopDisplay(ref);
    final contact = ref.watch(shopContactProvider).value ?? const ShopContact();
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Aide et contact')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const _HelpHero(),
          const SizedBox(height: 12),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: _ContactCard(
                  key: const ValueKey('help-whatsapp'),
                  icon: Icons.chat,
                  color: const Color(0xFF25D366),
                  title: 'WhatsApp',
                  subtitle: 'Réponse sous 48 h',
                  onTap: () async {
                    final n = await ref.read(notificationsRepositoryProvider).supportWhatsapp().catchError((_) => null);
                    final ok =
                        n != null &&
                        await ref.read(externalLinkLauncherProvider)(
                          Uri.parse('https://wa.me/${n.replaceAll('+', '')}'),
                        );
                    if (!ok && context.mounted) {
                      MmToast.show(
                        context,
                        contact.email.isEmpty ? 'WhatsApp indisponible.' : 'WhatsApp indisponible : ${contact.email}',
                        kind: MmBannerKind.warning,
                      );
                    }
                  },
                ),
              ),
              if (contact.phone.isNotEmpty)
                Expanded(
                  child: _ContactCard(
                    key: const ValueKey('help-call'),
                    icon: Icons.call,
                    color: MmColors.primary,
                    title: 'Appeler',
                    subtitle: contact.phone,
                    onTap: () => ref.read(externalLinkLauncherProvider)(Uri(scheme: 'tel', path: contact.phoneDigits)),
                  ),
                ),
              if (contact.email.isNotEmpty)
                Expanded(
                  child: _ContactCard(
                    icon: Icons.mail_outline,
                    color: const Color(0xFF2563EB),
                    title: 'E-mail',
                    subtitle: contact.email,
                    onTap: () => ref.read(externalLinkLauncherProvider)(
                      Uri(scheme: 'mailto', path: contact.email, query: 'subject=BurkiBuy'),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Material(
            color: MmColors.tile,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (icon, title, subtitle) in [
                  (Icons.local_shipping_outlined, 'Livraison', deliveryHelpText(ref.watch(deliveryLeadProvider).value)),
                  (Icons.payments_outlined, 'Paiement', 'À la réception, ou Orange Money et Moov Money'),
                  if (display.returnsEnabled)
                    (
                      Icons.assignment_return_outlined,
                      'Retours',
                      '${display.returnDays} jours après réception, depuis la commande',
                    ),
                ])
                  ListTile(
                    leading: _IconBubble(icon: icon),
                    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(subtitle),
                    trailing: title == 'Paiement'
                        ? const Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              MobileMoneyLogo(code: 'orange_money', size: 26),
                              MobileMoneyLogo(code: 'moov_money', size: 26),
                            ],
                          )
                        : null,
                  ),
                const Divider(height: 1),
                ListTile(
                  leading: const _IconBubble(icon: Icons.policy_outlined),
                  title: const Text('Conditions de vente et de retour', style: TextStyle(fontWeight: FontWeight.w600)),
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
                      leading: _IconBubble(icon: faqIcon(e.q), small: true),
                      title: Text(e.q, style: const TextStyle(fontWeight: FontWeight.w600)),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MmRichText(
                          e.a,
                          style: const TextStyle(color: MmColors.inkMuted, height: 1.4),
                          onLink: (u) => ref.read(externalLinkLauncherProvider)(u),
                        ),
                      ],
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

/// Icône d'une question selon son sujet.
IconData faqIcon(String question) {
  final q = question.toLowerCase();
  if (q.contains('pai') || q.contains('payer')) return Icons.payments_outlined;
  if (q.contains('livr') || q.contains('délai')) return Icons.local_shipping_outlined;
  if (q.contains('retour') || q.contains('échange')) return Icons.assignment_return_outlined;
  if (q.contains('suivre') || q.contains('suivi')) return Icons.timeline;
  if (q.contains('annul')) return Icons.cancel_outlined;
  if (q.contains('taille')) return Icons.straighten;
  return Icons.help_outline;
}

class _IconBubble extends StatelessWidget {
  const _IconBubble({required this.icon, this.small = false});

  final IconData icon;
  final bool small;

  @override
  Widget build(BuildContext context) => Container(
    width: small ? 34 : 40,
    height: small ? 34 : 40,
    decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(10)),
    child: Icon(icon, size: small ? 18 : 22, color: MmColors.ink),
  );
}

/// En-tête illustré du centre d'aide : composition d'icônes sur fond de la marque.
class _HelpHero extends StatelessWidget {
  const _HelpHero();

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 132),
    decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(16)),
    clipBehavior: Clip.antiAlias,
    child: Stack(
      children: [
        const Positioned(right: -18, top: -14, child: Icon(Icons.support_agent, size: 130, color: Color(0x33FFFFFF))),
        const Positioned(right: 96, bottom: 8, child: Icon(Icons.forum_outlined, size: 40, color: Color(0x40FFFFFF))),
        const Positioned(right: 70, top: 14, child: Icon(Icons.favorite, size: 22, color: Color(0x66FFFFFF))),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 110, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Comment pouvons-nous\nvous aider ?',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontFamily: MmFonts.heading, fontWeight: FontWeight.w700, color: MmColors.highlight),
              ),
              const SizedBox(height: 4),
              const Text('L\'équipe BurkiBuy vous répond tous les jours.', style: TextStyle(color: MmColors.onPrimary)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ContactCard extends StatelessWidget {
  const _ContactCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: MmColors.tile,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
        child: Column(
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: color,
              child: Icon(icon, color: Colors.white),
            ),
            const SizedBox(height: 8),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: MmColors.inkMuted),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Demandes de retour d'une commande et bouton « Retourner un article » (délai réglé dans la console, lot F2).
class OrderReturnsSection extends ConsumerWidget {
  const OrderReturnsSection({super.key, required this.order});

  final OrderDetail order;

  bool get _received => const {'delivered', 'collected', 'closed'}.contains(order.status);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final returns = ref.watch(orderReturnsProvider(order.id)).value ?? const <ReturnRequest>[];
    final display = shopDisplay(ref);
    final canAsk = _received && display.returnsEnabled;
    if (!canAsk && returns.isEmpty) return const SizedBox.shrink();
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
                        '${returnReasons[r.reason] ?? r.reason} · demandé le ${mmDateTime(r.createdAt)}',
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
          if (canAsk)
            OutlinedButton.icon(
              key: const ValueKey('return-start'),
              style: OutlinedButton.styleFrom(
                foregroundColor: MmColors.ink,
                minimumSize: const Size.fromHeight(44),
                shape: const StadiumBorder(),
              ),
              icon: const Icon(Icons.assignment_return_outlined),
              label: const Text('Retourner un article'),
              onPressed: () async {
                if (!await requireAccount(context, ref, 'Créez un compte pour demander un retour ou un échange.')) {
                  return;
                }
                if (!context.mounted) return;
                await showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  backgroundColor: MmColors.tile,
                  builder: (_) => ReturnRequestSheet(order: order),
                );
              },
            ),
          if (canAsk)
            Text(
              'Dans les ${display.returnDays} jours suivant la réception : ${display.returnConditions}',
              style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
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

/// « 6 h à Ouagadougou, 24 h dans les autres villes » à partir des délais réglés dans la console.
String deliveryHelpText(({Map<String, int> byCity, int fallback})? lead) {
  if (lead == null) return 'Délais selon la ville, affichés avant de confirmer';
  final cities = [for (final e in lead.byCity.entries) '${e.value} h si la boutique et vous êtes à ${e.key}'];
  return [...cities, '${lead.fallback} h ${cities.isEmpty ? 'partout' : 'dans les autres cas'}'].join(', ');
}
