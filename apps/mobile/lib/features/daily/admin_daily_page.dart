import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_setting_row.dart';
import '../../design_system/components/mm_tabs.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart' show mmErrorMessage;
import '../../design_system/tokens.g.dart';
import '../admin/data/rules_repository.dart';
import '../orders/presentation/order_parts.dart' show mmF;
import '../shops/presentation/options/option_parts.dart';
import 'daily.dart';

const _muted = TextStyle(fontSize: 13, color: MmColors.inkMuted);

/// Console › Paramètres › Rendez-vous du jour (maquette MK-3).
class AdminDailyPage extends ConsumerStatefulWidget {
  const AdminDailyPage({super.key});

  static const route = '/admin/parametres/rendez-vous';
  static const title = 'Rendez-vous du jour';

  @override
  ConsumerState<AdminDailyPage> createState() => _AdminDailyPageState();
}

class _AdminDailyPageState extends ConsumerState<AdminDailyPage> {
  DailyPlan? _plan;
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await ref.read(rulesRepositoryProvider).save({'daily.rdv': _plan!.toJson()});
      ref.invalidate(rulesSettingsProvider);
      if (mounted) MmToast.show(context, 'Rendez-vous enregistré.', kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Enregistrement impossible.'), kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test() async {
    setState(() => _busy = true);
    try {
      final title = await ref.read(dailyRepositoryProvider).test();
      if (mounted) MmToast.show(context, 'Envoyé sur votre téléphone : $title', kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Essai impossible.'), kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _time() async {
    final [h, m] = _plan!.time.split(':').map(int.parse).toList();
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: h, minute: m),
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (t == null || !mounted) return;
    final minutes = t.hour * 60 + t.minute;
    if (minutes < 7 * 60 || minutes > 21 * 60) {
      MmToast.show(context, 'Choisissez une heure entre 07:00 et 21:00.', kind: MmBannerKind.warning);
      return;
    }
    String two(int v) => '$v'.padLeft(2, '0');
    setState(() => _plan = _plan!.copyWith(time: '${two(t.hour)}:${two(t.minute)}'));
  }

  Future<void> _topic(int day) async {
    final t = await showOptionSheet<String>(
      context,
      weekDays[day],
      (c) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final e in dailyTopics.entries)
            ListTile(
              key: ValueKey('topic-${e.key}'),
              contentPadding: EdgeInsets.zero,
              title: Text(e.value),
              trailing: _plan!.week[day] == e.key ? const Icon(Icons.check, color: MmColors.primary) : null,
              onTap: () => Navigator.pop(c, e.key),
            ),
        ],
      ),
    );
    if (t != null && mounted) setState(() => _plan = _plan!.copyWith(week: [..._plan!.week]..[day] = t));
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider);
    final settings = ref.watch(rulesSettingsProvider);
    if (settings.value case final v? when _plan == null) _plan = DailyPlan.fromJson(v['daily.rdv']);
    final p = _plan;
    final allowed = !perms.hasValue || perms.value!.contains('settings.manage');
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(
        title: const Text(AdminDailyPage.title),
        actions: [
          TextButton(
            key: const ValueKey('daily-results'),
            onPressed: () => context.push(AdminDailyResultsPage.route),
            child: const Text('Résultats'),
          ),
        ],
      ),
      bottomNavigationBar: p == null || !allowed
          ? null
          : BottomAction(label: 'Enregistrer', loading: _busy, onPressed: _busy ? null : _save),
      body: !allowed
          ? ListView(
              padding: const EdgeInsets.all(MmSizes.pageGutter),
              children: const [
                MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Paramètres ».'),
              ],
            )
          : p == null
          ? OptionBody<Map<String, dynamic>>(
              value: settings,
              retry: () => ref.invalidate(rulesSettingsProvider),
              builder: (_) => const SizedBox.shrink(),
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                MmPanel(
                  children: [
                    SwitchRow(
                      key: const ValueKey('daily-on'),
                      divider: false,
                      label: 'Envoyer chaque jour',
                      hint: 'Une notification par personne et par jour, au plus',
                      value: p.on,
                      onChanged: (v) => setState(() => _plan = p.copyWith(on: v)),
                    ),
                    MmPanelRow(
                      key: const ValueKey('daily-time'),
                      title: const Text('Heure d’envoi'),
                      trailing: Text(p.time, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      onTap: p.on ? _time : null,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                MmPanel(
                  title: 'Le sujet de chaque jour',
                  children: [
                    for (final (i, d) in weekDays.indexed)
                      MmPanelRow(
                        key: ValueKey('daily-day-$i'),
                        divider: i > 0,
                        title: Text(d),
                        trailing: Text(dailyTopics[p.week[i]] ?? '', style: _muted),
                        onTap: p.on ? () => _topic(i) : null,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                MmPanel(
                  children: [
                    SwitchRow(
                      key: const ValueKey('daily-strict'),
                      divider: false,
                      label: 'Rien sans vraie promo',
                      hint: 'Coupé : un autre sujet remplace celui qui est vide',
                      value: p.strict,
                      onChanged: p.on ? (v) => setState(() => _plan = p.copyWith(strict: v)) : null,
                    ),
                    SwitchRow(
                      key: const ValueKey('daily-slow'),
                      label: 'Ralentir si ignorée',
                      hint: 'Après 7 envois non ouverts : une par semaine',
                      value: p.slow,
                      onChanged: p.on ? (v) => setState(() => _plan = p.copyWith(slow: v)) : null,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const ValueKey('daily-test'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                  onPressed: _busy ? null : _test,
                  icon: const Icon(Icons.phone_android, size: 20),
                  label: const Text('M’envoyer un essai'),
                ),
                const SizedBox(height: 12),
                const MmSettingNote(
                  'Un jour d’annonce, l’annonce remplace le rendez-vous. Chacun peut couper les promotions dans ses '
                  'notifications. L’équipe ne le reçoit pas.',
                ),
              ],
            ),
    );
  }
}

/// Résultats du rendez-vous du jour (maquette MK-4).
class AdminDailyResultsPage extends ConsumerStatefulWidget {
  const AdminDailyResultsPage({super.key});

  static const route = '/admin/parametres/rendez-vous/resultats';

  @override
  ConsumerState<AdminDailyResultsPage> createState() => _AdminDailyResultsPageState();
}

class _AdminDailyResultsPageState extends ConsumerState<AdminDailyResultsPage> {
  int _days = 7;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MmColors.surfaceMuted,
    appBar: AppBar(title: const Text('Résultats')),
    body: OptionBody(
      value: ref.watch(dailyResultsProvider(_days)),
      retry: () => ref.invalidate(dailyResultsProvider(_days)),
      builder: (r) {
        String pct(int n, int of) => of == 0 ? '0 %' : '${(100 * n / of).round()} %';
        return MmTabList(
          children: [
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 7, label: Text('7 jours')),
                ButtonSegment(value: 30, label: Text('30 jours')),
                ButtonSegment(value: 90, label: Text('90 jours')),
              ],
              selected: {_days},
              onSelectionChanged: (s) => setState(() => _days = s.first),
            ),
            MmPanel(
              children: [
                _Line('Envoyées', '${r.sent}', hint: 'À ${r.people} personne${r.people > 1 ? 's' : ''}', first: true),
                _Line('Ouvertes', '${r.opened}', hint: pct(r.opened, r.sent)),
                _Line('Commandes', '${r.orders}', hint: 'Dans les 24 heures après l’ouverture'),
                _Line('Montant commandé', mmF(r.sales)),
              ],
            ),
            MmPanel(
              title: 'Ce qui marche',
              children: [
                if (r.topics.isEmpty) const Text('Aucun envoi sur cette période.', style: _muted),
                for (final t in r.topics)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 6,
                      children: [
                        Text(dailyTopics[t.topic] ?? t.topic, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          '${pct(t.opened, t.sent)} ouvertes, ${t.orders} commande${t.orders > 1 ? 's' : ''}',
                          style: _muted,
                        ),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: t.sent == 0 ? 0 : t.opened / t.sent,
                            minHeight: 8,
                            color: MmColors.primary,
                            backgroundColor: MmColors.iconTint,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            MmPanel(
              children: [
                _Line('Ont coupé les promotions', '${r.muted}', first: true),
                _Line('Ralenties à une par semaine', '${r.slowed}'),
              ],
            ),
          ],
        );
      },
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.hint, this.first = false});

  final String label;
  final String value;
  final String? hint;
  final bool first;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 11),
    decoration: BoxDecoration(
      border: first ? null : const Border(top: BorderSide(color: MmColors.border)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (hint case final h?) Text(h, style: _muted),
            ],
          ),
        ),
        Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      ],
    ),
  );
}
