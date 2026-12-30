import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/date_time.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../catalog/presentation/shop/shop_widgets.dart' show CatalogImage;
import '../../customers/presentation/admin_customer_page.dart';
import '../../customers/presentation/admin_customers_page.dart' show shortDate;
import '../../orders/data/orders_repository.dart' show PaymentMethod;
import '../../orders/presentation/admin/admin_order_page.dart';
import '../../orders/presentation/admin/admin_orders_page.dart' show StaffStatusBadge;
import '../../orders/presentation/admin/console_v3_widgets.dart' show InitialsAvatar;
import '../../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import '../../pricing/data/pricing_repository.dart' show fcfa;

/// Aperçus « client » et « commande » (D106) : la carte rapide des avis (P2-A), disponible partout où l'équipe voit
/// un client ou une commande. Un appui sur le nom ou le numéro ouvre la carte sous la ligne ; un second la ferme.

class PeekRepository {
  PeekRepository(this._client);

  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on PostgrestException catch (e) {
      if (const {'22023', '42501'}.contains(e.code)) throw CatalogFailure(e.message);
      throw mapCatalogError(e);
    } catch (e) {
      if (e is CatalogFailure) rethrow;
      throw mapCatalogError(e);
    }
  }

  Future<Map<String, dynamic>?> customer({String? userId, String? orderId}) => _guard(
    () =>
        _client.rpc<Map<String, dynamic>?>('admin_customer_peek', params: {'p_user_id': userId, 'p_order_id': orderId}),
  );

  Future<Map<String, dynamic>?> order(String orderId) =>
      _guard(() => _client.rpc<Map<String, dynamic>?>('admin_order_peek', params: {'p_order_id': orderId}));
}

final peekRepositoryProvider = Provider<PeekRepository>((ref) => PeekRepository(ref.watch(supabaseClientProvider)));

final customerPeekProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>?, ({String? userId, String? orderId})>(
      (ref, k) => ref.watch(peekRepositoryProvider).customer(userId: k.userId, orderId: k.orderId),
    );

final orderPeekProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, String>(
  (ref, id) => ref.watch(peekRepositoryProvider).order(id),
);

enum PeekKind { customer, order }

/// Lien souligné qui ouvre une carte d'aperçu (style des avis clients).
class PeekLink extends StatelessWidget {
  const PeekLink({super.key, required this.label, required this.icon, required this.open, required this.onTap});

  final String label;
  final IconData icon;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(8),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: MmColors.inkMuted),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1D4ED8),
                decoration: TextDecoration.underline,
                decorationColor: const Color(0xFF1D4ED8),
                backgroundColor: open ? const Color(0xFFE8F0FE) : null,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Liens « client » et « commande » d'une ligne, avec la carte qui s'ouvre dessous. Le client se retrouve par son id
/// ou par la commande. `trailing` reste à droite des liens (bouton de la ligne).
class PeekLinks extends ConsumerStatefulWidget {
  const PeekLinks({
    super.key,
    this.customerName,
    this.customerId,
    this.orderId,
    this.orderNumber,
    this.trailing,
    this.leading,
    this.subtitle,
  });

  /// Avant les liens (initiales), et ligne grise sous les liens.
  final Widget? leading;
  final String? subtitle;

  final String? customerName;
  final String? customerId;
  final String? orderId;
  final String? orderNumber;
  final Widget? trailing;

  @override
  ConsumerState<PeekLinks> createState() => _PeekLinksState();
}

class _PeekLinksState extends ConsumerState<PeekLinks> {
  PeekKind? _open;

