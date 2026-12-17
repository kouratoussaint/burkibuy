import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/loyalty_repository.dart';

/// Console Android › Paramètres › Fidélité (mêmes réglages que la maquette FI-W-Reglages).
class AdminLoyaltySettingsView extends ConsumerWidget {
  const AdminLoyaltySettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(loyaltySettingsProvider)) {
    AsyncData(:final value) => _Form(initial: value),
    AsyncError(:final error) => Padding(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      child: MmBanner(kind: MmBannerKind.error, message: error.toString()),
    ),
    _ => const Center(child: CircularProgressIndicator(color: MmColors.primary)),
  };
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.initial});

  final LoyaltyConfig initial;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final LoyaltyConfig c = widget.initial;
  late bool _enabled = c.enabled;
  late bool _amountOn = c.amountOn;
  late bool _ordersOn = c.ordersOn;
  late bool _withPromo = c.withPromo;
  late String _mode = c.mode;
  late final _f = {
    'amount_points': TextEditingController(text: '${c.amountPoints}'),
    'amount_per': TextEditingController(text: '${c.amountPer}'),
    'amount_min': TextEditingController(text: '${c.amountMin}'),
    'order_points': TextEditingController(text: '${c.orderPoints}'),
    'bonus_points': TextEditingController(text: '${c.bonusPoints}'),
    'bonus_every': TextEditingController(text: '${c.bonusEvery}'),
    'point_value': TextEditingController(text: '${c.pointValue}'),
    'max_pct': TextEditingController(text: '${c.maxPct}'),
    'min_points': TextEditingController(text: '${c.minPoints}'),
    'expiry_months': TextEditingController(text: '${c.expiryMonths}'),
    'notice_days': TextEditingController(text: '${c.noticeDays}'),
    'sim_amount': TextEditingController(text: '27500'),
    'sim_nth': TextEditingController(text: '5'),
  };
  late final List<({TextEditingController points, TextEditingController pct, TextEditingController cap})> _tiers = [
    for (final t in c.tiers)
      (
        points: TextEditingController(text: '${t.points}'),
        pct: TextEditingController(text: '${t.pct}'),
        cap: TextEditingController(text: t.cap == null ? '' : '${t.cap}'),
      ),
  ];
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final f in _f.values) {
      f.addListener(_refresh);
    }
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    for (final f in _f.values) {
      f.dispose();
    }
    for (final t in _tiers) {
      t.points.dispose();
      t.pct.dispose();
      t.cap.dispose();
    }
    super.dispose();
  }

  int? _int(String k) => int.tryParse(_f[k]!.text.replaceAll(RegExp(r'\s'), ''));

  /// Brouillon → réglages ; null si un champ n'est pas un nombre entier.
  LoyaltyConfig? _draft() {
    final keys = _f.keys.where((k) => !k.startsWith('sim_'));
    if (keys.any((k) => _int(k) == null)) return null;
    final tiers = <({int points, int pct, int? cap})>[];
    for (final t in _tiers) {
      if (t.points.text.trim().isEmpty && t.pct.text.trim().isEmpty) continue;
      final p = int.tryParse(t.points.text.trim());
      final pc = int.tryParse(t.pct.text.trim());
      final cap = t.cap.text.trim().isEmpty ? null : int.tryParse(t.cap.text.trim());
      if (p == null || pc == null || (t.cap.text.trim().isNotEmpty && cap == null)) return null;
      tiers.add((points: p, pct: pc, cap: cap));
    }
    return LoyaltyConfig(
      enabled: _enabled,
      amountOn: _amountOn,
      amountPoints: _int('amount_points')!,
      amountPer: _int('amount_per')!,
      amountMin: _int('amount_min')!,
      ordersOn: _ordersOn,
      orderPoints: _int('order_points')!,
      bonusPoints: _int('bonus_points')!,
      bonusEvery: _int('bonus_every')!,
      mode: _mode,
      pointValue: _int('point_value')!,
      maxPct: _int('max_pct')!,
      minPoints: _int('min_points')!,
      tiers: tiers,
      expiryMonths: _int('expiry_months')!,
      noticeDays: _int('notice_days')!,
      withPromo: _withPromo,
    );
  }

  Future<void> _save() async {
    final d = _draft();
    if (d == null) {
      setState(() => _error = 'Fidélité : chaque valeur est un nombre entier.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(loyaltyRepositoryProvider).saveSettings(d);
      ref
        ..invalidate(loyaltySettingsProvider)
        ..invalidate(loyaltyOverviewProvider);
      if (mounted) MmToast.show(context, 'Réglages de la fidélité enregistrés.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _num(String key, {String? label, double width = 72}) => SizedBox(
    width: width,
    child: TextField(
      key: ValueKey('fi-$key'),
      controller: _f[key],
      keyboardType: TextInputType.number,
      textAlign: TextAlign.right,
      decoration: InputDecoration(isDense: true, labelText: label),
    ),
  );

  Widget _line(List<Widget> children) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: children),
  );

  Widget _switch(String label, bool v, ValueChanged<bool> on, {Key? key}) => SwitchListTile(
    key: key,
    contentPadding: EdgeInsets.zero,
    dense: true,
    title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
    value: v,
    activeThumbColor: Colors.white,
    activeTrackColor: MmColors.success,
    onChanged: (x) => setState(() => on(x)),
  );

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.inkMuted);
    final d = _draft();
    final amount = _int('sim_amount') ?? 0;
    final nth = _int('sim_nth') ?? 1;
    final sim = d?.pointsFor(amount, nth);
    final overview = ref.watch(loyaltyOverviewProvider).value;
    return ListView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      children: [
        MmTile(
          title: 'Gagner des points',
          icon: Icons.star_border,
          children: [
            Text('Les deux critères s’additionnent.', style: muted),
            _switch('Selon le montant', _amountOn, (v) => _amountOn = v, key: const ValueKey('fi-amount-on')),
            _line([
              _num('amount_points'),
              const Text('point par tranche de'),
              _num('amount_per', width: 96),
              const Text('FCFA'),
            ]),
            _line([const Text('à partir de'), _num('amount_min', width: 96), const Text('FCFA (0 : dès la première)')]),
            _switch('Selon le nombre de commandes', _ordersOn, (v) => _ordersOn = v),
            _line([_num('order_points'), const Text('points par commande terminée')]),
            _line([
              const Text('Bonus :'),
              _num('bonus_points'),
              const Text('points toutes les'),
              _num('bonus_every'),
              const Text('commandes'),
            ]),
            Text(
              'Bonus à 0 : pas de bonus. Montant : articles payés, hors livraison, après remises et points. '
              'Points crédités quand la commande est livrée ou retirée et entièrement payée.',
              style: muted,
            ),
          ],
        ),
        const SizedBox(height: MmSpace.s3),
        MmTile(
          title: 'Utiliser les points',
          icon: Icons.card_giftcard,
          children: [
            SegmentedButton<String>(
              key: const ValueKey('fi-mode'),
              segments: const [
                ButtonSegment(value: 'value', label: Text('Valeur fixe')),
                ButtonSegment(value: 'tiers', label: Text('Paliers')),
              ],
              selected: {_mode},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
            const SizedBox(height: MmSpace.s2),
            if (_mode == 'value') ...[
              _line([const Text('1 point ='), _num('point_value', width: 80), const Text('FCFA')]),
              _line([const Text('Réduction sur un article, jusqu’à'), _num('max_pct'), const Text('% de son prix')]),
              _line([const Text('Utilisation minimale :'), _num('min_points'), const Text('points')]),
            ] else ...[
              for (final (i, t) in _tiers.indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    spacing: 6,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: t.points,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(isDense: true, labelText: 'Palier ${i + 1} : points'),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: t.pct,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(isDense: true, labelText: '− %'),
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: t.cap,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(isDense: true, labelText: 'Plafond F'),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Retirer le palier',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () => setState(() => _tiers.removeAt(i)),
                      ),
                    ],
                  ),
                ),
              if (_tiers.length < 5)
                TextButton.icon(
                  onPressed: () => setState(
                    () => _tiers.add((
                      points: TextEditingController(),
                      pct: TextEditingController(),
                      cap: TextEditingController(),
                    )),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter un palier'),
                ),
              Text('Plafond vide : sans plafond. 100 % = article offert.', style: muted),
            ],
            Text('Une seule réduction par commande, sur un seul article ; jamais la livraison.', style: muted),
          ],
        ),
        const SizedBox(height: MmSpace.s3),
        MmTile(
          title: 'Règles',
          icon: Icons.verified_user_outlined,
          children: [
            _switch('Programme actif (visible dans l’application)', _enabled, (v) => _enabled = v),
            _line([const Text('Les points expirent'), _num('expiry_months'), const Text('mois après (0 : jamais)')]),
            _line([const Text('Prévenir le client'), _num('notice_days'), const Text('jours avant')]),
            _switch('Cumulable avec un code promo', _withPromo, (v) => _withPromo = v),
            Text('Commandes passées avant l’ouverture du programme : pas de points.', style: muted),
          ],
        ),
        const SizedBox(height: MmSpace.s3),
        MmTile(
          title: 'Simulateur',
          icon: Icons.calculate_outlined,
          children: [
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: _num('sim_amount', label: 'Articles payés (FCFA)', width: double.infinity),
                ),
                Expanded(
                  child: _num('sim_nth', label: 'Commande n°', width: double.infinity),
                ),
              ],
            ),
            const SizedBox(height: MmSpace.s2),
            if (sim != null)
              Container(
                key: const ValueKey('fi-sim'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFEDE9FE), borderRadius: BorderRadius.circular(10)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Montant : ${sim.amount} points'),
                    Text('Commande terminée : ${sim.order} points'),
                    if (sim.bonus > 0) Text('Bonus : ${sim.bonus} points'),
                    Text(
                      '= ${sim.total} points'
                      '${d!.valueMode ? ', soit ${fcfa(sim.total * d.pointValue)} de réduction plus tard' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              )
            else
              Text('Complétez les réglages pour voir la simulation.', style: muted),
          ],
        ),
        if (overview != null) ...[
          const SizedBox(height: MmSpace.s3),
          MmTile(
            title: 'Points en circulation',
            icon: Icons.bar_chart,
            children: [
              Text(
                '${overview['points_held']} points détenus · ${fcfa((overview['value_fcfa'] as num).toInt())} de réductions possibles',
              ),
              Text('${overview['expiring_soon']} expirent sous ${overview['notice_days']} jours', style: muted),
            ],
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: MmSpace.s3),
          MmBanner(kind: MmBannerKind.error, message: _error!),
        ],
        const SizedBox(height: MmSpace.s3),
        MmButton(
          key: const ValueKey('fi-save'),
          label: 'Enregistrer la fidélité',
          loading: _saving,
          onPressed: _saving ? null : _save,
        ),
        const SizedBox(height: MmSpace.s4),
      ],
    );
  }
}

