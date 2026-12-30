import '../../admin/presentation/peek.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_image_viewer.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../admin/data/console_repository.dart' show consoleHeaderProvider;
import '../presentation/shop_widgets.dart';
import '../shops.dart';
import 'market_admin.dart';
import 'market_widgets.dart';

const _right = 'Ouvrir les pièces, donner le badge';

/// Demandes de vérification (maquette V1-A-DemandesDeBadge).
class AdminBadgesPage extends ConsumerWidget {
  const AdminBadgesPage({super.key});

  static const route = '/admin/badges';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('shops.verify')) {
      return const MarketGate(
        title: 'Demandes de vérification',
        right: _right,
        allowed: false,
        child: SizedBox.shrink(),
      );
    }
    final list = ref.watch(badgeRequestsProvider);
    final items = list.value ?? const <BadgeRequest>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Demandes de vérification')),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () async => ref.invalidate(badgeRequestsProvider),
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            if (list.hasError && !list.hasValue)
              MmErrorState(
                message: mmErrorMessage(list.error!, 'Chargement impossible.'),
                onRetry: () => ref.invalidate(badgeRequestsProvider),
              )
            else if (!list.hasValue)
              const MmListSkeleton(rows: 3, padding: EdgeInsets.zero)
            else if (items.isEmpty)
              const MmEmptyState(icon: Icons.verified_outlined, title: 'Aucune demande de vérification à contrôler.')
            else ...[
              const Text('Les plus anciennes d’abord', style: TextStyle(fontSize: 13, color: MmColors.inkMuted)),
              const SizedBox(height: 10),
              for (final b in items) ...[
                MarketCard(
                  key: ValueKey('badge-${b.id}'),
                  onTap: () => context.push(AdminBadgePage.routeFor(b.id)),
                  leading: ShopLogo(name: b.shopName),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PeekName(
                        b.shopName,
                        type: PeekType.shop,
                        id: b.shopId,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        [?b.ownerName, b.city].join(', '),
                        style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          MmStatusPill(label: b.type.label),
                          Text(
                            mmDateTime(b.createdAt),
                            style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],
              const ShopNote(
                icon: Icons.lock_outline,
                text: 'Les documents restent privés. Chaque ouverture est inscrite au journal des opérations.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Contrôler une demande (maquette V1-A-ControlerBadge) : pièces, vérifications, décision.
class AdminBadgePage extends ConsumerStatefulWidget {
  const AdminBadgePage({super.key, required this.requestId});

  static const route = '/admin/badges/:id';
  static String routeFor(String id) => '/admin/badges/$id';

  final String requestId;

  @override
  ConsumerState<AdminBadgePage> createState() => _AdminBadgePageState();
}

class _AdminBadgePageState extends ConsumerState<AdminBadgePage> {
  static const _checks = {
    SellerType.individual: ['Le nom est celui du compte', 'Le document est lisible', 'Il est en cours de validité'],
    SellerType.company: [
      'Le nom est celui de l’entreprise',
      'Le numéro est celui du document',
      'Le document est lisible',
    ],
  };
  final _reason = TextEditingController();
  final _done = <String>{};
  bool _busy = false;
  String? _opening;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _openDocument(({String id, ShopDocument kind}) d) async {
    setState(() => _opening = d.id);
    try {
      final url = await ref.read(marketAdminRepositoryProvider).openDocument(d.id);
      if (mounted) await showMmImageViewer(context, url: url, title: _documentLabel(d.kind));
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Document indisponible.'), kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  Future<void> _decide(BadgeRequest b, {required bool approve}) async {
    final reason = _reason.text.trim();
    if (!approve && reason.isEmpty) return setState(() => _error = 'Indiquez le motif du refus.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(marketAdminRepositoryProvider)
          .decideBadge(b.id, approve: approve, reason: approve ? null : reason);
      if (!mounted) return;
      ref
        ..invalidate(badgeRequestsProvider)
        ..invalidate(adminShopProvider)
        ..invalidate(consoleHeaderProvider);
      MmToast.show(
        context,
        approve ? '« ${b.shopName} » a reçu son badge.' : 'Demande refusée ; le vendeur est prévenu.',
        kind: MmBannerKind.success,
      );
      context.pop();
    } catch (e) {
      if (mounted) setState(() => _error = mmErrorMessage(e, 'Action impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('shops.verify')) {
      return const MarketGate(title: 'Contrôler le badge', right: _right, allowed: false, child: SizedBox.shrink());
    }
    final list = ref.watch(badgeRequestsProvider);
    final b = list.value?.where((b) => b.id == widget.requestId).firstOrNull;
    final checks = b == null ? const <String>[] : _checks[b.type]!;
    return Scaffold(
      appBar: AppBar(title: const Text('Contrôler le badge')),
      body: list.hasError && !list.hasValue
          ? MmErrorState(
              message: mmErrorMessage(list.error!, 'Chargement impossible.'),
              onRetry: () => ref.invalidate(badgeRequestsProvider),
            )
          : !list.hasValue
          ? const MmListSkeleton(rows: 4)
          : b == null
          ? const MmEmptyState(icon: Icons.verified_outlined, title: 'Cette demande est déjà traitée.')
          : ListView(
              padding: const EdgeInsets.all(MmSizes.pageGutter),
              children: [
                MarketHero(
                  leading: ShopLogo(name: b.shopName),
                  title: b.shopName,
                  subtitle: 'Demande du ${mmDateTime(b.createdAt)}',
                  trailing: MmStatusPill(label: b.type.label),
                ),
                const SizedBox(height: 12),
                MmTile(
                  children: [
                    MarketLine('Nom du compte', b.ownerName ?? 'Non renseigné'),
                    if (b.whatsapp != null) MarketLine('WhatsApp', marketPhone(b.whatsapp!)),
                    MarketLine('Ville', b.city),
                    if (b.legalName != null) MarketLine('Entreprise', b.legalName!),
                    if (b.rccm != null) MarketLine('RCCM', b.rccm!),
                    if (b.ifu != null) MarketLine('IFU', b.ifu!),
                  ],
                ),
                const SizedBox(height: 12),
                MmTile(
                  title: b.type == SellerType.company ? 'Documents de l’entreprise' : 'Pièce d’identité',
                  icon: Icons.badge_outlined,
                  children: [
                    Row(
                      spacing: 10,
                      children: [
                        for (final d in b.documents)
                          Expanded(
                            child: _DocumentButton(
                              key: ValueKey('document-${d.kind.db}'),
                              label: _documentLabel(d.kind),
                              loading: _opening == d.id,
                              onTap: _opening == null ? () => _openDocument(d) : null,
                            ),
                          ),
                      ],
                    ),
                    ShopNote(
                      icon: Icons.lock_outline,
                      text:
                          'Document privé, lisible ${b.documentMinutes} minute${b.documentMinutes > 1 ? 's' : ''}. '
                          'L’ouverture est inscrite au journal.',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                MmTile(
                  title: 'À contrôler',
                  icon: Icons.checklist,
                  children: [
                    Column(
                      children: [
                        for (final c in checks)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(c),
                            value: _done.contains(c),
                            onChanged: (v) => setState(() => (v ?? false) ? _done.add(c) : _done.remove(c)),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                MmTile(
                  children: [
                    MmTextField(
                      key: const ValueKey('badge-reason'),
                      label: 'Motif, si vous refusez',
                      hint: 'Ex. la photo du verso est floue',
                      controller: _reason,
                      maxLines: 3,
                      showLabelAbove: true,
                    ),
                    if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
                  ],
                ),
              ],
            ),
      bottomNavigationBar: b == null
          ? null
          : MmActionBar(
              children: [
                Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      flex: 2,
                      child: MmButton(
                        key: const ValueKey('badge-refuse'),
                        label: 'Refuser',
                        variant: MmButtonVariant.danger,
                        onPressed: _busy ? null : () => _decide(b, approve: false),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: MmButton(
                        key: const ValueKey('badge-approve'),
                        label: 'Donner le badge',
                        onPressed: _busy || _done.length < checks.length ? null : () => _decide(b, approve: true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

String _documentLabel(ShopDocument d) => switch (d) {
  ShopDocument.idFront => 'Recto',
  ShopDocument.idBack => 'Verso',
  ShopDocument.rccm => 'RCCM',
  ShopDocument.ifu => 'IFU',
};

class _DocumentButton extends StatelessWidget {
  const _DocumentButton({super.key, required this.label, required this.loading, required this.onTap});

  final String label;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: MmColors.surfaceMuted,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(MmRadius.lg),
      side: const BorderSide(color: MmColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 120,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (loading)
              const SizedBox.square(dimension: 26, child: CircularProgressIndicator(color: MmColors.primary))
            else
              const Icon(Icons.visibility_outlined, size: 26, color: MmColors.primary),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
            const Text('Ouvrir', style: TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
          ],
        ),
      ),
    ),
  );
}
