import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format/date_time.dart';
import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_setting_row.dart';
import '../../design_system/components/mm_tabs.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../admin/data/rules_repository.dart';
import '../orders/presentation/order_parts.dart' show mmF;
import '../shops/presentation/options/option_parts.dart';
import 'offers.dart';

const _muted = TextStyle(fontSize: 13, color: MmColors.inkMuted);

typedef _Field = ({String key, String label, String unit});
typedef _Offer = ({String key, String label, String hint, bool costs, List<_Field> fields});

const _offers = <_Offer>[
  (
    key: 'offers.welcome',
    label: 'Bon de bienvenue',
    hint: 'Pour la première commande d’un nouveau client',
    costs: true,
    fields: [
      (key: 'amount', label: 'Montant du bon', unit: 'F'),
      (key: 'min', label: 'Achat minimum', unit: 'F'),
      (key: 'days', label: 'Valable pendant', unit: 'jours'),
    ],
  ),
  (
    key: 'offers.referral',
    label: 'Parrainage',
    hint: 'Récompense après la première commande livrée et le délai de retour',
    costs: true,
    fields: [
      (key: 'referrer', label: 'Bon du parrain', unit: 'F'),
      (key: 'referred', label: 'Bon du filleul', unit: 'F'),
      (key: 'min', label: 'Achat minimum', unit: 'F'),
      (key: 'days', label: 'Bons valables pendant', unit: 'jours'),
      (key: 'monthly', label: 'Récompenses par parrain et par mois', unit: 'au plus'),
    ],
  ),
  (
    key: 'offers.visits',
    label: 'Points de visite',
    hint: 'Une fois par jour dans l’application, si la fidélité est ouverte',
    costs: true,
    fields: [
      (key: 'points', label: 'Par visite', unit: 'points'),
      (key: 'monthly', label: 'Par mois, au plus', unit: 'points'),
    ],
  ),
  (
    key: 'offers.cart',
    label: 'Rappel de panier oublié',
    hint: 'Une notification, une seule fois par panier',
    costs: false,
    fields: [(key: 'hours', label: 'Après', unit: 'heures')],
  ),
];

/// Console › Paramètres › Offres aux clients.
class AdminOffersPage extends ConsumerStatefulWidget {
  const AdminOffersPage({super.key});

  static const route = '/admin/parametres/offres';
  static const title = 'Offres aux clients';

  @override
  ConsumerState<AdminOffersPage> createState() => _AdminOffersPageState();
}