  void _toggle(PeekKind k) => setState(() => _open = _open == k ? null : k);

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    final w = widget;
    final hasCustomer = w.customerId != null || w.orderId != null;
    final key = w.customerId ?? w.orderId ?? '';
    Widget panel() {
      switch (_open) {
        case PeekKind.customer:
          final v = ref.watch(
            customerPeekProvider((userId: w.customerId, orderId: w.customerId == null ? w.orderId : null)),
          );
          return switch (v) {
            AsyncData(:final value?) => CustomerPeekPanel(
              c: value,
              fallbackName: w.customerName,
              canOpen: perms.contains('customers.read'),
              onClose: () => _toggle(PeekKind.customer),
            ),
            AsyncError() || AsyncData() => const PeekMessage('Client introuvable.'),
            _ => const PeekLoading(),
          };
        case PeekKind.order:
          final v = ref.watch(orderPeekProvider(w.orderId!));
          return switch (v) {
            AsyncData(:final value?) => OrderPeekPanel(
              o: value,
              number: value['number'] as String? ?? w.orderNumber ?? 'Commande',
              canOpen: perms.contains('orders.read'),
              onClose: () => _toggle(PeekKind.order),
            ),
            AsyncError() || AsyncData() => const PeekMessage('Commande introuvable.'),
            _ => const PeekLoading(),
          };
        case null:
          return const SizedBox(width: double.infinity);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (w.leading != null) ...[w.leading!, const SizedBox(width: 10)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (hasCustomer)
                        Flexible(
                          child: PeekLink(
                            key: ValueKey('peek-customer-$key'),
                            label: w.customerName ?? 'Client',
                            icon: Icons.person_outline,
                            open: _open == PeekKind.customer,
                            onTap: () => _toggle(PeekKind.customer),
                          ),
                        ),
                      if (hasCustomer && w.orderId != null) const SizedBox(width: 10),
                      if (w.orderId != null)
                        PeekLink(
                          key: ValueKey('peek-order-${w.orderId}'),
                          label: w.orderNumber ?? 'Commande',
                          icon: Icons.inventory_2_outlined,
                          open: _open == PeekKind.order,
                          onTap: () => _toggle(PeekKind.order),
                        ),
                    ],
                  ),
                  if (w.subtitle != null)
                    Text(w.subtitle!, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
                ],
              ),
            ),
            ?w.trailing,
          ],
        ),
        AnimatedSize(duration: const Duration(milliseconds: 200), alignment: Alignment.topCenter, child: panel()),
      ],
    );
  }
}

class PeekLoading extends StatelessWidget {
  const PeekLoading({super.key});

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 10),
    height: 96,
    decoration: BoxDecoration(color: const Color(0xFFF3F4F6), borderRadius: BorderRadius.circular(12)),
    child: const Center(
      child: SizedBox.square(
        dimension: 22,
        child: CircularProgressIndicator(strokeWidth: 2.5, color: MmColors.primary),
      ),
    ),
  );
}

class PeekMessage extends StatelessWidget {
  const PeekMessage(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(text, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
  );
}

Widget _mini(String label, String value) => Expanded(
  child: Container(
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(10)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(label, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w700, fontSize: 15),
          ),
        ),
      ],
    ),
  ),
);

Widget _panelButton(
  String label,
  IconData icon,
  VoidCallback onTap, {
  Color bg = MmColors.tile,
  Color fg = MmColors.ink,
}) => Expanded(
  child: Material(
    color: bg,
    borderRadius: BorderRadius.circular(999),
    child: InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: SizedBox(
        height: 40,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: fg),
            ),
          ],
        ),
      ),
    ),
  ),
);

class CustomerPeekPanel extends ConsumerWidget {
  const CustomerPeekPanel({
    super.key,
    required this.c,
    this.fallbackName,
    required this.canOpen,
    required this.onClose,
    this.onOpen,
  });

  final Map<String, dynamic> c;
  final String? fallbackName;
  final bool canOpen;
  final VoidCallback onClose;

