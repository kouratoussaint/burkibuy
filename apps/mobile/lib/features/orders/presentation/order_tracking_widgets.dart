import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../data/orders_repository.dart';
import 'order_detail_page.dart' show externalLinkLauncherProvider;

/// Suivi de commande v2 (lot 10.2, maquette V2-Suivi) : bandeau d'arrivée, frise datée, carte du livreur.

const _days = ['lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.', 'dim.'];
const _months = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];

String _two(int v) => v.toString().padLeft(2, '0');

/// « mer. 17 déc. » ; « aujourd'hui » / « demain » quand c'est le cas.
String friendlyDay(DateTime d, {DateTime? now}) {
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  final day = DateUtils.dateOnly(d);
  final diff = day.difference(today).inDays;
  if (diff == 0) return 'aujourd\'hui';
  if (diff == 1) return 'demain';
  return '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
}

/// « 15 déc. · 14:05 »
String shortDateTime(DateTime d) => '${d.day} ${_months[d.month - 1]} · ${_two(d.hour)}:${_two(d.minute)}';

/// Bandeau orange d'arrivée prévue (livraison en cours) ; rien pour un retrait ou une commande terminée.
class OrderEtaBanner extends StatelessWidget {
  const OrderEtaBanner({super.key, required this.order, this.now});

