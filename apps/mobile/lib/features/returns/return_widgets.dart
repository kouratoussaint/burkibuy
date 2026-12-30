import '../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/date_time.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_image_viewer.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../orders/presentation/order_parts.dart' show mmF;
import '../shops/admin/market_widgets.dart' show MarketThumb;
import 'returns.dart';

/// Briques des retours, communes au client, au vendeur et à l'équipe (maquettes V-Retour…, C-Retour…, A-Retour…).

typedef ReturnStatus = ({String label, MmPillKind kind});

/// « 5 h 20 », « 41 h » ; vide quand le délai est passé.
String returnTimeLeft(DateTime? due, {DateTime? now}) {
  final min = due == null ? 0 : due.difference(now ?? DateTime.now()).inMinutes;
  if (min <= 0) return '';
  if (min < 60) return '$min min';
  final h = min ~/ 60, m = min % 60;
  return h < 10 && m > 0 ? '$h h ${m.toString().padLeft(2, '0')}' : '$h h';
}

ReturnStatus clientStatus(ReturnInfo r) => switch (r.stage) {
  ReturnStage.shop => (label: 'Chez le vendeur', kind: MmPillKind.warn),
  ReturnStage.team => (label: r.shopIsPlatform ? 'En attente' : 'BurkiBuy décide', kind: MmPillKind.warn),
  ReturnStage.toReceive => (label: 'Accepté', kind: MmPillKind.ok),
  ReturnStage.toRefund => (label: 'Remboursement', kind: MmPillKind.info),
  ReturnStage.toExchange => (label: 'Échange', kind: MmPillKind.info),
  ReturnStage.closed => (label: 'Terminé', kind: MmPillKind.ok),
  ReturnStage.refused || ReturnStage.rejected => (label: 'Refusé', kind: MmPillKind.bad),
};

ReturnStatus shopStatus(ReturnInfo r, {DateTime? now}) {
  final left = returnTimeLeft(r.dueAt, now: now);
  final long = r.dueAt != null && r.dueAt!.difference(now ?? DateTime.now()).inHours >= 12;
  return switch (r.stage) {
    ReturnStage.shop => (
      label: left.isEmpty ? 'Délai passé' : 'Reste $left',
      kind: long ? MmPillKind.warn : MmPillKind.bad,
    ),
    ReturnStage.team => (label: 'BurkiBuy décide', kind: MmPillKind.warn),
    ReturnStage.toReceive => (label: 'À recevoir', kind: MmPillKind.info),
    ReturnStage.toRefund =>
      r.refundByShop
          ? (label: 'À rembourser', kind: MmPillKind.warn)
          : (label: 'BurkiBuy rembourse', kind: MmPillKind.info),
    ReturnStage.toExchange => (label: 'À échanger', kind: MmPillKind.warn),
    ReturnStage.closed => (label: 'Terminé', kind: MmPillKind.ok),
    ReturnStage.refused => (label: 'Refusé, contestable', kind: MmPillKind.mute),
    ReturnStage.rejected => (label: 'Refusé', kind: MmPillKind.mute),
  };
}

ReturnStatus teamStatus(ReturnInfo r, int hours) => switch (r.stage) {
  ReturnStage.team => switch (r.why) {
    'contest' => (label: 'Le client conteste', kind: MmPillKind.bad),
    'problem' => (label: 'Problème signalé', kind: MmPillKind.bad),
    'no_answer' => (label: 'Sans réponse en $hours h', kind: MmPillKind.warn),
    _ => (label: 'Réponse attendue', kind: MmPillKind.warn),
  },
  ReturnStage.shop => (label: 'Vendeur à répondre', kind: MmPillKind.mute),
  ReturnStage.toReceive => (label: 'Article à recevoir', kind: MmPillKind.info),
  ReturnStage.toRefund =>
    r.refundByShop
        ? (label: 'Le vendeur rembourse', kind: MmPillKind.info)
        : (label: 'Article rendu, à rembourser', kind: MmPillKind.warn),
  ReturnStage.toExchange => (label: 'Échange à faire', kind: MmPillKind.info),
  ReturnStage.closed => (label: 'Terminé', kind: MmPillKind.ok),
  ReturnStage.refused => (label: 'Refusé, contestable', kind: MmPillKind.mute),
  ReturnStage.rejected => (label: 'Refusé', kind: MmPillKind.mute),
};

