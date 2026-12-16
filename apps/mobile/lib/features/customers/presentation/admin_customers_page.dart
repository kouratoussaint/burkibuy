import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_v2.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/customers_repository.dart';
import 'admin_customer_page.dart';

final customersRepositoryProvider = Provider<CustomersRepository>(
  (ref) => CustomersRepository(ref.watch(supabaseClientProvider)),
);

String shortDate(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year}';
}

/// Administration → Clients (lot 8.4) : recherche (nom, e-mail, WhatsApp, numéro de commande), tri, indicateurs.
class AdminCustomersPage extends ConsumerWidget {
  const AdminCustomersPage({super.key});

  static const route = '/admin/clients';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider);
    if (perms.value?.contains('customers.read') ?? false) return const _CustomersList();
    return Scaffold(
      appBar: AppBar(title: const Text('Clients')),
      body: Padding(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        child: perms.isLoading
            ? const MmListSkeleton()
            : const MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Clients ».'),
      ),
    );
  }
}

class _CustomersList extends ConsumerStatefulWidget {
  const _CustomersList();

  @override
  ConsumerState<_CustomersList> createState() => _CustomersListState();
}

class _CustomersListState extends ConsumerState<_CustomersList> {
  final _search = TextEditingController();
  Timer? _debounce;
  CustomerSort _sort = CustomerSort.recent;
  int _page = 0;
  int _total = 0;
  bool _loading = true;
  String? _error;
  List<CustomerRow> _rows = const [];

  @override
  void initState() {
    super.initState();
    _load(append: false);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({required bool append}) async {
    setState(() {
      _loading = true;
      _error = null;
      if (!append) _page = 0;
    });
    try {
      final r = await ref.read(customersRepositoryProvider).list(search: _search.text, sort: _sort, page: _page);
      if (!mounted) return;
      setState(() {
        _rows = append ? [..._rows, ...r.items] : r.items;
        _total = r.total;
      });
    } on CatalogFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Clients'),
        actions: [
          PopupMenuButton<CustomerSort>(
            key: const ValueKey('customers-sort'),
            icon: const Icon(Icons.sort),
            tooltip: 'Trier',
            initialValue: _sort,
            onSelected: (s) {
              setState(() => _sort = s);
              _load(append: false);
            },
            itemBuilder: (_) => [for (final s in CustomerSort.values) PopupMenuItem(value: s, child: Text(s.label))],
          ),
        ],
      ),
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => _load(append: false),
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Nom, e-mail, WhatsApp ou n° de commande',
              ),
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), () => _load(append: false));
              },
            ),
            const SizedBox(height: MmSpace.s2),
            Text('$_total client${_total > 1 ? 's' : ''} · tri : ${_sort.label.toLowerCase()}', style: muted),
            const SizedBox(height: MmSpace.s3),
            if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
            if (!_loading && _error == null && _rows.isEmpty)
              const MmTile(children: [Text('Aucun client ne correspond.')]),
            for (final c in _rows) ...[_CustomerTile(c), const SizedBox(height: MmSpace.s2)],
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(MmSpace.s4),
                child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
              )
            else if (_rows.length < _total)
              TextButton(
                onPressed: () {
                  _page++;
                  _load(append: true);
                },
                child: const Text('Afficher plus'),
              ),
          ],
        ),
      ),
    );
  }
}

class _CustomerTile extends StatelessWidget {
  const _CustomerTile(this.c);

  final CustomerRow c;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.bodySmall?.copyWith(color: MmColors.inkMuted);
    final s = c.stats;
    return InkWell(
      borderRadius: BorderRadius.circular(MmRadius.tile),
      onTap: () => context.push(AdminCustomerPage.routeFor(c.id)),
      child: MmTile(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(c.displayName, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              ),
              if (c.suspended) const SuspendedBadge(),
            ],
          ),
          Text(
            [if (c.whatsapp != null) c.whatsapp!, if (c.name != null && c.email != null) c.email!].join(' · '),
            style: muted,
          ),
          const SizedBox(height: MmSpace.s1),
          Text(
            s.ordersCount == 0
                ? 'Aucune commande · inscrit le ${shortDate(c.createdAt)}'
                : '${s.ordersCount} commande${s.ordersCount > 1 ? 's' : ''} · ${fcfa(s.orderedFcfa)} commandés'
                      '${s.balanceFcfa > 0 ? ' · reste ${fcfa(s.balanceFcfa)}' : ''}'
                      ' · dernière le ${shortDate(s.lastOrderAt!)}',
            style: text.bodySmall,
          ),
        ],
      ),
    );
  }
}

class SuspendedBadge extends StatelessWidget {
  const SuspendedBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: MmSpace.s2, vertical: 2),
    decoration: BoxDecoration(
      color: MmColors.error.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(MmRadius.xl),
    ),
    child: Text(
      'Suspendu',
      style: Theme.of(context).textTheme.labelSmall?.copyWith(color: MmColors.error, fontWeight: FontWeight.w600),
    ),
  );
}
