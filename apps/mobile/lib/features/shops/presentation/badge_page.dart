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
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../shops.dart';
import 'shop_widgets.dart';

/// Demande du badge « Boutique vérifiée » (maquette V1-M-Badge).
class BadgePage extends ConsumerWidget {
  const BadgePage({super.key});

  static const route = '/ma-boutique/badge';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(myShopProvider);
    final shop = mine.value;
    Widget page(Widget body) => Scaffold(
      appBar: AppBar(title: const Text('Boutique vérifiée')),
      body: body,
    );
    if (shop == null) {
      return page(
        mine.isLoading
            ? const MmListSkeleton(rows: 3, thumbnail: false)
            : MmErrorState(message: 'Chargement impossible.', onRetry: () => ref.invalidate(myShopProvider)),
      );
    }
    if (shop.verified) {
      return page(
        const MmEmptyState(
          icon: Icons.verified_outlined,
          title: 'Votre boutique est vérifiée',
          message: 'Le badge est affiché près de son nom.',
        ),
      );
    }
    if (shop.badgeStatus == 'pending') {
      return page(
        const MmEmptyState(
          icon: Icons.hourglass_top,
          title: 'Documents en cours de contrôle',
          message: 'BurkiBuy vous prévient dès que c’est fait. Vous pouvez vendre en attendant.',
        ),
      );
    }
    return _BadgeForm(shop: shop);
  }
}

class _BadgeForm extends ConsumerStatefulWidget {
  const _BadgeForm({required this.shop});

  final MyShop shop;

  @override
  ConsumerState<_BadgeForm> createState() => _BadgeFormState();
}

