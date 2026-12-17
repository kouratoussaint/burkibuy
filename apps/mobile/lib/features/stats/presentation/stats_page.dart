import '../../admin/data/console_settings.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../exports/export_document.dart';
import '../../orders/presentation/admin/admin_order_page.dart';
import '../../payments/payment_logos.dart';
import '../../profile/presentation/profile_providers.dart';
import '../data/stats.dart';
import '../data/loyalty_stats.dart';
import '../data/profit.dart';
import '../data/stats_export.dart';

final statsRepositoryProvider = Provider<StatsRepository>((ref) => StatsRepository(ref.watch(supabaseClientProvider)));

typedef StatsQuery = ({DateTime from, DateTime to, StatsGroup group});

final statsProvider = FutureProvider.autoDispose.family<Stats, StatsQuery>(
  (ref, q) => ref.watch(statsRepositoryProvider).load(q.from, q.to, q.group),
);

final profitProvider = FutureProvider.autoDispose.family<Profit, ({DateTime from, DateTime to})>(
  (ref, q) => loadProfit(ref.watch(supabaseClientProvider), q.from, q.to),
);

final loyaltyStatsProvider = FutureProvider.autoDispose.family<LoyaltyStats, ({DateTime from, DateTime to})>(
  (ref, q) => loadLoyaltyStats(ref.watch(supabaseClientProvider), q.from, q.to),
);

enum StatsTab {
  sales('Ventes'),
  clients('Clients'),
  loyalty('Fidélité'),
  profit('Bénéfice'),
  report('Rapport');

  const StatsTab(this.label);
  final String label;
}

const _blueSoft = Color(0xFFE8F0FE);
const _greenSoft = Color(0xFFE7F8F1);
const _amberSoft = Color(0xFFFEF3C7);
const _red = Color(0xFFB91C1C);

/// Console · Statistiques v6 (maquettes ST-M validées le 16/12/2026, D71) : Ventes, Clients, Rapport de la
/// boutique ; export Excel (un onglet par partie) ou rapport PDF, partagés depuis le téléphone.
class AdminStatsPage extends ConsumerStatefulWidget {
  const AdminStatsPage({super.key, this.now});

  static const route = '/admin/tableau-de-bord';

  /// Date du jour (tests).
  final DateTime? now;

  @override
  ConsumerState<AdminStatsPage> createState() => _AdminStatsPageState();
}

class _AdminStatsPageState extends ConsumerState<AdminStatsPage> {
  StatsTab _tab = StatsTab.sales;
  StatsPeriod _sales = StatsPeriod.week;
  StatsPeriod _clients = StatsPeriod.month;
  StatsPeriod _loyalty = StatsPeriod.month;
  StatsPeriod _profit = StatsPeriod.calendar;
  StatsPeriod _report = StatsPeriod.calendar;
  StatsGroup? _group;

  StatsPeriod get _period => switch (_tab) {
    StatsTab.sales => _sales,
    StatsTab.clients => _clients,
    StatsTab.loyalty => _loyalty,
    StatsTab.profit => _profit,
    StatsTab.report => _report,
  };

  StatsQuery get _query {
    final (from, to) = _period.range(widget.now ?? DateTime.now());
    final group = _tab == StatsTab.sales ? (_group ?? defaultGroup(from, to)) : defaultGroup(from, to);
    return (from: from, to: to, group: group);
  }