class _AdminOffersPageState extends ConsumerState<AdminOffersPage> {
  final _on = <String, bool>{};
  final _values = <String, TextEditingController>{};
  bool _ready = false;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _values.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _read(Map<String, dynamic> v) {
    _ready = true;
    for (final o in _offers) {
      final m = v[o.key] is Map ? v[o.key] as Map : const {};
      _on[o.key] = m['on'] == true;
      for (final f in o.fields) {
        _values['${o.key}.${f.key}'] = TextEditingController(text: '${m[f.key] ?? ''}');
      }
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await ref.read(rulesRepositoryProvider).save({
        for (final o in _offers)
          o.key: {
            'on': _on[o.key],
            for (final f in o.fields) f.key: int.tryParse(_values['${o.key}.${f.key}']!.text.trim()),
          },
      });
      ref
        ..invalidate(rulesSettingsProvider)
        ..invalidate(myOffersProvider);
      if (mounted) MmToast.show(context, 'Offres enregistrées.', kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Enregistrement impossible.'), kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider);
    final settings = ref.watch(rulesSettingsProvider);
    if (settings.value case final v? when !_ready) _read(v);
    final allowed = !perms.hasValue || perms.value!.contains('settings.manage');
    final loyalty = ref.watch(offersResultsProvider(30)).value?.loyalty;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(
        title: const Text(AdminOffersPage.title),
        actions: [
          TextButton(
            key: const ValueKey('offers-results'),
            onPressed: () => context.push(AdminOffersResultsPage.route),
            child: const Text('Résultats'),
          ),
        ],
      ),
      bottomNavigationBar: !_ready || !allowed
          ? null
          : BottomAction(label: 'Enregistrer', loading: _busy, onPressed: _busy ? null : _save),
      body: !allowed
          ? ListView(
              padding: const EdgeInsets.all(MmSizes.pageGutter),
              children: const [
                MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Paramètres ».'),
              ],
            )
          : !_ready
          ? OptionBody<Map<String, dynamic>>(
              value: settings,
              retry: () => ref.invalidate(rulesSettingsProvider),
              builder: (_) => const SizedBox.shrink(),
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (final o in _offers) ...[
                  MmPanel(
                    children: [
                      SwitchRow(
                        key: ValueKey(o.key),
                        divider: false,
                        label: o.label,
                        hint: o.hint,
                        value: _on[o.key]!,
                        onChanged: (v) => setState(() => _on[o.key] = v),
                      ),
                      for (final f in o.fields)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: MmSettingRow(
                            label: f.label,
                            child: SizedBox(
                              width: 130,
                              child: TextField(
                                key: ValueKey('${o.key}.${f.key}'),
                                controller: _values['${o.key}.${f.key}'],
                                textAlign: TextAlign.end,
                                keyboardType: TextInputType.number,
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                decoration: InputDecoration(isDense: true, suffixText: f.unit),
                              ),
                            ),
                          ),
                        ),
                      if (o.key == 'offers.visits' && loyalty == false)
                        const Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Text('La fidélité est fermée : aucun point ne sera donné.', style: _muted),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                const MmSettingNote(
                  'BurkiBuy paie les bons et les points : le vendeur reçoit son montant entier. Un bon vaut pour une '
                  'seule personne et l’achat minimum doit valoir au moins deux fois le bon.',
                ),
              ],
            ),
    );
  }
}

class AdminOffersResultsPage extends ConsumerStatefulWidget {
  const AdminOffersResultsPage({super.key});

  static const route = '/admin/parametres/offres/resultats';

  @override
  ConsumerState<AdminOffersResultsPage> createState() => _AdminOffersResultsPageState();
}

class _AdminOffersResultsPageState extends ConsumerState<AdminOffersResultsPage> {
  int _days = 30;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MmColors.surfaceMuted,
    appBar: AppBar(title: const Text('Résultats')),
    body: OptionBody(
      value: ref.watch(offersResultsProvider(_days)),
      retry: () => ref.invalidate(offersResultsProvider(_days)),
      builder: (r) => MmTabList(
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
          for (final (key, label) in const [
            ('welcome', 'Bons de bienvenue'),
            ('referrer', 'Bons des parrains'),
            ('referred', 'Bons des filleuls'),
          ])
            if (r.vouchers[key] case final v?)
              MmPanel(
                title: label,
                children: [
                  _Line('Donnés', '${v.given}'),
                  _Line('Utilisés', '${v.used}'),
                  _Line('Coût pour BurkiBuy', mmF(v.cost)),
                  _Line('Montant commandé', mmF(v.sales)),
                ],
              ),
          MmPanel(
            title: 'Parrainage',
            children: [_Line('Inscrits avec un code', '${r.joined}'), _Line('Récompensés', '${r.rewarded}')],
          ),
          MmPanel(
            title: 'Points de visite',
            children: [_Line('Visiteurs', '${r.visitors}'), _Line('Points donnés', '${r.visitPoints}')],
          ),
          MmPanel(
            title: 'Paniers oubliés',
            children: [
              _Line('Personnes prévenues', '${r.carts}'),
              _Line('Ont commandé dans les 48 heures', '${r.cartOrders}'),
            ],
          ),
        ],
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
      ],
    ),
  );
}

/// Console › Ventes de saison : prêtes d'avance, ouvertes une par une.
class AdminSeasonsPage extends ConsumerWidget {
  const AdminSeasonsPage({super.key});

  static const route = '/admin/ventes-de-saison';
  static const title = 'Ventes de saison';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void edit([SeasonSale? s]) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _SeasonForm(s)));
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text(title)),
      bottomNavigationBar: BottomAction(
        key: const ValueKey('season-new'),
        label: 'Nouvelle vente',
        icon: Icons.add,
        onPressed: edit,
      ),
      body: OptionBody(
        value: ref.watch(adminSeasonsProvider),
        retry: () => ref.invalidate(adminSeasonsProvider),
        builder: (list) => MmTabList(
          children: [
            for (final s in list)
              MmPanel(
                key: ValueKey('season-${s.id}'),
                children: [
                  InkWell(
                    onTap: () => edit(s),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                              Text('Du ${mmDateTime(s.startsAt)}\nau ${mmDateTime(s.endsAt)}', style: _muted),
                              if (s.products > 0)
                                Text(
                                  '${s.products} article${s.products > 1 ? 's' : ''} de ${s.shops} '
                                  'boutique${s.shops > 1 ? 's' : ''}',
                                ),
                            ],
                          ),
                        ),
                        switch (s.state) {
                          'open' => const MmStatusPill(label: 'En cours', kind: MmPillKind.ok),
                          'planned' => const MmStatusPill(label: 'À venir', kind: MmPillKind.info),
                          'ended' => const MmStatusPill(label: 'Terminée', kind: MmPillKind.mute),
                          _ => const MmStatusPill(label: 'Coupée', kind: MmPillKind.mute),
                        },
                        const Icon(Icons.chevron_right, color: MmColors.inkMuted),
                      ],
                    ),
                  ),
                  if (s.active && s.state != 'ended')
                    Align(
                      alignment: Alignment.centerLeft,
                      child: s.invited
                          ? const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text('Vendeurs invités', style: _muted),
                            )
                          : TextButton(
                              key: ValueKey('invite-${s.id}'),
                              onPressed: () async {
                                if (!await confirmOption(
                                      context,
                                      'Inviter les vendeurs ?',
                                      'Chaque boutique ouverte reçoit une notification, une seule fois.',
                                      'Inviter',
                                    ) ||
                                    !context.mounted) {
                                  return;
                                }
                                try {
                                  final n = await ref.read(offersRepositoryProvider).inviteSeason(s.id!);
                                  ref.invalidate(adminSeasonsProvider);
                                  if (context.mounted) {
                                    MmToast.show(
                                      context,
                                      '$n vendeur${n > 1 ? 's' : ''} prévenu${n > 1 ? 's' : ''}.',
                                      kind: MmBannerKind.success,
                                    );
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    MmToast.show(
                                      context,
                                      mmErrorMessage(e, 'Envoi impossible.'),
                                      kind: MmBannerKind.error,
                                    );
                                  }
                                }
                              },
                              child: const Text('Inviter les vendeurs'),
                            ),
                    ),
                ],
              ),
            const MmSettingNote(
              'Vérifiez les dates avant d’ouvrir : la Tabaski suit la lune. Une vente s’affiche sur l’accueil quand '
              'elle est ouverte, commencée, et qu’au moins un article y est en promotion. Pour vos propres articles : '
              'Promotions et codes, Nouvelle, puis choisissez la vente.',
            ),
          ],
        ),
      ),
    );
  }
}