/// Fiche client de la console Android › Points de fidélité, avec ajustement (maquette FI-W-Client).
class CustomerLoyaltyTile extends ConsumerWidget {
  const CustomerLoyaltyTile({super.key, required this.userId});

  final String userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(customerLoyaltyProvider(userId)).value;
    if (s == null || (!s.enabled && s.history.isEmpty)) return const SizedBox.shrink();
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.inkMuted);
    return MmTile(
      key: const ValueKey('customer-loyalty'),
      title: 'Points de fidélité',
      icon: Icons.star_border,
      trailing: s.canAdjust
          ? TextButton.icon(
              key: const ValueKey('loyalty-adjust'),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => _AdjustSheet(userId: userId, balance: s.balance),
              ),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Ajuster'),
            )
          : null,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '${s.balance}',
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
              ),
              const TextSpan(text: '  points'),
            ],
          ),
        ),
        if (s.config.valueMode)
          Text('= ${fcfa(s.balance < 0 ? 0 : s.balance * s.config.pointValue)} de réduction', style: muted),
        if (s.pending.isNotEmpty)
          Text(
            'En attente : ${s.pendingPoints} (${s.pending.length} commande${s.pending.length > 1 ? 's' : ''} en cours)',
            style: muted,
          ),
        if (s.nextExpiry case final e?)
          Text(
            'Expirent le ${e.date.toLocal().day.toString().padLeft(2, '0')}/${e.date.toLocal().month.toString().padLeft(2, '0')}/${e.date.toLocal().year} : ${e.points}',
            style: muted,
          ),
        const Divider(height: 20),
        for (final h in s.history.take(10))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(child: Text(h.label, style: const TextStyle(fontSize: 13))),
                Text(
                  h.points > 0 ? '+${h.points}' : '${h.points}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: h.points > 0 ? MmColors.successInk : MmColors.discount,
                  ),
                ),
                SizedBox(
                  width: 52,
                  child: Text('${h.balance}', textAlign: TextAlign.right, style: muted),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _AdjustSheet extends ConsumerStatefulWidget {
  const _AdjustSheet({required this.userId, required this.balance});

  final String userId;
  final int balance;

  @override
  ConsumerState<_AdjustSheet> createState() => _AdjustSheetState();
}

class _AdjustSheetState extends ConsumerState<_AdjustSheet> {
  int _sign = 1;
  final _points = TextEditingController(text: '50');
  final _reason = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _points.addListener(() => setState(() {}));
    _reason.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _points.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final n = int.tryParse(_points.text.trim()) ?? 0;
      final balance = await ref.read(loyaltyRepositoryProvider).adjust(widget.userId, _sign * n, _reason.text.trim());
      ref.invalidate(customerLoyaltyProvider(widget.userId));
      if (mounted) {
        Navigator.pop(context);
        MmToast.show(context, 'Points ajustés : nouveau solde $balance points.', kind: MmBannerKind.success);
      }
    } on CatalogFailure catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = int.tryParse(_points.text.trim()) ?? 0;
    final ok = n > 0 && _reason.text.trim().length >= 3;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          const Text('Ajuster les points', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          Row(
            spacing: 10,
            children: [
              SegmentedButton<int>(
                key: const ValueKey('adjust-sign'),
                segments: const [
                  ButtonSegment(value: 1, label: Text('Ajouter')),
                  ButtonSegment(value: -1, label: Text('Retirer')),
                ],
                selected: {_sign},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _sign = s.first),
              ),
              Expanded(
                child: TextField(
                  key: const ValueKey('adjust-points'),
                  controller: _points,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Points'),
                ),
              ),
            ],
          ),
          TextField(
            key: const ValueKey('adjust-reason'),
            controller: _reason,
            maxLength: 200,
            decoration: const InputDecoration(labelText: 'Motif (obligatoire)'),
          ),
          Text(
            'Nouveau solde : ${widget.balance + _sign * n} points. Noté dans le journal des opérations.',
            style: const TextStyle(fontSize: 12, color: MmColors.inkMuted),
          ),
          if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
          MmButton(
            key: const ValueKey('adjust-save'),
            label: 'Enregistrer',
            loading: _busy,
            onPressed: ok && !_busy ? _save : null,
          ),
        ],
      ),
    );
  }
}