  String? get _author {
    final p = ref.watch(profileProvider).value;
    final name = [p?.lastName, p?.firstName].whereType<String>().where((x) => x.trim().isNotEmpty).join(' ');
    return name.isEmpty ? null : name;
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider);
    final allowed = perms.value?.any(const {'stats.read', 'orders.read'}.contains) ?? false;
    if (!allowed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Statistiques')),
        body: Padding(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          child: perms.isLoading
              ? const MmListSkeleton()
              : const MmBanner(
                  kind: MmBannerKind.info,
                  message: 'Cette page demande la permission « Tableaux de bord » ou « Commandes ».',
                ),
        ),
      );
    }
    final finance = perms.value?.contains('stats.finance') ?? false;
    if (_tab == StatsTab.profit && !finance) _tab = StatsTab.sales;
    final q = _query;
    final isLoyalty = _tab == StatsTab.loyalty;
    final isProfit = _tab == StatsTab.profit;
    // Les onglets Fidélité et Bénéfice ont leurs propres chiffres : les statistiques de ventes ne sont pas chargées.
    final data = isLoyalty || isProfit ? const AsyncValue<Stats>.loading() : ref.watch(statsProvider(q));
    final stats = data.value;
    final loyalty = isLoyalty ? ref.watch(loyaltyStatsProvider((from: q.from, to: q.to))) : null;
    final profit = finance && (isProfit || _tab == StatsTab.report)
        ? ref.watch(profitProvider((from: q.from, to: q.to)))
        : null;
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(
        title: const Text('Statistiques'),
        actions: [
          IconButton(
            key: const ValueKey('stats-export'),
            tooltip: 'Exporter les statistiques',
            icon: const Icon(Icons.share_outlined),
            onPressed: isLoyalty
                ? (loyalty?.value == null ? null : () => _shareLoyalty(loyalty!.value!))
                : isProfit
                ? (profit?.value == null ? null : () => _shareProfit(profit!.value!))
                : stats == null
                ? null
                : () => _openExport(stats),
          ),
        ],
      ),
      bottomNavigationBar: _tab == StatsTab.report && stats != null
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  key: const ValueKey('stats-share-pdf'),
                  onPressed: () => _share(stats, pdf: true, parts: StatsPart.defaults, profit: profit?.value),
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Partager le PDF'),
                ),
              ),
            )
          : null,
      body: RefreshIndicator(
        color: MmColors.primary,
        onRefresh: () => isLoyalty
            ? ref.refresh(loyaltyStatsProvider((from: q.from, to: q.to)).future)
            : isProfit
            ? ref.refresh(profitProvider((from: q.from, to: q.to)).future)
            : ref.refresh(statsProvider(q).future),
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: _Segmented(
                value: _tab,
                tabs: [
                  for (final t in StatsTab.values)
                    if (t != StatsTab.profit || finance) t,
                ],
                onChanged: (t) => setState(() => _tab = t),
              ),
            ),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final p in switch (_tab) {
                    StatsTab.sales => StatsPeriod.sales,
                    StatsTab.clients || StatsTab.loyalty => StatsPeriod.clients,
                    StatsTab.profit => StatsPeriod.profit,
                    StatsTab.report => StatsPeriod.report,
                  })
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: ValueKey('period-${p.name}'),
                        label: Text(p.label),
                        selected: p == _period,
                        showCheckmark: false,
                        selectedColor: MmColors.ink,
                        labelStyle: TextStyle(
                          color: p == _period ? Colors.white : MmColors.ink,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) => setState(() {
                          switch (_tab) {
                            case StatsTab.sales:
                              _sales = p;
                              _group = null;
                            case StatsTab.clients:
                              _clients = p;
                            case StatsTab.loyalty:
                              _loyalty = p;
                            case StatsTab.profit:
                              _profit = p;
                            case StatsTab.report:
                              _report = p;
                          }
                        }),
                      ),
                    ),
                ],
              ),
            ),
            if (profit != null && isProfit)
              switch (profit) {
                AsyncData(:final value) => _ProfitView(pr: value),
                AsyncError(:final error) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: MmErrorState(
                    message: mmErrorMessage(error, 'Chargement impossible.'),
                    offline: mmIsOffline(error),
                    onRetry: () => ref.invalidate(profitProvider((from: q.from, to: q.to))),
                  ),
                ),
                _ => const MmListSkeleton(rows: 4, thumbnail: false),
              }
            else if (loyalty != null)
              switch (loyalty) {
                AsyncData(:final value) => _LoyaltyView(l: value),
                AsyncError(:final error) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: MmErrorState(
                    message: mmErrorMessage(error, 'Chargement impossible.'),
                    offline: mmIsOffline(error),
                    onRetry: () => ref.invalidate(loyaltyStatsProvider((from: q.from, to: q.to))),
                  ),
                ),
                _ => const MmListSkeleton(rows: 4, thumbnail: false),
              }
            else
              switch (data) {
                AsyncError(:final error) when stats == null => Padding(
                  padding: const EdgeInsets.all(16),
                  child: MmErrorState(
                    message: mmErrorMessage(error, 'Chargement impossible.'),
                    offline: mmIsOffline(error),
                    onRetry: () => ref.invalidate(statsProvider(q)),
                  ),
                ),
                _ when stats == null => const MmListSkeleton(rows: 4, thumbnail: false),
                _ => switch (_tab) {
                  StatsTab.sales => _SalesView(s: stats, onGroup: (g) => setState(() => _group = g)),
                  StatsTab.clients => _ClientsView(s: stats),
                  StatsTab.report => _ReportView(
                    s: stats,
                    periodName: _period.label,
                    author: _author,
                    profit: profit?.value,
                  ),
                  StatsTab.loyalty || StatsTab.profit => const SizedBox.shrink(),
                },
              },
          ],
        ),
      ),
    );
  }

  Future<void> _share(Stats s, {required bool pdf, required Set<StatsPart> parts, Profit? profit}) async {
    try {
      final orders = parts.contains(StatsPart.orders) && s.canFinance
          ? await ref.read(statsRepositoryProvider).ordersReport(s.from, s.to)
          : const <Map<String, dynamic>>[];
      final name = exportName(pdf ? 'rapport' : 'statistiques', widget.now);
      if (pdf) {
        final periodName = _tab == StatsTab.sales || _tab == StatsTab.clients ? 'Sur la période' : _period.label;
        final bytes = await buildStatsReportPdf(
          s,
          periodName,
          author: _author,
          parts: parts,
          orders: orders,
          rules: reportRules(ref),
          profit: profit,
        );
        await shareBytes(bytes, '$name.pdf', pdfMime, subject: 'Rapport de la boutique');
      } else {
        await shareBytes(buildStatsWorkbook(s, parts, orders: orders), '$name.xlsx', xlsxMime, subject: 'Statistiques');
      }
    } catch (e) {
      if (mounted) MmToast.show(context, 'Export impossible : ${mmErrorMessage(e, '$e')}', kind: MmBannerKind.error);
    }
  }

  Future<void> _shareLoyalty(LoyaltyStats l) async {
    try {
      final name = exportName('fidelite', widget.now);
      await shareBytes(buildLoyaltyWorkbook(l, name), '$name.xlsx', xlsxMime, subject: 'Statistiques · Fidélité');
    } catch (e) {
      if (mounted) MmToast.show(context, 'Export impossible : ${mmErrorMessage(e, '$e')}', kind: MmBannerKind.error);
    }
  }

  Future<void> _shareProfit(Profit pr) async {
    try {
      final name = exportName('benefice', widget.now);
      await shareBytes(buildProfitWorkbook(pr, name), '$name.xlsx', xlsxMime, subject: 'Statistiques · Bénéfice');
    } catch (e) {
      if (mounted) MmToast.show(context, 'Export impossible : ${mmErrorMessage(e, '$e')}', kind: MmBannerKind.error);
    }
  }

  Future<void> _openExport(Stats s) async {
    final choice = await showModalBottomSheet<(bool, Set<StatsPart>)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ExportSheet(s: s),
    );
    if (choice != null) await _share(s, pdf: choice.$1, parts: choice.$2);
  }
}

// ------------------------------------------------------------------------------------------------ Éléments communs
class _Segmented extends StatelessWidget {
  const _Segmented({required this.value, required this.tabs, required this.onChanged});

  final StatsTab value;
  final List<StatsTab> tabs;
  final ValueChanged<StatsTab> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: MmColors.surface,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: MmColors.border),
    ),
    child: Row(
      children: [
        for (final t in tabs)
          Expanded(
            child: Semantics(
              selected: t == value,
              button: true,
              child: InkWell(
                key: ValueKey('stats-tab-${t.name}'),
                borderRadius: BorderRadius.circular(9),
                onTap: () => onChanged(t),
                child: AnimatedContainer(
                  duration: MmMotion.micro,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t == value ? MmColors.ink : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        t.label,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: t == value ? Colors.white : MmColors.inkMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _TrendText extends StatelessWidget {
  const _TrendText(this.t, {this.suffix});

  final Trend? t;
  final String? suffix;

  @override
  Widget build(BuildContext context) {
    final t = this.t;
    if (t == null) {
      return const Text('pas de comparaison', style: TextStyle(fontSize: 12, color: MmColors.inkMuted));
    }
    final color = t.good ? MmColors.successInk : _red;
    return Text.rich(
      TextSpan(
        children: [
          if (t.dir != 0)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Icon(t.dir > 0 ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, size: 15, color: color),
            ),
          TextSpan(
            text: t.text,
            style: TextStyle(color: color, fontWeight: FontWeight.w700),
          ),
          if (suffix != null) TextSpan(text: ' $suffix'),
        ],
      ),
      style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.label, required this.value, required this.t, this.suffix});

  final String label;
  final String value;
  final Trend? t;
  final String? suffix;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(12)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 20, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 2),
        _TrendText(t, suffix: suffix),
      ],
    ),
  );
}

/// Grille de chiffres clés, deux par ligne.
class _KpiGrid extends StatelessWidget {
  const _KpiGrid(this.items);

  final List<Widget> items;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
    child: Column(
      children: [
        for (var i = 0; i < items.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: items[i]),
                  const SizedBox(width: 8),
                  Expanded(child: i + 1 < items.length ? items[i + 1] : const SizedBox()),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section({required this.icon, required this.title, required this.child, this.trailing});

  final IconData icon;
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => MmSection(
    title: Row(
      children: [
        Icon(icon, size: 20, color: MmColors.ink),
        const SizedBox(width: 8),
        Expanded(child: Text(title)),
        ?trailing,
      ],
    ),
    child: child,
  );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.value, required this.share, this.dark = false, this.sub});

  final String label;
  final String value;
  final String? sub;
  final int share;
  final bool dark;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (sub != null)
              SizedBox(
                width: 42,
                child: Text(
                  sub!,
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                ),
              ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (share.clamp(2, 100)) / 100,
            minHeight: 6,
            backgroundColor: MmColors.surfaceMuted,
            color: dark ? MmColors.ink : MmColors.primary,
          ),
        ),
      ],
    ),
  );
}

