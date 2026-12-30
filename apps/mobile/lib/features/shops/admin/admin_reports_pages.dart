import '../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../admin/data/console_repository.dart' show consoleHeaderProvider;
import '../presentation/shop_widgets.dart';
import 'admin_shops_pages.dart';
import 'market_admin.dart';
import 'market_widgets.dart';

/// Signalements (maquette V1-A-Signalements) : à traiter, regroupés par article, puis traités.
class AdminReportsPage extends ConsumerStatefulWidget {
  const AdminReportsPage({super.key});

  static const route = '/admin/signalements';

  @override
  ConsumerState<AdminReportsPage> createState() => _AdminReportsPageState();
}

class _AdminReportsPageState extends ConsumerState<AdminReportsPage> {
  bool _open = true;

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('shops.read')) {
      return const MarketGate(
        title: 'Signalements',
        right: 'Voir les vendeurs et les signalements',
        allowed: false,
        child: SizedBox.shrink(),
      );
    }
    final list = ref.watch(shopReportsProvider(_open));
    final groups = _open
        ? groupReports(list.value ?? const [])
        : [
            for (final r in list.value ?? const <ShopReport>[])
              if (!r.isOpen) [r],
          ];
    return Scaffold(
      appBar: AppBar(title: const Text('Signalements')),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () async => ref.invalidate(shopReportsProvider),
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            Wrap(
              spacing: 8,
              children: [
                MarketChip(
                  label: _open && list.hasValue ? 'À traiter ${groups.length}' : 'À traiter',
                  selected: _open,
                  onSelected: () => setState(() => _open = true),
                ),
                MarketChip(
                  key: const ValueKey('reports-done'),
                  label: !_open && list.hasValue ? 'Traités ${groups.length}' : 'Traités',
                  selected: !_open,
                  onSelected: () => setState(() => _open = false),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (groups.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  _open ? 'Les plus anciens d’abord' : 'Les plus récents d’abord',
                  style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                ),
              ),
            if (list.hasError && !list.hasValue)
              MmErrorState(
                message: mmErrorMessage(list.error!, 'Chargement impossible.'),
                onRetry: () => ref.invalidate(shopReportsProvider),
              )
            else if (!list.hasValue)
              const MmListSkeleton(rows: 4, padding: EdgeInsets.zero)
            else if (groups.isEmpty)
              MmEmptyState(
                icon: Icons.outlined_flag,
                title: _open ? 'Aucun signalement à traiter.' : 'Aucun signalement traité.',
              )
            else
              for (final g in groups) ...[_ReportCard(group: g), const SizedBox(height: 10)],
          ],
        ),
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.group});

  final List<ShopReport> group;

  @override
  Widget build(BuildContext context) {
    final r = group.first;
    return MarketCard(
      key: ValueKey('report-${r.id}'),
      onTap: () => context.push(AdminReportPage.routeFor(r.id)),
      leading: MarketThumb(
        path: r.productThumb,
        icon: r.productId == null ? Icons.storefront_outlined : Icons.image_outlined,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PeekName(
            r.title,
            type: r.productId == null ? PeekType.shop : PeekType.product,
            id: r.productId ?? r.shopId,
            maxLines: 2,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            r.productId == null
                ? 'Toute la boutique'
                : '${r.shopName}${r.productPrice == null ? '' : ', ${mmAmount(r.productPrice!)} F'}',
            style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              MmStatusPill(label: r.reason.label, kind: group.length > 1 ? MmPillKind.bad : MmPillKind.warn),
              if (group.length > 1)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MarketCount(group.length),
                    const SizedBox(width: 5),
                    const Text('signalements', style: TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
                  ],
                ),
              if (!r.isOpen) MmStatusPill(label: r.outcome),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            mmDateTime(r.handledAt ?? r.createdAt),
            style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
          ),
        ],
      ),
    );
  }
}

/// Traiter un signalement (maquette V1-A-TraiterSignalement).
class AdminReportPage extends ConsumerStatefulWidget {
  const AdminReportPage({super.key, required this.reportId});

  static const route = '/admin/signalements/:id';
  static String routeFor(String id) => '/admin/signalements/$id';

  final String reportId;

  @override
  ConsumerState<AdminReportPage> createState() => _AdminReportPageState();
}

