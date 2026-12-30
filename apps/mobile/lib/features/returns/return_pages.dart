import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/date_time.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_button.dart';
import '../../design_system/components/mm_tile.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../orders/presentation/order_detail_page.dart' show OrderDetailPage;
import '../orders/presentation/order_parts.dart' show PartNotice, mmF;
import '../payments/mobile_money_widgets.dart' show PickedProof, proofPickerProvider;
import '../shops/presentation/shop_widgets.dart' show ShopLogo, writeToBurkiBuy;
import 'return_widgets.dart';
import 'returns.dart';

/// Retours et échanges du client, toutes commandes confondues ; une ligne ouvre le suivi.
class MyReturnsPage extends ConsumerWidget {
  const MyReturnsPage({super.key});

  static const route = '/profil/retours';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(myReturnsProvider);
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Retours et échanges')),
      body: switch (list) {
        AsyncValue(value: final items?) when items.isEmpty => const MmEmptyState(
          icon: Icons.assignment_return_outlined,
          title: 'Aucun retour',
          message: 'Pour retourner ou échanger un article, ouvrez la commande concernée.',
        ),
        AsyncValue(value: final items?) => RefreshIndicator(
          color: MmColors.primary,
          onRefresh: () => ref.refresh(myReturnsProvider.future).then((_) {}, onError: (_) {}),
          child: ListView.separated(
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, i) => ReturnRow(
              items[i],
              status: clientStatus(items[i]),
              subtitle: '${items[i].orderNumber}, ${items[i].shopName}',
              onTap: () => context.push(ReturnPage.routeFor(items[i].id)),
            ),
          ),
        ),
        AsyncError(:final error) => MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(myReturnsProvider),
        ),
        _ => const MmListSkeleton(rows: 3),
      },
    );
  }
}

/// Suivi d'un retour par le client (maquettes C-Retour et C-RetourSuivi).
class ReturnPage extends ConsumerStatefulWidget {
  const ReturnPage({super.key, required this.id});

  static const route = '/profil/retours/:id';
  static String routeFor(String id) => '/profil/retours/$id';

  final String id;

  @override
  ConsumerState<ReturnPage> createState() => _ReturnPageState();
}