class _Kv extends StatelessWidget {
  const _Kv(this.k, this.v);

  final String k;
  final String v;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 8),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: MmColors.border)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(k, style: const TextStyle(color: MmColors.inkMuted)),
        ),
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 190),
          child: Text(
            v,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

class _Box extends StatelessWidget {
  const _Box({required this.label, required this.value, required this.sub, this.color = MmColors.surfaceMuted});

  final String label;
  final String value;
  final String sub;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
        Text(
          value,
          style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 18, fontWeight: FontWeight.w700),
        ),
        Text(sub, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
      ],
    ),
  );
}

Widget _boxes(List<Widget> boxes) => IntrinsicHeight(
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < boxes.length; i++) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: boxes[i])],
    ],
  ),
);

class _Initials extends StatelessWidget {
  const _Initials(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty && !x.contains('@')).toList();
    final initials = parts.isEmpty
        ? name.trim().characters.take(1).toString().toUpperCase()
        : parts.take(2).map((x) => x.characters.first.toUpperCase()).join();
    return CircleAvatar(
      radius: 16,
      backgroundColor: MmColors.iconTint,
      child: Text(
        initials,
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: MmColors.ink),
      ),
    );
  }
}

String _short(DateTime d, StatsGroup g) => g == StatsGroup.month
    ? const [
        'janv.',
        'févr.',
        'mars',
        'avr.',
        'mai',
        'juin',
        'juil.',
        'août',
        'sept.',
        'oct.',
        'nov.',
        'déc.',
      ][d.month - 1]
    : '${d.day}/${d.month}';

/// Courbes commandé (orange, aire) et encaissé (encre). Toucher ou glisser montre les valeurs d'une date.
class _LineChart extends StatefulWidget {
  const _LineChart({required this.s, this.height = 170});

  final Stats s;
  final double height;

  @override
  State<_LineChart> createState() => _LineChartState();
}

class _LineChartState extends State<_LineChart> {
  int? _i;

  void _pick(Offset p, double width) {
    final n = widget.s.series.length;
    if (n == 0) return;
    setState(() => _i = ((p.dx / width) * (n - 1)).round().clamp(0, n - 1));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final a = [for (final x in s.series) (s.canFinance ? (x.orderedFcfa ?? 0) : x.orders).toDouble()];
    final b = [for (final x in s.series) (x.cashedFcfa ?? 0).toDouble()];
    final p = _i == null || _i! >= s.series.length ? null : s.series[_i!];
    final step = (s.series.length / 5).ceil().clamp(1, 1000);
    return Semantics(
      label: s.canFinance ? 'Courbes du commandé et de l’encaissé' : 'Courbe des commandes',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 18,
            child: p == null
                ? const Text(
                    'Touchez la courbe pour voir les valeurs.',
                    style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
                  )
                : Text(
                    '${_short(p.at, s.group == StatsGroup.month ? StatsGroup.month : StatsGroup.day)} · '
                    '${s.canFinance ? 'commandé ${fcfaOr(p.orderedFcfa)} · encaissé ${fcfaOr(p.cashedFcfa)}' : '${p.orders} commande${p.orders > 1 ? 's' : ''}'}',
                    key: const ValueKey('chart-value'),
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
          ),
          LayoutBuilder(
            builder: (context, box) => GestureDetector(
              onTapDown: (d) => _pick(d.localPosition, box.maxWidth),
              onHorizontalDragUpdate: (d) => _pick(d.localPosition, box.maxWidth),
              child: CustomPaint(
                size: Size(box.maxWidth, widget.height),
                painter: _LinePainter(a, s.canFinance ? b : null, _i),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < s.series.length; i += step)
                Text(_short(s.series[i].at, s.group), style: const TextStyle(fontSize: 11, color: MmColors.inkMuted)),
            ],
          ),
        ],
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.a, this.b, this.hover);

  final List<double> a;
  final List<double>? b;
  final int? hover;

  @override
  void paint(Canvas canvas, Size size) {
    final max = [1.0, ...a, ...?b].reduce((x, y) => x > y ? x : y);
    final n = (a.length - 1).clamp(1, 1 << 30);
    Offset at(int i, double v) => Offset(i / n * size.width, size.height - 4 - v / max * (size.height - 8));
    final grid = Paint()
      ..color = MmColors.border
      ..strokeWidth = 1;
    for (var k = 0; k <= 2; k++) {
      canvas.drawLine(Offset(0, size.height * k / 2), Offset(size.width, size.height * k / 2), grid);
    }
    if (a.length == 1) {
      canvas.drawCircle(at(0, a.first), 5, Paint()..color = MmColors.primary);
      return;
    }
    Path path(List<double> v) {
      final p = Path()..moveTo(at(0, v[0]).dx, at(0, v[0]).dy);
      for (var i = 1; i < v.length; i++) {
        p.lineTo(at(i, v[i]).dx, at(i, v[i]).dy);
      }
      return p;
    }

    final area = path(a)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = MmColors.primary.withValues(alpha: .1));
    canvas.drawPath(
      path(a),
      Paint()
        ..color = MmColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
    if (b != null) {
      canvas.drawPath(
        path(b!),
        Paint()
          ..color = MmColors.ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      );
    }
    if (hover != null && hover! < a.length) {
      final x = at(hover!, 0).dx;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = MmColors.inkMuted
          ..strokeWidth = 1,
      );
      canvas.drawCircle(at(hover!, a[hover!]), 5, Paint()..color = MmColors.primary);
      if (b != null) canvas.drawCircle(at(hover!, b![hover!]), 5, Paint()..color = MmColors.ink);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.a != a || old.b != b || old.hover != hover;
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) => const Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _Key(MmColors.primary),
      Text(' Commandé  ', style: TextStyle(fontSize: 12, color: MmColors.inkMuted)),
      _Key(MmColors.ink),
      Text(' Encaissé', style: TextStyle(fontSize: 12, color: MmColors.inkMuted)),
    ],
  );
}

class _Key extends StatelessWidget {
  const _Key(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 12,
    height: 3,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
  );
}

// ------------------------------------------------------------------------------------------------ Ventes
class _SalesView extends ConsumerWidget {
  const _SalesView({required this.s, required this.onGroup});