class _BadgeFormState extends ConsumerState<_BadgeForm> {
  late SellerType _type = widget.shop.type;
  final _docs = <ShopDocument, PickedPhoto>{};
  final _name = TextEditingController();
  final _rccm = TextEditingController();
  final _ifu = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _rccm.dispose();
    _ifu.dispose();
    super.dispose();
  }

  Future<void> _pick(ShopDocument d, String title) async {
    final p = await pickShopPhoto(context, ref, title);
    if (p != null && mounted) setState(() => _docs[d] = p);
  }

  /// Mêmes règles que le serveur, dites avant l'envoi des photos.
  String? _missing() {
    if (_type == SellerType.individual) {
      return _docs.containsKey(ShopDocument.idFront) ? null : 'Ajoutez la photo du recto de votre pièce d’identité.';
    }
    if (_name.text.trim().isEmpty) return 'Indiquez le nom de l’entreprise.';
    final rccm = _rccm.text.trim().isNotEmpty && _docs.containsKey(ShopDocument.rccm);
    final ifu = _ifu.text.trim().isNotEmpty && _docs.containsKey(ShopDocument.ifu);
    return rccm || ifu ? null : 'Ajoutez le numéro et la photo du RCCM ou de l’IFU.';
  }

  Future<void> _send() async {
    final missing = _missing();
    if (missing != null) return setState(() => _error = missing);
    setState(() {
      _busy = true;
      _error = null;
    });
    final company = _type == SellerType.company;
    final wanted = company
        ? const {ShopDocument.rccm, ShopDocument.ifu}
        : const {ShopDocument.idFront, ShopDocument.idBack};
    try {
      await ref
          .read(shopsRepositoryProvider)
          .requestBadge(
            widget.shop.id,
            type: _type,
            documents: {
              for (final e in _docs.entries)
                if (wanted.contains(e.key)) e.key: e.value,
            },
            legalName: company ? _name.text.trim() : null,
            rccm: company && _rccm.text.trim().isNotEmpty ? _rccm.text.trim() : null,
            ifu: company && _ifu.text.trim().isNotEmpty ? _ifu.text.trim() : null,
          );
      ref.invalidate(myShopProvider);
      if (!mounted) return;
      MmToast.show(context, 'Demande envoyée. BurkiBuy contrôle vos documents.', kind: MmBannerKind.success);
      context.pop();
    } on CatalogFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const gap = SizedBox(height: MmSpace.s4);
    Widget doc(ShopDocument d, String title) =>
        DocumentRow(document: d, title: title, photo: _docs[d], onTap: _busy ? null : () => _pick(d, title));
    return Scaffold(
      appBar: AppBar(title: const Text('Boutique vérifiée')),
      body: ListView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        children: [
          MmTile(
            children: [
              Row(
                children: [
                  const Icon(Icons.verified_outlined, size: 48, color: MmColors.primary),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Un badge près de votre nom', style: text.titleMedium),
                        const Text(
                          'BurkiBuy contrôle vos documents. Sans badge, vous pouvez vendre quand même.',
                          style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (widget.shop.badgeStatus == 'rejected') ...[
            gap,
            MmBanner(
              kind: MmBannerKind.warning,
              title: 'Demande précédente refusée',
              message: widget.shop.badgeReason ?? 'Envoyez de nouveaux documents.',
            ),
          ],
          gap,
          SellerTypeChoice(
            value: _type,
            hints: const {SellerType.individual: 'Pièce d’identité', SellerType.company: 'RCCM ou IFU'},
            onChanged: (t) => setState(() {
              _type = t;
              _error = null;
            }),
          ),
          gap,
          if (_type == SellerType.individual)
            MmTile(
              title: 'Votre pièce d’identité',
              icon: Icons.badge_outlined,
              children: [
                doc(ShopDocument.idFront, 'Recto'),
                doc(ShopDocument.idBack, 'Verso'),
                const Text(
                  'Photo nette, bords visibles, sans reflet. Le nom doit être celui de votre compte.',
                  style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                ),
              ],
            )
          else
            MmTile(
              title: 'Votre entreprise',
              icon: Icons.business_outlined,
              children: [
                MmTextField(
                  key: const ValueKey('legal-name'),
                  label: 'Nom de l’entreprise',
                  controller: _name,
                  hint: '',
                  showLabelAbove: true,
                ),
                MmTextField(
                  key: const ValueKey('badge-rccm'),
                  label: 'Numéro RCCM',
                  controller: _rccm,
                  hint: '',
                  showLabelAbove: true,
                ),
                doc(ShopDocument.rccm, 'Photo du RCCM'),
                MmTextField(
                  key: const ValueKey('badge-ifu'),
                  label: 'Numéro IFU',
                  controller: _ifu,
                  hint: '',
                  showLabelAbove: true,
                ),
                doc(ShopDocument.ifu, 'Photo de l’IFU'),
                const Text(
                  'Un seul des deux suffit : RCCM ou IFU.',
                  style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                ),
              ],
            ),
          gap,
          const MmTile(
            children: [
              ShopNote(
                icon: Icons.lock_outline,
                text:
                    'Vos documents restent privés. Seules les personnes de BurkiBuy chargées du contrôle peuvent les '
                    'ouvrir. Ils sont gardés tant que votre boutique est sur BurkiBuy.',
              ),
              ShopNote(
                icon: Icons.account_balance_wallet_outlined,
                text: 'Une pièce d’identité est demandée avant votre premier retrait d’argent, même sans badge.',
              ),
            ],
          ),
          if (_error != null) ...[gap, MmBanner(kind: MmBannerKind.error, message: _error!)],
        ],
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          MmButton(
            key: const ValueKey('send-badge'),
            label: 'Envoyer ma demande',
            loading: _busy,
            onPressed: _busy ? null : _send,
          ),
        ],
      ),
    );
  }
}

/// Photo à ajouter ou à refaire (badge, premier versement).
class DocumentRow extends StatelessWidget {
  const DocumentRow({super.key, required this.document, required this.title, required this.photo, required this.onTap});

  final ShopDocument document;
  final String title;
  final PickedPhoto? photo;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final done = photo != null;
    return Material(
      color: done ? MmColors.iconTint : MmColors.fieldOnTile,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MmRadius.lg),
        side: BorderSide(color: done ? MmColors.primary : MmColors.disabled),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('doc-${document.db}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              if (done)
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.memory(photo!.bytes, width: 48, height: 36, fit: BoxFit.cover),
                )
              else
                const Icon(Icons.photo_camera_outlined, color: MmColors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      done ? 'Photo ajoutée' : 'Prendre une photo ou choisir un fichier',
                      style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
                    ),
                  ],
                ),
              ),
              if (done)
                const Text(
                  'Refaire',
                  style: TextStyle(
                    color: MmColors.primary,
                    fontWeight: FontWeight.w600,
                    decoration: TextDecoration.underline,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