class _AdminReportPageState extends ConsumerState<AdminReportPage> {
  final _reason = TextEditingController();
  ReportAction? _action;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _apply(List<ShopReport> group, ReportAction action) async {
    final reason = _reason.text.trim();
    if (action != ReportAction.dismiss && reason.isEmpty) {
      return setState(() => _error = 'Indiquez le motif envoyé au vendeur.');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(marketAdminRepositoryProvider)
          .handleReports(group, action, action == ReportAction.dismiss ? null : reason);
      if (!mounted) return;
      MmToast.show(context, switch (action) {
        ReportAction.removeProduct => 'Article retiré ; le vendeur est prévenu.',
        ReportAction.suspendShop => 'Boutique suspendue ; le vendeur est prévenu.',
        ReportAction.dismiss => 'Signalement classé sans suite.',
      }, kind: MmBannerKind.success);
      context.pop();
    } catch (e) {
      if (mounted) setState(() => _error = mmErrorMessage(e, 'Action impossible.'));
    } finally {
      // Même en cas d'échec : une partie du groupe a pu être classée.
      if (mounted) {
        ref
          ..invalidate(shopReportsProvider)
          ..invalidate(adminShopProvider)
          ..invalidate(consoleHeaderProvider);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('shops.read')) {
      return const MarketGate(
        title: 'Signalement',
        right: 'Voir les vendeurs et les signalements',
        allowed: false,
        child: SizedBox.shrink(),
      );
    }
    final data = ref.watch(shopReportsProvider(false));
    final all = data.value ?? const <ShopReport>[];
    final r = all.where((r) => r.id == widget.reportId).firstOrNull;
    final group = r == null
        ? const <ShopReport>[]
        : r.isOpen
        ? groupReports([...all.where((x) => x.isOpen)].reversed.toList()).firstWhere((g) => g.any((x) => x.id == r.id))
        : [r];
    final actions = [
      if (r?.productId != null) ReportAction.removeProduct,
      if (r != null && !r.shopIsPlatform) ReportAction.suspendShop,
      ReportAction.dismiss,
    ];
    final action = _action ?? actions.first;
    final canDecide = perms.contains('shops.manage') && (r?.isOpen ?? false);
    return Scaffold(
      appBar: AppBar(title: const Text('Signalement')),
      body: data.hasError && !data.hasValue
          ? MmErrorState(
              message: mmErrorMessage(data.error!, 'Chargement impossible.'),
              onRetry: () => ref.invalidate(shopReportsProvider),
            )
          : !data.hasValue
          ? const MmListSkeleton(rows: 4)
          : r == null
          ? const MmEmptyState(icon: Icons.outlined_flag, title: 'Ce signalement n’existe plus.')
          : ListView(
              padding: const EdgeInsets.all(MmSizes.pageGutter),
              children: [
                MmTile(
                  children: [
                    if (r.productId != null)
                      Row(
                        children: [
                          MarketThumb(path: r.productThumb, size: 92),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  r.productName ?? 'Article supprimé',
                                  style: const TextStyle(
                                    fontFamily: MmFonts.heading,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (r.productPrice != null)
                                  Text(
                                    '${mmAmount(r.productPrice!)} F',
                                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                                  ),
                                const SizedBox(height: 4),
                                MmStatusPill(
                                  label: r.productOnline ? 'En ligne' : 'Hors ligne',
                                  kind: r.productOnline ? MmPillKind.ok : MmPillKind.mute,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    MarketCard(
                      key: const ValueKey('report-shop'),
                      flat: true,
                      onTap: () => context.push(AdminShopPage.routeFor(r.shopId)),
                      leading: ShopLogo(name: r.shopName, size: 40),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.shopName, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(
                            r.shopVerified ? 'Boutique vérifiée' : 'Sans badge',
                            style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                MmTile(
                  title: 'Ce que disent les clients',
                  icon: Icons.chat_outlined,
                  children: [
                    for (final x in group)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: MmColors.surfaceMuted,
                          borderRadius: BorderRadius.circular(MmRadius.md),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(x.reason.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(x.details ?? 'Sans détail.'),
                            Text(
                              mmDateTime(x.createdAt),
                              style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (canDecide)
                  MmTile(
                    title: 'Décision',
                    icon: Icons.outlined_flag,
                    children: [
                      RadioGroup<ReportAction>(
                        groupValue: action,
                        onChanged: (v) => setState(() {
                          _action = v;
                          _error = null;
                        }),
                        child: Column(
                          children: [
                            for (final a in actions)
                              RadioListTile<ReportAction>(
                                key: ValueKey('action-${a.db}'),
                                value: a,
                                contentPadding: EdgeInsets.zero,
                                title: Text(a.label),
                                subtitle: a.hint == null ? null : Text(a.hint!),
                              ),
                          ],
                        ),
                      ),
                      if (action != ReportAction.dismiss)
                        MmTextField(
                          key: const ValueKey('report-reason'),
                          label: 'Motif envoyé au vendeur',
                          hint: 'Ex. Produit interdit sur BurkiBuy.',
                          controller: _reason,
                          maxLines: 3,
                          showLabelAbove: true,
                        ),
                      if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
                    ],
                  )
                else
                  MmTile(
                    title: 'Décision',
                    icon: Icons.outlined_flag,
                    children: [
                      Text(
                        r.isOpen
                            ? 'Votre rôle permet de lire les signalements, pas de décider.'
                            : '${r.outcome}, le ${mmDateTime(r.handledAt ?? r.createdAt)}.',
                      ),
                    ],
                  ),
              ],
            ),
      bottomNavigationBar: canDecide
          ? MmActionBar(
              children: [
                MmButton(
                  key: const ValueKey('report-apply'),
                  label: 'Appliquer',
                  loading: _busy,
                  onPressed: () => _apply(group, action),
                ),
              ],
            )
          : null,
    );
  }
}
