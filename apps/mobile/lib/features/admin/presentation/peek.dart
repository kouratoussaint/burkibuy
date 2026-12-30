import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/presentation/admin/admin_product_editor_page.dart';
import '../../catalog/presentation/shop/product_page.dart';
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../../customers/presentation/admin_customer_page.dart';
import '../../orders/presentation/admin/admin_order_page.dart';
import '../../orders/presentation/order_detail_page.dart' show OrderDetailPage;
import '../../orders/presentation/order_parts.dart' show mmF;
import '../../shops/admin/admin_shops_pages.dart';
import '../../shops/presentation/public_shop_page.dart';
import '../../shops/presentation/seller_order_page.dart';
import '../../shops/presentation/shop_widgets.dart' show ShopLogo;
import 'peek_panels.dart';

/// Aperçu sur appui, partout (B88) : article, boutique, commande ou client. Le nom souligné ouvre une carte sous la
/// ligne ([PeekScope]), ou en bas de l'écran quand la ligne n'a pas la place ([showPeek]). La base décide de ce que
/// chaque côté peut voir.
enum PeekType { product, shop, order, customer }

enum PeekSide { team, shop, client }

typedef PeekKey = ({PeekType type, String id, PeekSide side});

final peekProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, PeekKey>((ref, k) async {
  final client = ref.watch(supabaseClientProvider);
  try {
    return await client.rpc<Map<String, dynamic>?>(
      'peek',
      params: {'p_kind': k.type.name, 'p_id': k.id, 'p_side': k.side.name},
    );
  } catch (e) {
    throw mapCatalogError(e);
  }
}, retry: (_, _) => null);

class _Scope extends InheritedWidget {
  const _Scope({required this.state, required this.open, required super.child});

  final _PeekScopeState state;
  final PeekKey? open;

  @override
  bool updateShouldNotify(_Scope old) => old.open != open;
}

/// Entoure une ligne : les [PeekName] qu'elle contient ouvrent leur carte dessous.
class PeekScope extends StatefulWidget {
  const PeekScope({super.key, required this.child, this.padding = EdgeInsets.zero});

  final Widget child;

  /// Marge autour de la carte, quand la ligne touche les bords.
  final EdgeInsets padding;

  @override
  State<PeekScope> createState() => _PeekScopeState();
}

class _PeekScopeState extends State<PeekScope> {
  PeekKey? _open;

  void toggle(PeekKey k) => setState(() => _open = _open == k ? null : k);

  @override
  Widget build(BuildContext context) => _Scope(
    state: this,
    open: _open,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.child,
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: _open == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: widget.padding,
                  child: PeekPanel(target: _open!, onClose: () => setState(() => _open = null)),
                ),
        ),
      ],
    ),
  );
}

/// Carte en bas de l'écran.
Future<void> showPeek(BuildContext context, PeekType type, String id, {PeekSide side = PeekSide.client}) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: MmColors.tile,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: PeekPanel(
            target: (type: type, id: id, side: side),
            onClose: () => Navigator.pop(sheet),
            // La page s'ouvre à la place de la feuille.
            onOpen: (route) {
              Navigator.pop(sheet);
              context.push(route);
            },
          ),
        ),
      ),
    );

/// Nom souligné qui ouvre l'aperçu. Sans [id], simple texte.
class PeekName extends StatelessWidget {
  const PeekName(
    this.label, {
    super.key,
    required this.type,
    required this.id,
    this.side = PeekSide.team,
    this.style,
    this.maxLines = 1,
  });

  final String label;
  final PeekType type;
  final String? id;
  final PeekSide side;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final base = style ?? const TextStyle(fontWeight: FontWeight.w600);
    if (id == null) return Text(label, maxLines: maxLines, overflow: TextOverflow.ellipsis, style: base);
    final PeekKey k = (type: type, id: id!, side: side);
    final scope = context.dependOnInheritedWidgetOfExactType<_Scope>();
    final open = scope?.open == k;
    return Semantics(
      button: true,
      hint: 'Aperçu',
      child: InkWell(
        key: ValueKey('peek-${type.name}-$id'),
        borderRadius: BorderRadius.circular(6),
        onTap: () => scope == null ? showPeek(context, type, id!, side: side) : scope.state.toggle(k),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            label,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: base.copyWith(
              decoration: TextDecoration.underline,
              decorationColor: base.color ?? MmColors.inkMuted,
              decorationStyle: TextDecorationStyle.dotted,
              backgroundColor: open ? MmColors.iconTint : null,
            ),
          ),
        ),
      ),
    );
  }
}

class PeekPanel extends ConsumerWidget {
  const PeekPanel({super.key, required this.target, required this.onClose, this.onOpen});