const returnTitleStyle = TextStyle(
  fontFamily: MmFonts.heading,
  fontWeight: FontWeight.w600,
  fontSize: 18,
  color: MmColors.highlight,
);

/// Bandeau sombre en haut d'un retour : titre jaune, précision blanche.
class ReturnHero extends StatelessWidget {
  const ReturnHero({super.key, required this.title, this.text, this.child});

  final String title;
  final String? text;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: MmColors.ink, borderRadius: BorderRadius.circular(MmRadius.tile)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: returnTitleStyle),
        if (text != null) Text(text!, style: const TextStyle(color: Colors.white, height: 1.4)),
        if (child != null) ...[const SizedBox(height: 12), child!],
      ],
    ),
  );
}

/// Article rendu : photo, nom, options, prix.
class ReturnItem extends StatelessWidget {
  const ReturnItem(this.r, {super.key});

  final ReturnInfo r;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      MarketThumb(path: r.thumb, size: 60),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(r.itemName, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (r.options != null) Text(r.options!, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
            Text(mmF(r.totalFcfa), style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    ],
  );
}

/// Ligne d'une liste de retours.
class ReturnRow extends StatelessWidget {
  const ReturnRow(
    this.r, {
    super.key,
    required this.status,
    required this.onTap,
    this.subtitle,
    this.detail,
    this.side = PeekSide.client,
  });

  final PeekSide side;

  final ReturnInfo r;
  final ReturnStatus status;
  final VoidCallback onTap;
  final String? subtitle;
  final String? detail;

  @override
  Widget build(BuildContext context) => Material(
    color: MmColors.tile,
    borderRadius: BorderRadius.circular(MmRadius.tile),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      key: ValueKey('return-${r.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
        child: PeekScope(
          child: Row(
            children: [
              MarketThumb(path: r.thumb, size: 60),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    Text(r.itemName, style: const TextStyle(fontWeight: FontWeight.w600)),
                    PeekName(
                      subtitle ?? '${r.orderNumber}, ${mmDate(r.createdAt)}',
                      type: PeekType.order,
                      id: r.orderId,
                      side: side,
                      style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                    ),
                    if (detail != null) Text(detail!, style: const TextStyle(fontSize: 13.5)),
                    MmStatusPill(label: status.label, kind: status.kind),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: MmColors.inkMuted),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Ce que chacun a écrit, avec ses photos.
class ReturnThread extends StatelessWidget {
  const ReturnThread(this.items, {super.key, this.names = const {}});

  final List<ReturnMessage> items;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      for (final m in items)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: m.author == 'team' ? MmColors.iconTint : MmColors.surfaceMuted,
            borderRadius: BorderRadius.circular(MmRadius.md),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Row(
                children: [
                  Icon(
                    switch (m.author) {
                      'client' => Icons.person_outline,
                      'shop' => Icons.storefront_outlined,
                      _ => Icons.shield_outlined,
                    },
                    size: 18,
                    color: MmColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      names[m.author] ??
                          switch (m.author) {
                            'client' => 'Client',
                            'shop' => 'Vendeur',
                            _ => 'BurkiBuy',
                          },
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(mmDateTime(m.at), style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
                ],
              ),
              if (m.body != null) Text('« ${m.body} »', style: const TextStyle(height: 1.4)),
              if (m.photo != null) ReturnPhoto(m.photo!),
            ],
          ),
        ),
    ],
  );
}

/// Photo privée : ouverte en grand à la demande.
class ReturnPhoto extends ConsumerWidget {
  const ReturnPhoto(this.path, {super.key});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      foregroundColor: MmColors.ink,
      backgroundColor: MmColors.tile,
      side: const BorderSide(color: MmColors.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MmRadius.md)),
    ),
    icon: const Icon(Icons.photo_outlined, size: 20),
    label: const Text('Voir la photo'),
    onPressed: () async {
      try {
        final url = await ref.read(returnsRepositoryProvider).signedUrl(path);
        if (context.mounted) await showMmImageViewer(context, url: url, title: 'Photo du retour');
      } catch (_) {
        if (context.mounted) MmToast.show(context, 'Photo indisponible.', kind: MmBannerKind.error);
      }
    },
  );
}