  final Stats s;
  final ValueChanged<StatsGroup> onGroup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = s.current;
    final p = s.previous;
    final pay = methods(s);
    final totalQ = s.byCategory.fold<int>(0, (a, x) => a + x.quantity);
    final totalCat = s.byCategory.fold<int>(0, (a, x) => a + (x.amountFcfa ?? 0));
    final kept = s.delivery + s.pickup;
    final maxDistrict = s.districts.fold<int>(1, (a, d) => d.orders > a ? d.orders : a);
    final days = s.to.difference(s.from).inDays + 1;
    const vs = 'vs avant';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            'Du ${longDate(s.from, year: false)} au ${longDate(s.to, year: false)} · comparé aux $days jour${days > 1 ? 's' : ''} précédents',
            style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
          ),
        ),
        if (s.canFinance)
          Container(
            key: const ValueKey('stats-hero'),
            margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(16)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Montant encaissé', style: TextStyle(fontWeight: FontWeight.w600)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    fcfaOr(c.cashedFcfa),
                    style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 30, fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  '${trend(c.cashedFcfa, p.cashedFcfa)?.text ?? '—'} · ${pct(c.cashedFcfa, c.orderedFcfa)} % des ${fcfaOr(c.orderedFcfa)} commandés',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: c.orderedFcfa > 0 ? (c.cashedFcfa / c.orderedFcfa).clamp(0, 1).toDouble() : 0,
                    minHeight: 6,
                    color: MmColors.ink,
                    backgroundColor: Colors.white.withValues(alpha: .45),
                  ),
                ),
              ],
            ),
          ),
        _KpiGrid([
          _Kpi(label: 'Commandes', value: fmt(c.orders), t: trend(c.orders, p.orders, TrendKind.diff), suffix: vs),
          if (s.canFinance)
            _Kpi(label: 'Panier moyen', value: fcfaOr(c.basket), t: trend(c.basket, p.basket), suffix: vs),
          _Kpi(
            label: 'Articles vendus',
            value: fmt(c.itemsSold),
            t: trend(c.itemsSold, p.itemsSold, TrendKind.diff),
            suffix: vs,
          ),
          _Kpi(
            label: 'Taux d’annulation',
            value: '${c.cancelRate} %',
            t: trend(c.cancelRate, p.cancelRate, TrendKind.pts, true),
            suffix: vs,
          ),
          _Kpi(
            label: 'Nouveaux clients',
            value: fmt(c.newCustomers),
            t: trend(c.newCustomers, p.newCustomers, TrendKind.diff),
            suffix: vs,
          ),
          _Kpi(
            label: 'Délai moyen de remise',
            value: c.handoverDays == null ? '—' : '${fmt(c.handoverDays!, 1)} j',
            t: trend(c.handoverDays, p.handoverDays, TrendKind.days, true),
            suffix: vs,
          ),
        ]),
        _Section(
          icon: Icons.bar_chart,
          title: s.canFinance ? 'Commandé et encaissé' : 'Commandes',
          trailing: s.canFinance ? const _Legend() : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  for (final g in StatsGroup.values)
                    ChoiceChip(
                      key: ValueKey('group-${g.name}'),
                      label: Text(g.label),
                      selected: g == s.group,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      selectedColor: MmColors.ink,
                      labelStyle: TextStyle(color: g == s.group ? Colors.white : MmColors.ink),
                      onSelected: (_) => onGroup(g),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              _LineChart(s: s),
            ],
          ),
        ),
        if (s.canFinance)
          _Section(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Encaissé par moyen',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (pay.isEmpty)
                  const Text('Aucun encaissement sur la période.', style: TextStyle(color: MmColors.inkMuted)),
                for (final m in pay)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        if (PaymentLogos.of(m.method) != null)
                          MobileMoneyLogo(code: m.method, size: 30)
                        else
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(color: _greenSoft, borderRadius: BorderRadius.circular(7)),
                            child: const Icon(Icons.payments_outlined, size: 18, color: MmColors.successInk),
                          ),
                        const SizedBox(width: 10),
                        Expanded(child: Text(m.label)),
                        Text(fcfaOr(m.amount), style: const TextStyle(fontWeight: FontWeight.w600)),
                        SizedBox(
                          width: 44,
                          child: Text(
                            '${m.share} %',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                          ),
                        ),
                      ],
                    ),
                  ),
                if ((s.outstandingFcfa ?? 0) > 0)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: _amberSoft, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      '${fcfaOr(s.outstandingFcfa)} restent à encaisser'
                      '${(s.handedOverUnpaidFcfa ?? 0) > 0 ? ', dont ${fcfaOr(s.handedOverUnpaidFcfa)} de commandes déjà remises' : ''}.',
                    ),
                  ),
              ],
            ),
          ),
        _Section(
          icon: Icons.grid_view_outlined,
          title: 'Ventes par catégorie',
          child: Column(
            children: [
              if (s.byCategory.isEmpty)
                const Text('Aucune vente sur la période.', style: TextStyle(color: MmColors.inkMuted)),
              for (final x in s.byCategory)
                _Bar(
                  label: x.name,
                  value: s.canFinance ? fcfaOr(x.amountFcfa) : '${x.quantity} pièces',
                  sub: '${s.canFinance ? pct(x.amountFcfa ?? 0, totalCat) : pct(x.quantity, totalQ)} %',
                  share: s.canFinance ? pct(x.amountFcfa ?? 0, totalCat) : pct(x.quantity, totalQ),
                ),
            ],
          ),
        ),
        _Section(
          icon: Icons.emoji_events_outlined,
          title: 'Articles les plus vendus',
          child: Column(
            children: [
              if (s.topProducts.isEmpty)
                const Text('Aucune vente sur la période.', style: TextStyle(color: MmColors.inkMuted)),
              for (var i = 0; i < s.topProducts.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 20,
                        child: Text('${i + 1}', style: const TextStyle(color: MmColors.inkMuted)),
                      ),
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(8)),
                        child: const Icon(Icons.checkroom_outlined, size: 20, color: MmColors.discount),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.topProducts[i].name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(
                              '${s.topProducts[i].quantity} pièces${s.canFinance ? ' · ${fcfaOr(s.topProducts[i].amountFcfa)}' : ''}',
                              style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
                            ),
                          ],
                        ),
                      ),
                      if (growth(s.topProducts[i].quantity, s.topProducts[i].previousQuantity) == null)
                        const Text('nouveau', style: TextStyle(fontSize: 12, color: MmColors.inkMuted))
                      else
                        _TrendText(trend(s.topProducts[i].quantity, s.topProducts[i].previousQuantity)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _Section(
          icon: Icons.local_shipping_outlined,
          title: 'Remise et lieux',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _boxes([
                _Box(
                  label: 'Livraison',
                  value: '${pct(s.delivery, kept)} %',
                  sub: '${s.delivery} commande${s.delivery > 1 ? 's' : ''}',
                  color: MmColors.iconTint,
                ),
                _Box(
                  label: 'Retrait',
                  value: '${pct(s.pickup, kept)} %',
                  sub: '${s.pickup} commande${s.pickup > 1 ? 's' : ''}',
                ),
              ]),
              const SizedBox(height: 12),
              for (final d in s.districts)
                _Bar(label: d.name, value: '${d.orders} cmd', share: pct(d.orders, maxDistrict), dark: true),
            ],
          ),
        ),
        _Section(
          icon: Icons.people_outline,
          title: 'Clients',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _boxes([
                _Box(
                  label: 'Nouveaux',
                  value: '${c.newCustomers}',
                  sub: '${pct(c.newCustomers, c.activeCustomers)} % des acheteurs',
                  color: _blueSoft,
                ),
                _Box(
                  label: 'Fidèles',
                  value: '${c.returningCustomers}',
                  sub: '${consoleSettings(ref).loyalMin} cmd et +',
                  color: _greenSoft,
                ),
                _Box(label: 'Invités', value: '${c.guestCustomers}', sub: 'sans compte'),
              ]),
              _TopCustomers(s: s, limit: 3),
            ],
          ),
        ),
        _Section(
          icon: Icons.schedule,
          title: 'Rapidité et qualité',
          child: _Quality(s: s),
        ),
        _Section(
          icon: Icons.calendar_month_outlined,
          title: 'Jours et heures forts',
          child: _Heatmap(s: s),
        ),
      ],
    );
  }
}