class _ReturnPageState extends ConsumerState<ReturnPage> {
  final _note = TextEditingController();
  PickedProof? _photo;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _contest(ReturnInfo r) async {
    if (_note.text.trim().isEmpty) {
      MmToast.show(context, 'Expliquez pourquoi vous n’êtes pas d’accord.', kind: MmBannerKind.warning);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(returnsRepositoryProvider)
          .contest(r, _note.text.trim(), photo: _photo?.bytes, photoExtension: _photo?.extension ?? 'jpg');
      if (mounted) MmToast.show(context, 'Demande envoyée à BurkiBuy.', kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Envoi impossible.'), kind: MmBannerKind.error);
    } finally {
      ref
        ..invalidate(myReturnsProvider)
        ..invalidate(orderReturnsProvider(r.orderId));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(myReturnsProvider);
    final r = list.value?.where((x) => x.id == widget.id).firstOrNull;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Mon retour')),
      bottomNavigationBar: r?.stage == ReturnStage.refused
          ? MmActionBar(
              children: [
                MmButton(
                  key: const ValueKey('contest-send'),
                  label: 'Demander à BurkiBuy',
                  loading: _busy,
                  onPressed: () => _contest(r!),
                ),
              ],
            )
          : null,
      body: r != null
          ? RefreshIndicator(
              color: MmColors.primary,
              onRefresh: () => ref.refresh(myReturnsProvider.future).then((_) {}, onError: (_) {}),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(MmSizes.pageGutter),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12, children: _content(r)),
              ),
            )
          : list.hasError
          ? MmErrorState(
              message: mmErrorMessage(list.error!, 'Chargement impossible.'),
              offline: mmIsOffline(list.error!),
              onRetry: () => ref.invalidate(myReturnsProvider),
            )
          : list.hasValue
          ? const MmEmptyState(icon: Icons.assignment_return_outlined, title: 'Retour introuvable')
          : const MmListSkeleton(rows: 3),
    );
  }

  List<Widget> _content(ReturnInfo r) {
    final status = clientStatus(r);
    final sum = mmF(r.refundFcfa);
    final hero = switch (r.stage) {
      ReturnStage.toReceive => ReturnHero(
        title: 'Retour accepté',
        text: r.note ?? 'Rendez l’article à ${r.shopName}${r.shopCity == null ? '' : ', à ${r.shopCity}'}.',
      ),
      ReturnStage.toRefund => ReturnHero(
        title: 'Article bien rendu',
        text: r.refundByShop ? '${r.shopName} vous rend $sum.' : 'BurkiBuy vous rembourse $sum.',
      ),
      ReturnStage.toExchange => const ReturnHero(title: 'Article bien rendu', text: 'Votre nouvel article arrive.'),
      ReturnStage.closed => ReturnHero(
        title: 'Retour terminé',
        text: r.refund ? 'Vous êtes remboursé de $sum.' : 'L’échange est fait.',
      ),
      _ => null,
    };
    return [
      ?hero,
      MmTile(
        children: [
          InkWell(
            onTap: () => context.push(OrderDetailPage.routeFor(r.orderId)),
            child: Row(
              children: [
                ShopLogo(name: r.shopName, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(r.shopName, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('Commande ${r.orderNumber}', style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                MmStatusPill(label: status.label, kind: status.kind),
              ],
            ),
          ),
          const Divider(height: 1, color: MmColors.border),
          ReturnItem(r),
          Text(
            '${returnReasons[r.reason]}. Vous demandez ${r.refund ? 'un remboursement' : 'un échange'}.',
            style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
          ),
        ],
      ),
      if (r.stage == ReturnStage.shop)
        PartNotice(
          icon: Icons.schedule,
          text: r.dueAt == null
              ? 'Le vendeur vous répond bientôt.'
              : 'Le vendeur a jusqu’au ${mmDateTime(r.dueAt!)} pour répondre. Sans réponse, BurkiBuy décide.',
          kind: MmPillKind.warn,
        ),
      if (r.stage == ReturnStage.team)
        const PartNotice(
          icon: Icons.schedule,
          text: 'BurkiBuy lit les réponses et décide. Vous recevez une notification.',
          kind: MmPillKind.warn,
        ),
      if (r.stage.active || r.stage == ReturnStage.closed)
        MmTile(title: 'Suivi', icon: Icons.assignment_return_outlined, children: [ReturnSteps(r)]),
      if (r.thread.isNotEmpty)
        MmTile(
          title: 'Échanges',
          icon: Icons.chat_outlined,
          children: [
            ReturnThread(r.thread, names: {'client': 'Vous', 'shop': r.shopName}),
          ],
        ),
      if (r.stage == ReturnStage.refused) _contestTile(r),
      Material(
        color: MmColors.tile,
        borderRadius: BorderRadius.circular(MmRadius.tile),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: const Icon(Icons.chat_outlined, color: MmColors.ink),
          title: const Text('Une question ? Écrire à BurkiBuy'),
          trailing: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
          onTap: () =>
              writeToBurkiBuy(context, ref, 'Bonjour, une question sur le retour de ma commande ${r.orderNumber}.'),
        ),
      ),
    ];
  }

  Widget _contestTile(ReturnInfo r) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(MmRadius.tile),
      border: Border.all(color: MmColors.brandYellow, width: 1.5),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        const Text(
          'Vous n’êtes pas d’accord ?',
          style: TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 17),
        ),
        const Text('BurkiBuy lit vos deux réponses et décide. L’argent du vendeur reste bloqué en attendant.'),
        TextField(
          key: const ValueKey('contest-note'),
          controller: _note,
          minLines: 5,
          maxLines: 8,
          maxLength: 1000,
          decoration: const InputDecoration(
            labelText: 'Votre réponse',
            alignLabelWithHint: true,
            hintText: 'Ex. La tache était déjà là, voir la photo.',
            counterText: '',
          ),
        ),
        if (_photo != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.memory(_photo!.bytes, height: 140, fit: BoxFit.contain),
          ),
        MmButton(
          label: _photo == null ? 'Ajouter une photo' : 'Changer la photo',
          icon: Icons.photo_camera_outlined,
          variant: MmButtonVariant.secondary,
          onPressed: _busy
              ? null
              : () async {
                  final p = await ref.read(proofPickerProvider)(camera: true).catchError((_) => null);
                  if (p != null && mounted) setState(() => _photo = p);
                },
        ),
        if (r.contestUntil != null)
          Row(
            children: [
              const Icon(Icons.schedule, size: 18, color: Color(0xFF92400E)),
              const SizedBox(width: 8),
              Expanded(child: Text('Possible jusqu’au ${mmDateTime(r.contestUntil!)}')),
            ],
          ),
      ],
    ),
  );
}