/// Suivi d'un retour accepté, du côté du client ou du vendeur.
class ReturnSteps extends StatelessWidget {
  const ReturnSteps(this.r, {super.key, this.forShop = false});

  final ReturnInfo r;
  final bool forShop;

  @override
  Widget build(BuildContext context) {
    final at = switch (r.stage) {
      ReturnStage.closed => 4,
      ReturnStage.toRefund || ReturnStage.toExchange => 3,
      _ => 2,
    };
    final who = r.decidedByTeam || r.shopIsPlatform ? 'BurkiBuy' : (forShop ? 'vous' : r.shopName);
    String? when(DateTime? d) => d == null ? null : mmDateTime(d);
    final steps = [
      (forShop ? 'Demande reçue' : 'Demande envoyée', mmDateTime(r.createdAt)),
      ('Acceptée par $who', when(r.decidedAt)),
      (
        forShop ? 'Recevoir l’article' : 'Rendre l’article',
        when(r.receivedAt) ??
            (forShop
                ? 'Vérifiez-le avant de confirmer'
                : 'Au point indiqué.${r.clientPays ? ' Le transport est à votre charge.' : ''}'),
      ),
      if (r.refund)
        (
          forShop && r.refundByShop ? 'Rendre ${mmF(r.refundFcfa)} au client' : 'Remboursement de ${mmF(r.refundFcfa)}',
          when(r.closedAt) ??
              (!r.refundByShop
                  ? 'Par BurkiBuy, par mobile money'
                  : forShop
                  ? 'Il vous avait payé en espèces'
                  : 'Par ${r.shopName}, en espèces'),
        )
      else
        (
          'Échange',
          when(r.closedAt) ??
              (forShop ? 'Remettez le nouvel article au client' : 'Votre nouvel article vous est remis'),
        ),
    ];
    return Column(
      children: [
        for (final (i, (title, text)) in steps.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: i < at ? MmColors.primary : (i == at ? MmColors.brandYellow : MmColors.tile),
                        shape: BoxShape.circle,
                        border: i > at ? Border.all(color: const Color(0xFFD1D5DB), width: 2) : null,
                      ),
                      child: i < at
                          ? const Icon(Icons.check, size: 16, color: MmColors.onPrimary, semanticLabel: 'Fait')
                          : null,
                    ),
                    if (i < steps.length - 1)
                      Expanded(child: Container(width: 2, color: i < at ? MmColors.primary : const Color(0xFFD1D5DB))),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: 2, bottom: i < steps.length - 1 ? 14 : 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: i > at ? MmColors.inkMuted : MmColors.ink,
                          ),
                        ),
                        if (text != null) Text(text, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Choix « accepter / refuser » du vendeur et de l'équipe.
class ReturnChoice extends StatelessWidget {
  const ReturnChoice({super.key, required this.accept, required this.onChanged, required this.yes, required this.no});

  final bool accept;
  final ValueChanged<bool> onChanged;

  /// (titre, précision)
  final (String, String) yes;
  final (String, String) no;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      for (final (value, (title, hint)) in [(true, yes), (false, no)])
        Semantics(
          selected: accept == value,
          button: true,
          child: Material(
            color: accept == value ? MmColors.iconTint : MmColors.tile,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(MmRadius.lg),
              side: BorderSide(color: accept == value ? MmColors.primary : const Color(0xFFD1D5DB), width: 1.5),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey(value ? 'choice-yes' : 'choice-no'),
              onTap: () => onChanged(value),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(
                      accept == value ? Icons.radio_button_checked : Icons.radio_button_off,
                      color: accept == value ? MmColors.primary : MmColors.inkMuted,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text(hint, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                        ],
                      ),
                    ),
                    Icon(value ? Icons.check : Icons.close, color: MmColors.primary, size: 20),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