String _minutes(int m) => m < 60 ? '$m min' : '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')}';

class _Quality extends StatelessWidget {
  const _Quality({required this.s});

  final Stats s;

  @override
  Widget build(BuildContext context) {
    final c = s.current;
    return Column(
      children: [
        _Kv('Reçue → confirmée', c.confirmMinutes == null ? '—' : _minutes(c.confirmMinutes!)),
        _Kv('Commande → remise', c.handoverDays == null ? '—' : '${fmt(c.handoverDays!, 1)} jour'),
        _Kv(
          'Captures vérifiées en moins d’1 h',
          c.proofsReviewed > 0 ? '${pct(c.proofsFast, c.proofsReviewed)} %' : '—',
        ),
        _Kv(
          'Annulations',
          c.cancelled > 0 && s.cancelReason != null ? '${c.cancelled} · ${s.cancelReason}' : '${c.cancelled}',
        ),
        _Kv(
          'Retours',
          c.returns > 0 && c.itemsSold > 0
              ? '${c.returns} · ${fmt(c.returns / c.itemsSold * 100, 1)} % des pièces'
              : '${c.returns}',
        ),
        _Kv('Note moyenne des avis', c.rating == null ? 'aucun avis' : '${fmt(c.rating!, 1)} / 5 · ${c.reviews} avis'),
      ],
    );
  }
}

class _Heatmap extends StatelessWidget {
  const _Heatmap({required this.s});

  final Stats s;

  @override
  Widget build(BuildContext context) {
    final g = heatGrid(s);
    final max = g.expand((r) => r).fold<int>(1, (a, b) => b > a ? b : a);
    final pk = peak(s);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const SizedBox(width: 36),
            for (final d in statsDays)
              Expanded(
                child: Text(
                  d.substring(0, 1),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, color: MmColors.inkMuted),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var r = 0; r < statsSlots.length; r++)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 36,
                  child: Text(statsSlots[r].label, style: const TextStyle(fontSize: 11, color: MmColors.inkMuted)),
                ),
                for (var d = 0; d < 7; d++)
                  Expanded(
                    child: Semantics(
                      label: '${statsDays[d]}, ${statsSlots[r].title} : ${g[r][d]} commandes',
                      child: Container(
                        height: 20,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                          color: g[r][d] == 0
                              ? MmColors.iconTint.withValues(alpha: .5)
                              : MmColors.primary.withValues(alpha: .3 + .7 * g[r][d] / max),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        Text(
          pk == null
              ? 'Aucune commande sur la période.'
              : 'Le ${pk.day.toLowerCase()} vers ${pk.slot} concentre le plus de commandes.',
          style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
        ),
      ],
    );
  }
}

class _TopCustomers extends StatelessWidget {
  const _TopCustomers({required this.s, this.limit = 5});

  final Stats s;
  final int limit;