  final PeekKey target;
  final VoidCallback onClose;
  final ValueChanged<String>? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(peekProvider(target));
    void go(String route) => onOpen == null ? context.push(route) : onOpen!(route);
    final team = target.side == PeekSide.team;
    final mine = target.side == PeekSide.shop;
    return switch (v) {
      AsyncData(:final value?) => switch (target.type) {
        PeekType.customer => CustomerPeekPanel(
          c: value,
          canOpen: team && value['can_open'] == true,
          onClose: onClose,
          onOpen: () => go(AdminCustomerPage.routeFor(value['id'] as String)),
        ),
        PeekType.order => OrderPeekPanel(
          o: value,
          number: value['number'] as String? ?? '',
          canOpen: value['can_open'] == true,
          onClose: onClose,
          onOpen: () => go(
            team
                ? AdminOrderPage.routeFor(target.id)
                : mine
                ? SellerOrderPage.routeFor(target.id)
                : OrderDetailPage.routeFor(target.id),
          ),
        ),
        PeekType.product => _ProductPanel(
          p: value,
          onClose: onClose,
          onOpen: (team || mine) && value['can_open'] != true || (!team && !mine && value['online'] != true)
              ? null
              : () => go(
                  team
                      ? AdminProductEditorPage.routeFor(target.id)
                      : mine
                      ? AdminProductEditorPage.sellerRouteFor(target.id)
                      : ProductPage.routeFor(target.id),
                ),
          openLabel: team || mine ? 'Ouvrir la fiche' : 'Voir l’article',
        ),
        PeekType.shop => _ShopPanel(
          s: value,
          onClose: onClose,
          onOpen: team && value['can_open'] != true
              ? null
              : () => go(
                  team ? AdminShopPage.routeFor(value['id'] as String) : PublicShopPage.routeFor(value['id'] as String),
                ),
          openLabel: team ? 'Fiche boutique' : 'Voir la boutique',
        ),
      },
      AsyncData() => PeekMessage(switch (target.type) {
        PeekType.product => 'Cet article n’est plus en vente.',
        PeekType.shop => 'Cette boutique n’est plus ouverte.',
        PeekType.order => 'Commande introuvable.',
        PeekType.customer => 'Client introuvable.',
      }),
      AsyncError(:final error) => PeekMessage(mmErrorMessage(error, 'Aperçu indisponible.')),
      _ => const PeekLoading(),
    };
  }
}

String _rate(Map<String, dynamic> j) {
  final r = (j['rating'] as num?)?.toDouble();
  final n = (j['reviews'] as num? ?? 0).toInt();
  return r == null || n == 0 ? 'Aucun' : '${r.toStringAsFixed(1).replaceAll('.', ',')} ($n)';
}

class _ProductPanel extends StatelessWidget {
  const _ProductPanel({required this.p, required this.onClose, required this.onOpen, required this.openLabel});

  final Map<String, dynamic> p;
  final VoidCallback onClose;
  final VoidCallback? onOpen;
  final String openLabel;

  @override
  Widget build(BuildContext context) {
    final price = (p['price_fcfa'] as num?)?.toInt();
    final regular = (p['regular_fcfa'] as num?)?.toInt();
    final promo = price != null && regular != null && price < regular;
    final staff = p.containsKey('stock');
    return PeekCard(
      key: const ValueKey('panel-product'),
      onClose: onClose,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox.square(
          dimension: 64,
          child: ColoredBox(
            color: MmColors.tile,
            child: CatalogImage(path: p['thumb'] as String?, decodeWidth: 200, fit: BoxFit.contain),
          ),
        ),
      ),
      title: p['name'] as String? ?? 'Article',
      subtitle: [?p['shop'] as String?, ?p['city'] as String?].join(', '),
      extra: price == null
          ? null
          : Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${p['varies'] == true ? 'Dès ' : ''}${mmF(price)}',
                  style: TextStyle(fontWeight: FontWeight.w700, color: promo ? MmColors.error : MmColors.ink),
                ),
                if (promo)
                  Text(
                    mmF(regular),
                    style: const TextStyle(
                      fontSize: 13,
                      color: MmColors.inkMuted,
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
              ],
            ),
      figures: staff
          ? [('Stock', '${p['stock'] ?? '—'}'), ('Vendus', '${p['sold'] ?? 0}'), ('Avis', _rate(p))]
          : [('Avis', _rate(p)), ('Stock', p['in_stock'] == true ? 'Disponible' : 'Épuisé')],
      actions: [if (onOpen != null) PeekButton(openLabel, Icons.shopping_bag_outlined, onOpen!)],
    );
  }
}

class _ShopPanel extends StatelessWidget {
  const _ShopPanel({required this.s, required this.onClose, required this.onOpen, required this.openLabel});

  final Map<String, dynamic> s;
  final VoidCallback onClose;
  final VoidCallback? onOpen;
  final String openLabel;

  @override
  Widget build(BuildContext context) {
    final since = DateTime.tryParse(s['created_at'] as String? ?? '');
    final suspended = s['status'] != null && s['status'] != 'open';
    return PeekCard(
      key: const ValueKey('panel-shop'),
      onClose: onClose,
      leading: ShopLogo(name: s['name'] as String? ?? '', path: s['logo_path'] as String?, size: 48),
      title: s['name'] as String? ?? 'Boutique',
      subtitle: [?s['city'] as String?, if (since != null) 'depuis le ${mmDate(since)}'].join(', '),
      extra: suspended
          ? const Align(
              alignment: Alignment.centerLeft,
              child: MmStatusPill(label: 'Suspendue', kind: MmPillKind.bad),
            )
          : s['verified'] == true
          ? const Align(
              alignment: Alignment.centerLeft,
              child: MmStatusPill(label: 'Boutique vérifiée', kind: MmPillKind.ok, icon: Icons.verified_outlined),
            )
          : null,
      figures: [('Articles', '${s['products'] ?? 0}'), ('Vendus', '${s['sold'] ?? 0}'), ('Avis', _rate(s))],
      actions: [if (onOpen != null) PeekButton(openLabel, Icons.storefront_outlined, onOpen!)],
    );
  }
}
