import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_text_field.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../auth/presentation/guest_widgets.dart' show requireAccount;
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../catalog/presentation/shop/shop_providers.dart' show shopCatalogProvider;
import '../shops.dart';
import 'shop_widgets.dart';

/// Signaler demande un compte (le vendeur ne saura pas qui a signalé).
Future<void> openReport(BuildContext context, WidgetRef ref, String shopId, {String? productId}) async {
  if (!await requireAccount(context, ref, 'Pour signaler une boutique ou un article')) return;
  if (context.mounted) await context.push(ReportPage.routeFor(shopId, productId: productId));
}

/// « Signaler » une boutique ou un article (maquette V1-M-Signaler).
class ReportPage extends ConsumerStatefulWidget {
  const ReportPage({super.key, required this.shopId, this.productId});

  static const route = '/signaler/:id';
  static String routeFor(String shopId, {String? productId}) =>
      '/signaler/$shopId${productId == null ? '' : '?article=$productId'}';

  final String shopId;
  final String? productId;

  @override
  ConsumerState<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends ConsumerState<ReportPage> {
  ReportReason? _reason;
  final _details = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null) return setState(() => _error = 'Choisissez un motif.');
    final details = _details.text.trim();
    if (reason == ReportReason.other && details.isEmpty) return setState(() => _error = 'Décrivez le problème.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(shopsRepositoryProvider)
          .report(widget.shopId, reason, details: details.isEmpty ? null : details, productId: widget.productId);
      if (!mounted) return;
      MmToast.show(context, 'Merci. BurkiBuy va regarder.', kind: MmBannerKind.success);
      context.pop();
    } on CatalogFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.productId == null
        ? null
        : ref.watch(shopCatalogProvider).value?.products.where((p) => p.id == widget.productId).firstOrNull;
    final shop = ref.watch(shopSellerProvider(widget.shopId)).value ?? product?.seller;
    return Scaffold(
      appBar: AppBar(title: const Text('Signaler')),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          if (shop == null)
            const MmSkeleton(height: 72, radius: 16)
          else
            MmTile(
              children: [
                Row(
                  children: [
                    ShopLogo(name: shop.name, path: shop.logoPath),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            product?.name ?? shop.name,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                          ),
                          Text(
                            product == null ? shop.city : 'Vendu par ${shop.name}',
                            style: const TextStyle(color: MmColors.inkMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          const SizedBox(height: MmSpace.s4),
          MmTile(
            title: 'Quel est le problème ?',
            icon: Icons.outlined_flag,
            children: [
              RadioGroup<ReportReason>(
                groupValue: _reason,
                onChanged: (v) => setState(() {
                  _reason = v;
                  _error = null;
                }),
                child: Column(
                  spacing: 8,
                  children: [
                    for (final r in ReportReason.values)
                      Material(
                        color: _reason == r ? MmColors.iconTint : MmColors.tile,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(MmRadius.lg),
                          side: BorderSide(color: _reason == r ? MmColors.primary : MmColors.border),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: RadioListTile<ReportReason>(
                          key: ValueKey('reason-${r.name}'),
                          value: r,
                          dense: true,
                          activeColor: MmColors.primary,
                          title: Text(r.label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                          subtitle: Text(r.hint, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: MmSpace.s4),
          MmTile(
            children: [
              MmTextField(
                key: const ValueKey('report-details'),
                label: _reason == ReportReason.other ? 'Détails' : 'Détails (facultatif)',
                hint: 'Ce que vous avez vu',
                controller: _details,
                maxLines: 3,
                showLabelAbove: true,
              ),
              const ShopNote(icon: Icons.lock_outline, text: 'Le vendeur ne saura pas qui a fait le signalement.'),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: MmSpace.s4),
            MmBanner(kind: MmBannerKind.error, message: _error!),
          ],
        ],
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          MmButton(
            key: const ValueKey('send-report'),
            label: 'Envoyer le signalement',
            loading: _busy,
            onPressed: _busy ? null : _send,
          ),
        ],
      ),
    );
  }
}