  @override
  Widget build(BuildContext context) {
    final list = s.topCustomers;
    if (list == null) {
      return const Padding(
        padding: EdgeInsets.only(top: 10),
        child: Text(
          'Les noms des clients demandent la permission « Clients ».',
          style: TextStyle(color: MmColors.inkMuted),
        ),
      );
    }
    return Column(
      children: [
        for (final t in list.take(limit))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                _Initials(t.name),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: t.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        TextSpan(
                          text: ' · ${t.orders} cmd',
                          style: const TextStyle(color: MmColors.inkMuted),
                        ),
                      ],
                    ),
                  ),
                ),
                if (s.canFinance) Text(fcfaOr(t.amountFcfa), style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------------------------------------ Clients
class _ClientsView extends ConsumerWidget {
  const _ClientsView({required this.s});

  final Stats s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = s.current;
    final p = s.previous;
    final days = s.to.difference(s.from).inDays + 1;
    final vs = 'vs $days j. avant';
    final withAccount = c.activeCustomers - c.guestCustomers;
    final maxWeek = s.newByWeek.fold<int>(1, (a, w) => w.customers > a ? w.customers : a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        _KpiGrid([
          _Kpi(
            label: 'Clients actifs',
            value: fmt(c.activeCustomers),
            t: trend(c.activeCustomers, p.activeCustomers, TrendKind.diff),
            suffix: vs,
          ),
          _Kpi(
            label: 'Nouveaux clients',
            value: fmt(c.newCustomers),
            t: trend(c.newCustomers, p.newCustomers, TrendKind.diff),
            suffix: vs,
          ),
          _Kpi(
            label: 'Taux de réachat',
            value: '${c.returningRate} %',
            t: trend(c.returningRate, p.returningRate, TrendKind.pts),
            suffix: vs,
          ),
          if (s.canFinance)
            _Kpi(
              label: 'Valeur par client',
              value: fcfaOr(c.valuePerCustomer),
              t: trend(c.valuePerCustomer, p.valuePerCustomer),
              suffix: vs,
            ),
        ]),
        _Section(
          icon: Icons.people_outline,
          title: 'Qui achète',
          child: Column(
            children: [
              _boxes([
                _Box(
                  label: 'Avec compte',
                  value: '$withAccount',
                  sub: '${pct(withAccount, c.activeCustomers)} %',
                  color: _blueSoft,
                ),
                _Box(
                  label: 'Invités',
                  value: '${c.guestCustomers}',
                  sub: '${pct(c.guestCustomers, c.activeCustomers)} %',
                ),
              ]),
              const SizedBox(height: 8),
              _boxes([
                _Box(label: '1re commande', value: '${c.newCustomers}', sub: 'nouveaux', color: MmColors.iconTint),
                _Box(
                  label: 'Fidèles',
                  value: '${c.returningCustomers}',
                  sub: '${consoleSettings(ref).loyalMin} cmd et +',
                  color: _greenSoft,
                ),
              ]),
            ],
          ),
        ),
        _Section(
          icon: Icons.bar_chart,
          title: 'Nouveaux clients par semaine',
          child: SizedBox(
            height: 130,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < s.newByWeek.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        children: [
                          Text(
                            '${s.newByWeek[i].customers}',
                            style: const TextStyle(fontSize: 11, color: MmColors.inkMuted),
                          ),
                          const SizedBox(height: 2),
                          Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: FractionallySizedBox(
                                heightFactor: (s.newByWeek[i].customers / maxWeek).clamp(.03, 1).toDouble(),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: i == s.newByWeek.length - 1 ? MmColors.primary : const Color(0xFFFDBA74),
                                    borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${s.newByWeek[i].week.day}/${s.newByWeek[i].week.month}',
                            style: const TextStyle(fontSize: 10, color: MmColors.inkMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        _Section(
          icon: Icons.schedule,
          title: 'Habitudes',
          child: Column(
            children: [
              _Kv(
                'Délai moyen entre deux commandes',
                s.daysBetweenOrders == null ? '—' : '${fmt(s.daysBetweenOrders!)} jours',
              ),
              _Kv('Commandes par client actif', s.ordersPerCustomer == null ? '—' : fmt(s.ordersPerCustomer!, 1)),
              if (s.canFinance) ...[
                _Kv('Panier moyen · nouveau client', fcfaOr(s.basketNewFcfa)),
                _Kv('Panier moyen · client fidèle', fcfaOr(s.basketReturningFcfa)),
              ],
              _Kv(
                'Clients ayant laissé un avis',
                c.reviewers > 0 && c.rating != null ? '${c.reviewers} · note ${fmt(c.rating!, 1)}' : '${c.reviewers}',
              ),
            ],
          ),
        ),
        _Section(
          icon: Icons.emoji_events_outlined,
          title: 'Meilleurs clients',
          child: _TopCustomers(s: s),
        ),
        _Section(
          icon: Icons.replay,
          title: 'À relancer',
          trailing: Text(
            '+ de ${consoleSettings(ref).relaunchDays} jours',
            style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
          ),
          child: switch (s.toRelaunch) {
            null => const Text('Demande la permission « Clients ».', style: TextStyle(color: MmColors.inkMuted)),
            [] => const Text('Aucun client à relancer.', style: TextStyle(color: MmColors.inkMuted)),
            final list => Column(
              children: [
                for (final t in list)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        _Initials(t.name),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(t.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text(
                                'il y a ${t.days} jours · ${t.orders} cmd',
                                style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
                              ),
                            ],
                          ),
                        ),
                        if (t.whatsapp != null)
                          TextButton.icon(
                            key: ValueKey('relaunch-${t.id}'),
                            style: TextButton.styleFrom(
                              backgroundColor: _greenSoft,
                              foregroundColor: MmColors.successInk,
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => launchUrl(
                              Uri.https('wa.me', '/${t.whatsapp!.replaceAll(RegExp(r'\D'), '')}'),
                              mode: LaunchMode.externalApplication,
                            ),
                            icon: const Icon(Icons.chat_outlined, size: 16),
                            label: const Text('WhatsApp'),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          },
        ),
        _Section(
          icon: Icons.account_balance_wallet_outlined,
          title: 'Reste à payer',
          child: switch (s.dues) {
            null => const Text(
              'Demande les permissions « Clients » et « Montants ».',
              style: TextStyle(color: MmColors.inkMuted),
            ),
            [] => const Text('Tout est payé.', style: TextStyle(color: MmColors.inkMuted)),
            final list => Column(
              children: [
                for (final d in list)
                  InkWell(
                    key: ValueKey('due-${d.number}'),
                    onTap: () => context.push(AdminOrderPage.routeFor(d.orderId)),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          _Initials(d.name),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(d.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                Text(d.number, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
                              ],
                            ),
                          ),
                          Text(fcfaOr(d.balanceFcfa), style: const TextStyle(fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          },
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------------------------------------ Rapport
class _ReportView extends ConsumerWidget {
  const _ReportView({required this.s, required this.periodName, this.author, this.profit});

  final Stats s;
  final String periodName;
  final String? author;
  final Profit? profit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = buildReport(s, periodName, reportRules(ref), profit);
    final c = s.current;
    final p = s.previous;
    final tiles = <(String, String, Trend?)>[
      if (s.canFinance) ...[
        ('Encaissé', fcfaOr(c.cashedFcfa), trend(c.cashedFcfa, p.cashedFcfa)),
        ('Commandé', fcfaOr(c.orderedFcfa), trend(c.orderedFcfa, p.orderedFcfa)),
      ],
      ('Commandes', fmt(c.orders), trend(c.orders, p.orders, TrendKind.diff)),
      ('Clients actifs', fmt(c.activeCustomers), trend(c.activeCustomers, p.activeCustomers, TrendKind.diff)),
      if (s.canFinance)
        ('Panier moyen', fcfaOr(c.basket), trend(c.basket, p.basket))
      else ...[
        ('Articles vendus', fmt(c.itemsSold), trend(c.itemsSold, p.itemsSold, TrendKind.diff)),
        ('Nouveaux clients', fmt(c.newCustomers), trend(c.newCustomers, p.newCustomers, TrendKind.diff)),
        ('Taux de réachat', '${c.returningRate} %', trend(c.returningRate, p.returningRate, TrendKind.pts)),
      ],
      ('Annulations', '${c.cancelRate} %', trend(c.cancelRate, p.cancelRate, TrendKind.pts, true)),
      (
        'Délai de remise',
        c.handoverDays == null ? '—' : '${fmt(c.handoverDays!, 1)} j',
        trend(c.handoverDays, p.handoverDays, TrendKind.days, true),
      ),
      (
        'Note des avis',
        c.rating == null ? '—' : '${fmt(c.rating!, 1)} / 5',
        trend(c.rating, p.rating, TrendKind.rating),
      ),
      ...profitTiles(profit),
    ];
    Widget box(String title, List<String> items, Color bg, Color dot) => Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          for (final it in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(top: 7, right: 8),
                    decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                  ),
                  Expanded(child: Text(it)),
                ],
              ),
            ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Rapport de la boutique · ${rangeLabel(s.from, s.to)}',
            style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted),
          ),
          const SizedBox(height: 2),
          Text(
            r.headline,
            key: const ValueKey('report-headline'),
            style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 21, fontWeight: FontWeight.w700, height: 1.2),
          ),
          const SizedBox(height: 6),
          Text(r.summary, style: const TextStyle(color: MmColors.inkMuted)),
          const SizedBox(height: 10),
          for (var i = 0; i < tiles.length; i += 2)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final j in [i, i + 1])
                      if (j < tiles.length) ...[
                        if (j == i + 1) const SizedBox(width: 8),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              border: Border.all(color: MmColors.border),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(tiles[j].$1, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    tiles[j].$2,
                                    style: const TextStyle(
                                      fontFamily: MmFonts.heading,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                _TrendText(tiles[j].$3),
                              ],
                            ),
                          ),
                        ),
                      ],
                  ],
                ),
              ),
            ),
          box(
            'Points forts',
            r.strengths.isEmpty ? const ['Rien de marquant sur cette période.'] : r.strengths,
            _greenSoft,
            MmColors.successInk,
          ),
          box(
            'À surveiller',
            r.watch.isEmpty ? const ['Rien à signaler.'] : r.watch,
            _amberSoft,
            const Color(0xFFD97706),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${s.canFinance ? 'Commandé et encaissé' : 'Commandes'} ${s.group.title}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (s.canFinance) const _Legend(),
            ],
          ),
          const SizedBox(height: 6),
          _LineChart(s: s, height: 130),
          const SizedBox(height: 14),
          const Text('En bref', style: TextStyle(fontWeight: FontWeight.w700)),
          for (final (k, v) in r.brief) _Kv(k, v),
          if (author != null) ...[
            const SizedBox(height: 10),
            Text('Édité par $author', style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------------------------------------ Export
class _ExportSheet extends StatefulWidget {
  const _ExportSheet({required this.s});

  final Stats s;

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  bool _pdf = false;
  final _parts = {...StatsPart.defaults};

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final days = s.to.difference(s.from).inDays + 1;
    Widget format({required bool pdf, required String tag, required String title, required String sub}) {
      final on = _pdf == pdf;
      return InkWell(
        key: ValueKey('export-${pdf ? 'pdf' : 'xlsx'}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() => _pdf = pdf),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: on ? const Color(0xFFFFF7ED) : MmColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: on ? MmColors.primary : MmColors.border, width: on ? 2 : 1),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: pdf ? const Color(0xFFFEE2E2) : _greenSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  tag,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: pdf ? _red : MmColors.successInk),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(sub, style: const TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
                  ],
                ),
              ),
              Icon(
                on ? Icons.radio_button_checked : Icons.radio_button_off,
                color: on ? MmColors.primary : MmColors.disabled,
              ),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Exporter les statistiques',
              style: TextStyle(fontFamily: MmFonts.heading, fontSize: 18, fontWeight: FontWeight.w700),
            ),
            Text(
              'Du ${longDate(s.from, year: false)} au ${longDate(s.to, year: false)} ($days jour${days > 1 ? 's' : ''}) · avec la comparaison',
              style: const TextStyle(color: MmColors.inkMuted),
            ),
            const SizedBox(height: 12),
            format(pdf: false, tag: 'XLS', title: 'Excel (.xlsx)', sub: 'Un onglet par partie, chiffres modifiables'),
            format(
              pdf: true,
              tag: 'PDF',
              title: 'Rapport PDF',
              sub: 'Pages mises en forme avec graphique, à imprimer ou envoyer',
            ),
            const SizedBox(height: 6),
            const Text('Parties à inclure', style: TextStyle(color: MmColors.inkMuted)),
            for (final part in StatsPart.values)
              if (part != StatsPart.orders || s.canFinance)
                CheckboxListTile(
                  key: ValueKey('part-${part.name}'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: MmColors.primary,
                  value: _parts.contains(part),
                  title: Text(part.label, style: const TextStyle(fontSize: 15)),
                  onChanged: (v) => setState(() => v == true ? _parts.add(part) : _parts.remove(part)),
                ),
            const SizedBox(height: 10),
            FilledButton.icon(
              key: const ValueKey('export-go'),
              onPressed: _parts.isEmpty ? null : () => Navigator.pop(context, (_pdf, {..._parts})),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Créer et partager'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Seuils du rapport réglés dans la console (lot F2).
ReportRules reportRules(WidgetRef ref) {
  final c = consoleSettings(ref);
  return (growth: c.growthThreshold, cancel: c.cancelThreshold, relaunchDays: c.relaunchDays);
}

/// Statistiques › Fidélité (lot FI-2, maquette FI2-M-Stats validée le 17/12/2026).
class _LoyaltyView extends StatelessWidget {
  const _LoyaltyView({required this.l});

  final LoyaltyStats l;

  @override
  Widget build(BuildContext context) {
    final c = l.current;
    final p = l.previous;
    const vs = 'vs période précédente';
    final origin = [
      ('Montant des commandes', c.fromAmount),
      ('Commandes terminées', c.fromOrders),
      ('Bonus', c.fromBonus),
      ('Ajustements de l’équipe', c.fromAdjust),
    ];
    final originTotal = origin.fold(0, (s, o) => s + o.$2);
    int share(int v) => originTotal == 0 ? 0 : (v * 100 / originTotal).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!l.enabled)
          const Padding(
            padding: EdgeInsets.fromLTRB(10, 8, 10, 0),
            child: MmBanner(kind: MmBannerKind.info, message: 'Le programme de fidélité est en pause.'),
          ),
        _KpiGrid([
          _Kpi(label: 'Points gagnés', value: fmt(c.earned), t: trend(c.earned, p.earned), suffix: vs),
          _Kpi(label: 'Points utilisés', value: fmt(c.used), t: trend(c.used, p.used), suffix: vs),
          _Kpi(
            label: 'Réductions accordées',
            value: fcfaOr(c.discountFcfa),
            t: trend(c.discountFcfa, p.discountFcfa),
            suffix: vs,
          ),
          _Kpi(
            label: 'Commandes avec points',
            value: '${c.sharePct} %',
            t: trend(c.sharePct, p.sharePct, TrendKind.pts),
            suffix: vs,
          ),
          _Kpi(
            label: 'Solde en circulation',
            value: fmt(l.held),
            t: null,
            suffix: '${fcfaOr(l.held * l.pointValue)} possibles',
          ),
          _Kpi(
            label: 'Expirent sous ${l.noticeDays} j',
            value: fmt(l.expiringSoon),
            t: null,
            suffix: 'clients prévenus',
          ),
          _Kpi(
            label: 'Points expirés',
            value: fmt(c.expired),
            t: trend(c.expired, p.expired, TrendKind.pct, true),
            suffix: vs,
          ),
          _Kpi(
            label: 'Clients avec des points',
            value: fmt(l.customersWithPoints),
            t: null,
            suffix: '${l.customersCanSpend} peuvent en utiliser',
          ),
        ]),
        _Section(
          icon: Icons.auto_awesome_outlined,
          title: 'D’où viennent les points',
          child: Column(
            children: [
              for (final (label, v) in origin) _Bar(label: label, value: fmt(v), share: share(v), sub: '${share(v)} %'),
              if (c.removed > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Retirés après un retour : ${fmt(c.removed)} points.',
                    style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                  ),
                ),
            ],
          ),
        ),
        _Section(
          icon: Icons.trending_up,
          title: 'Effet sur les commandes',
          child: Column(
            children: [
              _Kv('Panier moyen avec des points', fcfaOr(l.basketWithPoints)),
              _Kv('Panier moyen sans points', fcfaOr(l.basketWithoutPoints)),
              _Kv(
                'Clients revenus après avoir gagné des points',
                l.earners == 0 ? '—' : '${(l.returned * 100 / l.earners).round()} %',
              ),
              _Kv(
                'Délai moyen entre deux commandes',
                l.daysBetweenOrders == null ? '—' : '${l.daysBetweenOrders!.round()} jours',
              ),
            ],
          ),
        ),
        _Section(
          icon: Icons.people_outline,
          title: 'Clients qui utilisent leurs points',
          child: l.customers.isEmpty
              ? const Text('Aucun point utilisé sur la période.', style: TextStyle(color: MmColors.inkMuted))
              : Column(
                  children: [
                    for (final x in l.customers)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(x.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text(
                                    '${fmt(x.used)} points utilisés · solde ${fmt(x.balance)}',
                                    style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                                  ),
                                ],
                              ),
                            ),
                            Text(fcfaOr(x.discountFcfa), style: const TextStyle(fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------------------------------------ Bénéfice (P2-B)
/// Statistiques › Bénéfice (maquette P2B-M-Benefice validée le 17/12/2026, D101) : stats.finance.
class _ProfitView extends StatelessWidget {
  const _ProfitView({required this.pr});

  final Profit pr;

  @override
  Widget build(BuildContext context) {
    final c = pr.current;
    final p = pr.previous;
    Widget line(String label, String value, {Color? color, bool strong = false, bool top = false}) => Container(
      padding: EdgeInsets.symmetric(vertical: strong ? 7 : 5),
      decoration: top
          ? BoxDecoration(
              border: Border(
                top: BorderSide(color: strong ? MmColors.border : MmColors.background, width: strong ? 2 : 1),
              ),
            )
          : null,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: strong ? 15 : 14,
                fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
                color: strong ? MmColors.ink : MmColors.inkMuted,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(fontSize: strong ? 15 : 14, fontWeight: FontWeight.w700, color: color ?? MmColors.ink),
          ),
        ],
      ),
    );
    final profitColor = c.profit < 0 ? _red : MmColors.successInk;
    final profitTrend = p.profit > 0 ? trend(c.profit, p.profit) : null;
    final expTotal = c.expenses > 0 ? c.expenses : 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Text(
            'vs ${rangeLabel(pr.prevFrom, pr.prevTo)}',
            style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
          ),
        ),
        Container(
          key: const ValueKey('profit-card'),
          margin: const EdgeInsets.fromLTRB(10, 8, 10, 0),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Bénéfice', style: TextStyle(fontSize: 12, color: MmColors.inkMuted)),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        fcfaOr(c.profit),
                        style: TextStyle(
                          fontFamily: MmFonts.heading,
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          color: profitColor,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(padding: const EdgeInsets.only(bottom: 6), child: _TrendText(profitTrend)),
                ],
              ),
              line('Ventes terminées', fcfaOr(c.sales)),
              line('Coût des articles vendus', '− ${fcfaOr(c.cost)}'),
              line(
                'Marge brute',
                '${fcfaOr(c.grossMargin)}${c.marginPct != null ? ' · ${fmt(c.marginPct!, 1)} %' : ''}',
                color: MmColors.successInk,
                top: true,
              ),
              if (c.unknownSales > 0) line('Ventes sans prix d’achat', '− ${fcfaOr(c.unknownSales)}'),
              line('Dépenses', '− ${fcfaOr(c.expenses)}'),
              line('Bénéfice', fcfaOr(c.profit), color: profitColor, strong: true, top: true),
              const SizedBox(height: 4),
              Text(
                '${c.orders} commande${c.orders > 1 ? 's' : ''} livrée${c.orders > 1 ? 's' : ''} ou retirée'
                '${c.orders > 1 ? 's' : ''} et payée${c.orders > 1 ? 's' : ''} · ${c.pieces} pièce${c.pieces > 1 ? 's' : ''}'
                ' · ${c.expensesCount} dépense${c.expensesCount > 1 ? 's' : ''}',
                style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
              ),
            ],
          ),
        ),
        if (c.unknownPieces > 0)
          Container(
            key: const ValueKey('profit-unknown'),
            margin: const EdgeInsets.fromLTRB(10, 8, 10, 0),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: _amberSoft, borderRadius: BorderRadius.circular(14)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline, size: 16, color: Color(0xFF92400E)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${fcfaOr(c.unknownSales)} de ventes sans prix d’achat (${c.unknownPieces} pièce'
                    '${c.unknownPieces > 1 ? 's' : ''}) : hors marge et bénéfice, jamais comptées à 0. '
                    'Renseignez leur prix d’achat sur la fiche article.',
                    style: const TextStyle(fontSize: 12.5, color: Color(0xFF92400E)),
                  ),
                ),
              ],
            ),
          ),
        _Section(
          icon: Icons.emoji_events_outlined,
          title: 'Articles les plus rentables',
          child: c.products.isEmpty
              ? const Text('Aucune vente terminée sur la période.', style: TextStyle(color: MmColors.inkMuted))
              : Column(
                  children: [
                    for (final x in c.products.take(8))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(x.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                                  Text(
                                    '${x.pieces} pièce${x.pieces > 1 ? 's' : ''} · ${fcfaOr(x.sales)}',
                                    style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
                                  ),
                                ],
                              ),
                            ),
                            if (x.unknown)
                              const MmStatusPill(label: 'coût inconnu', kind: MmPillKind.warn)
                            else
                              Text(
                                fcfaOr(x.margin),
                                style: const TextStyle(fontWeight: FontWeight.w700, color: MmColors.successInk),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        if (c.byCategory.isNotEmpty)
          _Section(
            icon: Icons.grid_view_outlined,
            title: 'Marge par catégorie',
            child: Column(
              children: [
                for (final x in c.byCategory)
                  _Bar(
                    label: x.name,
                    value: fcfaOr(x.margin),
                    sub: x.pct == null ? null : '${fmt(x.pct!)} %',
                    share: pct(
                      x.margin < 0 ? 0 : x.margin,
                      c.byCategory.first.margin <= 0 ? 1 : c.byCategory.first.margin,
                    ),
                  ),
              ],
            ),
          ),
        _Section(
          icon: Icons.receipt_long_outlined,
          title: 'Dépenses par catégorie',
          child: c.expensesByCategory.isEmpty
              ? const Text('Aucune dépense sur la période.', style: TextStyle(color: MmColors.inkMuted))
              : Column(
                  children: [
                    for (final x in c.expensesByCategory)
                      _Bar(
                        label: x.name,
                        value: fcfaOr(x.amount),
                        sub: '${pct(x.amount, expTotal)} %',
                        share: pct(x.amount, expTotal),
                        dark: true,
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
