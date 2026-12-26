import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_setting_row.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/tokens.g.dart';
import '../../catalog/data/catalog_repository.dart';
import '../../pricing/data/pricing_repository.dart' show fcfa;
import '../data/loyalty_repository.dart';
import '../../../design_system/components/mm_v2.dart';

/// Console Android › Paramètres › Fidélité (mêmes réglages que la maquette FI-W-Reglages).
class AdminLoyaltySettingsView extends ConsumerWidget {
  const AdminLoyaltySettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(loyaltySettingsProvider)) {
    AsyncData(:final value) => _Form(initial: value),
    AsyncError(:final error) => Padding(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      child: MmBanner(kind: MmBannerKind.error, message: mmErrorMessage(error, 'Chargement impossible.')),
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
  late bool _reviewOn = c.reviewOn;
  late String _mode = c.mode;
  late final _f = {
    'amount_points': TextEditingController(text: '${c.amountPoints}'),
    'amount_per': TextEditingController(text: '${c.amountPer}'),
    'amount_min': TextEditingController(text: '${c.amountMin}'),
    'order_points': TextEditingController(text: '${c.orderPoints}'),
    'bonus_points': TextEditingController(text: '${c.bonusPoints}'),
    'bonus_every': TextEditingController(text: '${c.bonusEvery}'),
    'review_points': TextEditingController(text: '${c.reviewPoints}'),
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
      reviewOn: _reviewOn,
      reviewPoints: _int('review_points')!,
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

  Widget _num(String key, String? unit, {double width = 112, String? label}) =>
      MmNumberField(key: ValueKey('fi-$key'), controller: _f[key]!, unit: unit, width: width, label: label);

  String _n(num v) => v.toInt().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '\u202f');

  Widget _simLine(String label, String value, {bool strong = false}) => Row(
    children: [
      Expanded(
        child: Text(label, style: TextStyle(fontWeight: strong ? FontWeight.w700 : FontWeight.w400)),
      ),
      Text(value, style: TextStyle(fontWeight: strong ? FontWeight.w700 : FontWeight.w600)),
    ],
  );

  Widget _stat(String value, String label) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 17, fontWeight: FontWeight.w600),
        ),
        Text(label, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final d = _draft();
    final amount = _int('sim_amount') ?? 0;
    final nth = _int('sim_nth') ?? 1;
    final sim = d?.pointsFor(amount, nth);
    final overview = ref.watch(loyaltyOverviewProvider).value;
    const gap = SizedBox(height: MmSpace.s3);
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(MmSizes.pageGutter),
            children: [
              // 1. État du programme, en tête.
              MmTile(
                highlighted: _enabled,
                children: [
                  MmSettingSwitch(
                    key: const ValueKey('fi-enabled'),
                    label: 'Programme de fidélité',
                    hint: _enabled
                        ? 'Actif : les clients voient et utilisent leurs points.'
                        : 'En pause : l’application ne montre pas les points.',
                    strong: true,
                    value: _enabled,
                    onChanged: (v) => setState(() => _enabled = v),
                  ),
                ],
              ),
              gap,
              // 2. Gagner.
              MmTile(
                title: 'Gagner des points',
                icon: Icons.star_border,
                children: [
                  MmSettingSwitch(
                    key: const ValueKey('fi-amount-on'),
                    label: 'Selon le montant payé',
                    strong: true,
                    value: _amountOn,
                    onChanged: (v) => setState(() => _amountOn = v),
                  ),
                  MmSettingRow(
                    label: 'Points gagnés',
                    enabled: _amountOn,
                    child: _num('amount_points', 'pts', width: 96),
                  ),
                  MmSettingRow(
                    label: 'Par tranche de',
                    enabled: _amountOn,
                    child: _num('amount_per', 'FCFA', width: 132),
                  ),
                  MmSettingRow(
                    label: 'Commande minimum',
                    hint: '0 : dès la première',
                    enabled: _amountOn,
                    child: _num('amount_min', 'FCFA', width: 132),
                  ),
                  const MmSettingDivider(),
                  MmSettingSwitch(
                    key: const ValueKey('fi-orders-on'),
                    label: 'Selon le nombre de commandes',
                    strong: true,
                    value: _ordersOn,
                    onChanged: (v) => setState(() => _ordersOn = v),
                  ),
                  MmSettingRow(
                    label: 'Par commande terminée',
                    enabled: _ordersOn,
                    child: _num('order_points', 'pts', width: 96),
                  ),
                  MmSettingRow(
                    label: 'Bonus',
                    hint: '0 : pas de bonus',
                    enabled: _ordersOn,
                    child: _num('bonus_points', 'pts', width: 96),
                  ),
                  MmSettingRow(
                    label: 'Bonus toutes les',
                    enabled: _ordersOn,
                    child: _num('bonus_every', 'cmd', width: 96),
                  ),
                  const MmSettingNote(
                    'Les deux critères s’additionnent. Montant pris en compte : articles payés, hors livraison, après '
                    'remises et points. Points crédités quand la commande est livrée ou retirée et entièrement payée.',
                  ),
                  const MmSettingDivider(),
                  MmSettingSwitch(
                    key: const ValueKey('fi-review-on'),
                    label: 'Premier avis d’une commande',
                    strong: true,
                    value: _reviewOn,
                    onChanged: (v) => setState(() => _reviewOn = v),
                  ),
                  MmSettingRow(
                    label: 'Points pour le premier avis',
                    hint: 'une fois par commande',
                    enabled: _reviewOn,
                    child: _num('review_points', 'pts', width: 96),
                  ),
                  const MmSettingNote(
                    'Le premier avis publié sur une commande rapporte ces points ; un autre avis sur la même commande '
                    'ne rapporte rien. Avis retiré ou masqué : les points sont repris.',
                  ),
                ],
              ),
              gap,
              // 3. Utiliser.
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
                  if (_mode == 'value') ...[
                    MmSettingRow(label: 'Valeur d’un point', child: _num('point_value', 'FCFA', width: 112)),
                    MmSettingRow(
                      label: 'Réduction maximale',
                      hint: 'sur le prix d’un article',
                      child: _num('max_pct', '%', width: 96),
                    ),
                    MmSettingRow(label: 'Utilisation minimale', child: _num('min_points', 'pts', width: 96)),
                  ] else ...[
                    const Row(
                      children: [
                        Expanded(child: MmSettingNote('Points')),
                        Expanded(child: MmSettingNote('Réduction')),
                        Expanded(child: MmSettingNote('Plafond')),
                        SizedBox(width: 40),
                      ],
                    ),
                    for (final (i, t) in _tiers.indexed)
                      Row(
                        spacing: 6,
                        children: [
                          Expanded(
                            child: MmNumberField(controller: t.points, unit: 'pts', label: 'Palier ${i + 1} : points'),
                          ),
                          Expanded(
                            child: MmNumberField(controller: t.pct, unit: '%', label: 'Palier ${i + 1} : réduction'),
                          ),
                          Expanded(
                            child: MmNumberField(controller: t.cap, unit: 'F', label: 'Palier ${i + 1} : plafond'),
                          ),
                          SizedBox(
                            width: 34,
                            child: IconButton(
                              tooltip: 'Retirer le palier ${i + 1}',
                              padding: EdgeInsets.zero,
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => setState(() => _tiers.removeAt(i)),
                            ),
                          ),
                        ],
                      ),
                    if (_tiers.length < 5)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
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
                      ),
                    const MmSettingNote('Plafond vide : sans plafond. 100 % = article offert.'),
                  ],
                  const MmSettingNote('Une seule réduction par commande, sur un seul article ; jamais la livraison.'),
                ],
              ),
              gap,
              // 4. Expiration et cumul.
              MmTile(
                title: 'Expiration et cumul',
                icon: Icons.schedule,
                children: [
                  MmSettingRow(
                    label: 'Validité des points',
                    hint: '0 : n’expirent jamais',
                    child: _num('expiry_months', 'mois', width: 104),
                  ),
                  MmSettingRow(
                    label: 'Prévenir le client',
                    hint: 'avant l’expiration',
                    child: _num('notice_days', 'jours', width: 104),
                  ),
                  MmSettingSwitch(
                    label: 'Cumulable avec un code promo',
                    value: _withPromo,
                    onChanged: (v) => setState(() => _withPromo = v),
                  ),
                  const MmSettingNote('Commandes passées avant l’ouverture du programme : pas de points.'),
                ],
              ),
              gap,
              // 5. Contrôle : simulateur et points en circulation.
              MmTile(
                title: 'Simulateur',
                icon: Icons.calculate_outlined,
                children: [
                  MmSettingRow(label: 'Articles payés', child: _num('sim_amount', 'FCFA', width: 140)),
                  MmSettingRow(label: 'Commande n°', child: _num('sim_nth', null, width: 80)),
                  if (sim != null)
                    Container(
                      key: const ValueKey('fi-sim'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: MmColors.surfaceMuted, borderRadius: BorderRadius.circular(10)),
                      child: Column(
                        spacing: 4,
                        children: [
                          _simLine('Selon le montant', '${sim.amount} pts'),
                          _simLine('Commande terminée', '${sim.order} pts'),
                          if (sim.bonus > 0) _simLine('Bonus', '${sim.bonus} pts'),
                          const Divider(height: 8),
                          _simLine('Total', '${sim.total} points', strong: true),
                          if (d!.valueMode)
                            Align(
                              alignment: Alignment.centerRight,
                              child: MmSettingNote('soit ${fcfa(sim.total * d.pointValue)} de réduction plus tard'),
                            ),
                        ],
                      ),
                    )
                  else
                    const MmSettingNote('Complétez les réglages pour voir la simulation.'),
                ],
              ),
              if (overview != null) ...[
                gap,
                MmTile(
                  title: 'Points en circulation',
                  icon: Icons.bar_chart,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _stat(_n(overview['points_held'] as num), 'points détenus'),
                        _stat('${_n(overview['value_fcfa'] as num)} F', 'réductions possibles'),
                        _stat(_n(overview['expiring_soon'] as num), 'expirent sous ${overview['notice_days']} j'),
                      ],
                    ),
                  ],
                ),
              ],
              if (_error != null) ...[gap, MmBanner(kind: MmBannerKind.error, message: _error!)],
            ],
          ),
        ),
        MmActionBar(
          children: [
            MmButton(
              key: const ValueKey('fi-save'),
              label: 'Enregistrer la fidélité',
              loading: _saving,
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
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