  /// Par défaut : la page de la console.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = (c['stats'] as Map?) ?? const {};
    final name = c['name'] as String? ?? fallbackName ?? 'Client';
    final since = DateTime.tryParse(c['since'] as String? ?? '');
    final wa = c['whatsapp'] as String?;
    return Container(
      key: const ValueKey('panel-customer'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFE8F0FE), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              InitialsAvatar(name: name),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      [
                        ?c['city'] as String?,
                        if (since != null) 'client depuis ${shortDate(since.toLocal())}',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                    ),
                  ],
                ),
              ),
              IconButton(tooltip: 'Fermer', onPressed: onClose, icon: const Icon(Icons.close, size: 20)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _mini('Commandes', '${stats['orders_count'] ?? 0}'),
              const SizedBox(width: 6),
              _mini('Commandé', fcfa((stats['ordered_fcfa'] as num? ?? 0).toInt())),
              const SizedBox(width: 6),
              _mini('Avis', '${c['reviews_count'] ?? 0}'),
            ],
          ),
          if (wa != null || canOpen) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (wa != null)
                  _panelButton(
                    'WhatsApp',
                    Icons.chat,
                    () => ref.read(externalLinkLauncherProvider)(Uri.https('wa.me', '/${wa.replaceAll('+', '')}')),
                    bg: const Color(0xFF25D366),
                    fg: Colors.white,
                  ),
                if (wa != null && canOpen) const SizedBox(width: 8),
                if (canOpen && c['id'] != null)
                  _panelButton(
                    'Fiche client',
                    Icons.person_outline,
                    onOpen ?? () => context.push(AdminCustomerPage.routeFor(c['id'] as String)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class OrderPeekPanel extends StatelessWidget {
  const OrderPeekPanel({
    super.key,
    required this.o,
    required this.number,
    required this.canOpen,
    required this.onClose,
    this.onOpen,
  });

  final Map<String, dynamic> o;
  final String number;
  final bool canOpen;
  final VoidCallback onClose;

  /// Par défaut : la page de la console.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final created = DateTime.tryParse(o['created_at'] as String? ?? '');
    final total = (o['total_fcfa'] as num? ?? 0).toInt();
    final due = (o['due_fcfa'] as num?)?.toInt() ?? total;
    final paid = (o['paid_fcfa'] as num? ?? 0).toInt();
    final method = PaymentMethod.values.where((m) => m.code == o['pay_method']).firstOrNull;
    final thumbs = [for (final t in (o['thumbs'] as List? ?? const [])) t as String];
    final articles = (o['articles'] as num? ?? 0).toInt();
    return Container(
      key: const ValueKey('panel-order'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Commande $number', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              if (o['status'] != null) StaffStatusBadge(status: o['status'] as String),
              IconButton(tooltip: 'Fermer', onPressed: onClose, icon: const Icon(Icons.close, size: 20)),
            ],
          ),
          Text(
            [
              if (created != null) 'Passée le ${mmDateTime(created)}',
              o['fulfillment'] == 'pickup'
                  ? 'retrait boutique'
                  : 'livraison${o['city'] == null ? '' : ' · ${o['city']}'}',
              if (paid >= due && total > 0)
                'payée${method == null ? '' : ' ${method.label}'}'
              else
                'reste ${fcfa(due - paid)}',
            ].join(' · '),
            style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
          ),
          if (o['customer'] case final String who) Text(who, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final t in thumbs)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox.square(
                      dimension: 40,
                      child: ColoredBox(
                        color: MmColors.tile,
                        child: CatalogImage(path: t, decodeWidth: 120),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: Text(
                  '$articles article${articles > 1 ? 's' : ''}',
                  style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                ),
              ),
              Text(fcfa(total), style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          if (canOpen && o['id'] != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                _panelButton(
                  'Ouvrir la commande',
                  Icons.inventory_2_outlined,
                  onOpen ?? () => context.push(AdminOrderPage.routeFor(o['id'] as String)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Carte commune aux aperçus d'un article et d'une boutique (B88).
class PeekCard extends StatelessWidget {
  const PeekCard({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.figures,
    required this.onClose,
    this.extra,
    this.actions = const [],
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final Widget? extra;
  final List<(String, String)> figures;
  final List<PeekButton> actions;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(12)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            leading,
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(subtitle, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
                  ?extra,
                ],
              ),
            ),
            IconButton(tooltip: 'Fermer', onPressed: onClose, icon: const Icon(Icons.close, size: 20)),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final (i, (label, value)) in figures.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              _mini(label, value),
            ],
          ],
        ),
        if (actions.isNotEmpty) ...[const SizedBox(height: 10), Row(spacing: 8, children: actions)],
      ],
    ),
  );
}

class PeekButton extends StatelessWidget {
  const PeekButton(this.label, this.icon, this.onTap, {super.key});

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _panelButton(label, icon, onTap);
}