class _SeasonForm extends ConsumerStatefulWidget {
  const _SeasonForm(this.initial);

  final SeasonSale? initial;

  @override
  ConsumerState<_SeasonForm> createState() => _SeasonFormState();
}

class _SeasonFormState extends ConsumerState<_SeasonForm> {
  late final _name = TextEditingController(text: widget.initial?.name);
  late final _message = TextEditingController(text: widget.initial?.message);
  late DateTime _from = widget.initial?.startsAt ?? _start(DateTime.now().add(const Duration(days: 7)));
  late DateTime _to = widget.initial?.endsAt ?? _end(DateTime.now().add(const Duration(days: 21)));
  late bool _active = widget.initial?.active ?? false;
  bool _busy = false;

  static DateTime _start(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime _end(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59);

  @override
  void dispose() {
    _name.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _pick({required bool first}) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
      initialDate: first ? _from : _to,
    );
    if (d != null && mounted) setState(() => first ? _from = _start(d) : _to = _end(d));
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      ref
        ..invalidate(adminSeasonsProvider)
        ..invalidate(seasonNowProvider)
        ..invalidate(seasonsToJoinProvider);
      if (!mounted) return;
      MmToast.show(context, done, kind: MmBannerKind.success);
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      MmToast.show(context, mmErrorMessage(e, 'Enregistrement impossible.'), kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.initial?.id;
    Widget date(String key, String label, DateTime d, {required bool first}) => InkWell(
      key: ValueKey(key),
      onTap: () => _pick(first: first),
      child: InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: Text(mmDateTime(d)),
      ),
    );
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(
        title: Text(id == null ? 'Nouvelle vente' : 'Modifier la vente'),
        actions: [
          if (id != null)
            IconButton(
              tooltip: 'Supprimer la vente',
              icon: const Icon(Icons.delete_outline, color: MmColors.error),
              onPressed: _busy
                  ? null
                  : () async {
                      if (await confirmOption(
                        context,
                        'Supprimer cette vente ?',
                        'Les promotions des articles continuent jusqu’à leur fin.',
                        'Supprimer',
                      )) {
                        await _run(() => ref.read(offersRepositoryProvider).deleteSeason(id), 'Vente supprimée.');
                      }
                    },
            ),
        ],
      ),
      bottomNavigationBar: BottomAction(
        label: 'Enregistrer',
        loading: _busy,
        onPressed: _busy
            ? null
            : () => _run(
                () => ref
                    .read(offersRepositoryProvider)
                    .saveSeason(
                      SeasonSale(
                        id: id,
                        name: _name.text,
                        message: _message.text,
                        startsAt: _from,
                        endsAt: _to,
                        active: _active,
                      ),
                    ),
                'Vente enregistrée.',
              ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          MmPanel(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  TextField(
                    key: const ValueKey('season-name'),
                    controller: _name,
                    maxLength: 40,
                    decoration: const InputDecoration(labelText: 'Nom de la vente'),
                  ),
                  TextField(
                    key: const ValueKey('season-message'),
                    controller: _message,
                    maxLength: 120,
                    minLines: 2,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Phrase sous le nom (facultatif)'),
                  ),
                  date('season-from', 'Début', _from, first: true),
                  date('season-to', 'Fin', _to, first: false),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          MmPanel(
            children: [
              SwitchRow(
                key: const ValueKey('season-active'),
                divider: false,
                label: 'Ouvrir la vente',
                hint: 'Les vendeurs peuvent y mettre leurs articles ; les clients la voient à partir du début',
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