  final OrderDetail order;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final eta = order.estimatedDeliveryAt;
    if (order.fulfillment != Fulfillment.delivery || eta == null) return const SizedBox.shrink();
    final onTheWay = order.status == 'out_for_delivery';
    final title = onTheWay
        ? 'En route vers vous'
        : order.deliveryDate != null
        ? 'Livraison prévue ${friendlyDay(eta, now: now)}'
        : 'Arrivée estimée ${friendlyDay(eta, now: now)}';
    final sub = onTheWay
        ? 'Le livreur vous appelle à l\'approche. Gardez votre téléphone à portée de main.'
        : order.deliveryDate != null
        ? 'Date fixée par la boutique, avant 18:00.'
        : 'Délai habituel pour votre ville : ${order.leadHours ?? 48} h après la confirmation.';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(onTheWay ? Icons.delivery_dining : Icons.local_shipping_outlined, color: MmColors.onPrimary, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: MmFonts.heading,
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                    color: MmColors.onPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(sub, style: const TextStyle(fontSize: 13, color: MmColors.onPrimary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Frise verticale datée : chaque étape franchie porte sa date et son heure.
class OrderTimeline extends StatelessWidget {
  const OrderTimeline({super.key, required this.order});

  final OrderDetail order;

  @override
  Widget build(BuildContext context) {
    final steps = orderSteps(order.fulfillment);
    final current = orderStepIndex(order.status);
    if (current == null) {
      return const MmBanner(kind: MmBannerKind.warning, message: 'Cette commande est annulée.');
    }
    DateTime? dateOf(int i) {
      if (i == 0) return order.createdAt;
      for (final e in order.events) {
        if (orderStepIndex(e.toStatus) == i) return e.at;
      }
      return null;
    }

    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          Semantics(
            label:
                '${steps[i]} : ${i < current
                    ? 'étape passée'
                    : i == current
                    ? 'étape en cours'
                    : 'étape à venir'}',
            excludeSemantics: true,
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 28,
                    child: Column(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < current ? MmColors.success : (i == current ? MmColors.primary : MmColors.tile),
                            border: Border.all(color: i <= current ? Colors.transparent : MmColors.border, width: 2),
                          ),
                          child: i < current
                              ? const Icon(Icons.check, size: 14, color: MmColors.ink)
                              : i == current
                              ? const Center(child: CircleAvatar(radius: 4, backgroundColor: MmColors.onPrimary))
                              : null,
                        ),
                        if (i < steps.length - 1)
                          Expanded(
                            child: Container(
                              width: 2,
                              margin: const EdgeInsets.symmetric(vertical: 2),
                              color: i < current ? MmColors.success : MmColors.border,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            steps[i],
                            style: TextStyle(
                              fontWeight: i == current ? FontWeight.w700 : FontWeight.w500,
                              color: i <= current ? MmColors.ink : MmColors.inkMuted,
                            ),
                          ),
                          if (i <= current && dateOf(i) != null)
                            Text(
                              shortDateTime(dateOf(i)!.toLocal()),
                              style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                            )
                          else if (i == current + 1 && order.estimatedDeliveryAt != null && i == steps.length - 1)
                            Text(
                              'Prévue ${friendlyDay(order.estimatedDeliveryAt!)}',
                              style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                            ),
                          // Messages de la boutique donnés à cette étape (maquette V5-Suivi-message).
                          if (i <= current)
                            for (final m in order.stepMessages.where((m) => orderStepIndex(m.toStatus) == i))
                              StepMessageNote(message: m, small: true),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Message de la boutique sous une étape : texte, prénom de la personne et heure.
class StepMessageNote extends StatelessWidget {
  const StepMessageNote({super.key, required this.message, this.small = false});

  final StepMessage message;
  final bool small;

  @override
  Widget build(BuildContext context) => Container(
    margin: EdgeInsets.only(top: small ? 6 : 8),
    padding: EdgeInsets.symmetric(horizontal: small ? 10 : 12, vertical: small ? 8 : 10),
    decoration: const BoxDecoration(
      color: Color(0xFFFFF7ED),
      borderRadius: BorderRadius.all(Radius.circular(10)),
      border: Border(left: BorderSide(color: MmColors.primary, width: 3)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.chat_bubble_outline, size: small ? 15 : 17, color: const Color(0xFF9A3412)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message.message, style: TextStyle(fontSize: small ? 12 : 13, height: 1.35)),
              const SizedBox(height: 2),
              Text(
                '${message.author == null ? 'MON MOOD.' : '${message.author}, MON MOOD.'} · ${shortDateTime(message.at.toLocal())}',
                style: const TextStyle(fontSize: 11, color: MmColors.inkMuted),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Carte du livreur (Q1) : prénom, appel et WhatsApp, seulement pendant la livraison.
class CourierCard extends ConsumerWidget {
  const CourierCard({super.key, required this.firstName, this.phone});

  final String firstName;
  final String? phone;

  Future<void> _open(BuildContext context, WidgetRef ref, Uri uri) async {
    final ok = await ref.read(externalLinkLauncherProvider)(uri);
    if (!ok && context.mounted) {
      MmToast.show(context, 'Impossible d\'ouvrir l\'application.', kind: MmBannerKind.warning);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final digits = phone?.replaceAll(RegExp(r'[^0-9]'), '');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: MmColors.iconTint,
            child: Text(
              firstName.isEmpty ? '?' : firstName[0].toUpperCase(),
              style: const TextStyle(fontWeight: FontWeight.w700, color: MmColors.ink),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(firstName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const Text('Votre livreur', style: TextStyle(fontSize: 12, color: MmColors.inkMuted)),
              ],
            ),
          ),
          if (phone != null) ...[
            IconButton.filledTonal(
              tooltip: 'Appeler $firstName',
              style: IconButton.styleFrom(backgroundColor: MmColors.iconTint),
              icon: const Icon(Icons.call, color: MmColors.ink),
              onPressed: () => _open(context, ref, Uri(scheme: 'tel', path: phone)),
            ),
            const SizedBox(width: 6),
            IconButton.filled(
              tooltip: 'Écrire à $firstName sur WhatsApp',
              style: IconButton.styleFrom(backgroundColor: MmColors.success),
              icon: const Icon(Icons.chat, color: MmColors.ink),
              onPressed: () => _open(context, ref, Uri.parse('https://wa.me/$digits')),
            ),
          ],
        ],
      ),
    );
  }
}
