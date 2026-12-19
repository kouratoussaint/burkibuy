import 'dart:async';

import '../../../core/format/date_time.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_v2.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/customers_repository.dart';
import 'admin_customer_page.dart';
import '../../exports/export_document.dart';
import '../../exports/export_widgets.dart';
import '../../orders/presentation/admin/console_v3_widgets.dart' show InitialsAvatar, KpiCard;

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
          ExportAction<CustomerRow>(
            load: () async {
              final repo = ref.read(customersRepositoryProvider);
              final rows = <CustomerRow>[];
              for (var page = 0; page < 40; page++) {
                final r = await repo.list(search: _search.text, sort: _sort, page: page);
                rows.addAll(r.items);
                if (rows.length >= r.total || r.items.isEmpty) break;
              }
              return ExportSpec(
                title: 'Clients',
                filename: exportName('clients'),
                totals: true,
                rows: rows,
                columns: [
                  ExportColumn('Client', (c) => c.name ?? c.email ?? (c.isGuest ? 'Invité' : ''), width: 24),
                  ExportColumn('WhatsApp', (c) => c.whatsapp ?? '', width: 16),
                  ExportColumn('E-mail', (c) => c.email ?? '', width: 26),
                  ExportColumn('Client depuis', (c) => _d(c.createdAt), width: 13),
                  ExportColumn('Commandes', (c) => c.stats.ordersCount, width: 11),
                  ExportColumn('Commandé (FCFA)', (c) => c.stats.orderedFcfa, money: true, width: 16),
                  ExportColumn('Encaissé (FCFA)', (c) => c.stats.paidFcfa, money: true, width: 16),
                  ExportColumn('Reste (FCFA)', (c) => c.stats.balanceFcfa, money: true),
                  ExportColumn('Dernière commande', (c) => _d(c.stats.lastOrderAt), width: 16),
                ],
              );
            },
          ),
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
            const SizedBox(height: MmSpace.s3),
            const _CustomerKpis(),
            const SizedBox(height: MmSpace.s2),
            Text('$_total client${_total > 1 ? 's' : ''} · tri : ${_sort.label.toLowerCase()}', style: muted),
            const SizedBox(height: MmSpace.s3),
            if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
            if (!_loading && _error == null && _rows.isEmpty)
              const MmEmptyState(icon: Icons.people_outline, title: 'Aucun client ne correspond.'),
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

final _customerKpisProvider = FutureProvider.autoDispose((ref) => ref.watch(customersRepositoryProvider).kpis());

/// Chiffres clés en tête de liste (console v3).
class _CustomerKpis extends ConsumerWidget {
  const _CustomerKpis();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = ref.watch(_customerKpisProvider).value;
    Widget kpi(String label, int? v, IconData icon, Color color) => Expanded(
      child: KpiCard(
        label: label,
        icon: icon,
        color: color,
        child: Text(
          v == null ? '—' : '$v',
          style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w800, fontSize: 20),
        ),
      ),
    );
    return Row(
      children: [
        kpi('Clients', k?.total, Icons.people_outline, const Color(0xFF1D4ED8)),
        const SizedBox(width: 8),
        kpi('Nouveaux (7 j)', k?.new7d, Icons.person_add_alt, const Color(0xFF047857)),
        const SizedBox(width: 8),
        kpi('Fidèles', k?.loyal, Icons.favorite_outline, MmColors.primary),
      ],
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
    return Material(
      color: MmColors.tile,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => context.push(AdminCustomerPage.routeFor(c.id)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              InitialsAvatar(name: c.displayName),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            c.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (c.isGuest) ...[
                          const SizedBox(width: 6),
                          const MmStatusPill(label: 'Invité', kind: MmPillKind.info),
                        ],
                        if (c.suspended) ...[const SizedBox(width: 6), const SuspendedBadge()],
                      ],
                    ),
                    Text(
                      [
                        if (c.whatsapp != null) c.whatsapp!,
                        if (c.name != null && c.email != null) c.email!,
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                    Text(
                      s.ordersCount == 0
                          ? 'Aucune commande · inscrit le ${shortDate(c.createdAt)}'
                          : 'Dernière commande le ${mmDateTime(s.lastOrderAt!)}'
                                '${s.balanceFcfa > 0 ? ' · reste ${fcfa(s.balanceFcfa)}' : ''}',
                      style: muted,
                    ),
                  ],
                ),
              ),
              if (s.ordersCount > 0)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(fcfa(s.orderedFcfa), style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text('${s.ordersCount} commande${s.ordersCount > 1 ? 's' : ''}', style: muted),
                  ],
                ),
            ],
          ),
        ),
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

String _d(DateTime? d) =>
    d == null ? '' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
