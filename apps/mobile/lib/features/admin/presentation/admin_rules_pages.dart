import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/format/date_time.dart';
import '../../../core/rules/app_rules.dart';
import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_setting_row.dart';
import '../../../design_system/components/mm_tabs.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/components/mm_v2.dart' show mmAmount, mmErrorMessage;
import '../../../design_system/tokens.g.dart';
import '../../banners/banner_editor.dart' show pickMoment;
import '../../catalog/presentation/shop/shop_providers.dart' show deliveryLeadProvider;
import '../../home/presentation/notice_strip.dart' show NoticeBanner;
import '../../shops/admin/market_admin.dart' show marketSettingsProvider, parseRate;
import '../../shops/presentation/options/option_parts.dart';
import '../../shops/shop_options.dart' show DayHours, dayHoursLabel;
import '../../shops/shops.dart' show marketplaceInfoProvider, rateLabel;
import '../data/rules_repository.dart';

/// Pages de la console ajoutées au lot 5 (maquettes L5-18 à L5-21), mêmes réglages que sur le Web.
int? _int(String s) => int.tryParse(s.replaceAll(RegExp(r'\s'), ''));

/// Charge les réglages, puis montre la page ; réservée à « Modifier les paramètres ».
class _RulesPage extends ConsumerWidget {
  const _RulesPage({required this.title, required this.builder});

  final String title;
  final Widget Function(Map<String, dynamic>) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider);
    if (perms.hasValue && !perms.value!.contains('settings.manage')) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const Padding(
          padding: EdgeInsets.all(MmSizes.pageGutter),
          child: MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Paramètres ».'),
        ),
      );
    }
    return switch (ref.watch(rulesSettingsProvider)) {
      AsyncValue(value: final v?) => builder(v),
      final other => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: OptionBody<Map<String, dynamic>>(
          value: other,
          retry: () => ref.invalidate(rulesSettingsProvider),
          builder: (_) => const SizedBox.shrink(),
        ),
      ),
    };
  }
}

/// Enregistre, relit ce qui en dépend et ferme la page.
Future<bool> _save(BuildContext context, WidgetRef ref, Map<String, dynamic> values, {bool close = true}) async {
  try {
    await ref.read(rulesRepositoryProvider).save(values);
    ref
      ..invalidate(rulesSettingsProvider)
      ..invalidate(marketSettingsProvider)
      ..invalidate(deliveryLeadProvider)
      ..invalidate(appRulesProvider);
    if (!context.mounted) return true;
    MmToast.show(context, 'Réglages enregistrés.', kind: MmBannerKind.success);
    if (close) context.pop();
    return true;
  } catch (e) {
    if (context.mounted) {
      MmToast.show(context, mmErrorMessage(e, 'Enregistrement impossible.'), kind: MmBannerKind.error);
    }
    return false;
  }
}

// ------------------------------------------------------------------------------------------------ Livraison
class AdminDeliveryRulesPage extends StatelessWidget {
  const AdminDeliveryRulesPage({super.key});

  static const route = '/admin/parametres/livraison-offerte';
  static const title = 'Livraison offerte et heures';

  @override
  Widget build(BuildContext context) => _RulesPage(
    title: title,
    builder: (v) => _DeliveryForm(v: v),
  );
}

class _DeliveryForm extends ConsumerStatefulWidget {
  const _DeliveryForm({required this.v});

  final Map<String, dynamic> v;

  @override
  ConsumerState<_DeliveryForm> createState() => _DeliveryFormState();
}

class _DeliveryFormState extends ConsumerState<_DeliveryForm> {
  static const DayHours _usual = (open: '08:00', close: '18:00');
  static const _groups = <(String, List<int>)>[
    ('Lundi à vendredi', [1, 2, 3, 4, 5]),
    ('Samedi', [6]),
    ('Dimanche', [7]),
  ];

  late bool _free = widget.v['delivery.free_enabled'] == true;
  late final _min = TextEditingController(text: mmAmount(widget.v['delivery.free_min'] as num? ?? 25000));
  late final _minShop = TextEditingController(text: mmAmount(widget.v['orders.min_shop_amount'] as num? ?? 0));
  late final Set<String> _cities = {for (final c in widget.v['delivery.free_cities'] as List? ?? const []) c as String};
  late String _payer = widget.v['delivery.free_payer'] == 'shop' ? 'shop' : 'platform';
  late final Map<int, DayHours?> _days = {
    for (final (_, d) in _groups)
      d.first: switch ((widget.v['delivery.service_hours'] as Map?)?['${d.first}']) {
        final List<dynamic> h when h.length == 2 => (open: h[0] as String, close: h[1] as String),
        _ => null,
      },
  };
  late final List<({String date, String name})> _off = [
    for (final h in (widget.v['delivery.holidays'] as List? ?? const []).cast<Map<String, dynamic>>())
      (date: h['date'] as String, name: h['name'] as String? ?? ''),
  ];
  bool _busy = false;

  @override
  void dispose() {
    _min.dispose();
    _minShop.dispose();
    super.dispose();
  }

  List<String> get _allCities => [for (final c in widget.v['address.cities'] as List? ?? const []) c as String];

  Future<void> _pickCities() => showOptionSheet<void>(
    context,
    'Villes de la livraison offerte',
    (_) => StatefulBuilder(
      builder: (_, refresh) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Aucune ville choisie : offerte partout.', style: TextStyle(color: MmColors.inkMuted)),
          for (final c in _allCities)
            SwitchRow(
              label: c,
              value: _cities.contains(c),
              onChanged: (v) {
                setState(() => v ? _cities.add(c) : _cities.remove(c));
                refresh(() {});
              },
            ),
        ],
      ),
    ),
  );

  Future<String?> _time(String now, String help) async {
    final p = now.split(':');
    final t = await showTimePicker(
      context: context,
      helpText: help,
      initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
    );
    return t == null ? null : '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';
  }

  Future<void> _editDay(String label, int day) async {
    final now = _days[day];
    final open = await showOptionSheet<bool>(
      context,
      label,
      (c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          MmButton(
            key: const ValueKey('day-hours'),
            label: 'Choisir les heures',
            onPressed: () => Navigator.pop(c, true),
          ),
          MmButton(
            key: const ValueKey('day-off'),
            label: 'Pas de livraison',
            variant: MmButtonVariant.secondary,
            onPressed: () => Navigator.pop(c, false),
          ),
        ],
      ),
    );
    if (open == null || !mounted) return;
    if (!open) return setState(() => _days[day] = null);
    final from = await _time((now ?? _usual).open, '$label, début');
    if (from == null || !mounted) return;
    final to = await _time((now ?? _usual).close, '$label, fin');
    if (to == null || !mounted) return;
    if (from.compareTo(to) >= 0) {
      MmToast.show(context, 'L’heure de fin doit suivre l’heure de début.', kind: MmBannerKind.error);
      return;
    }
    setState(() => _days[day] = (open: from, close: to));
  }

  Future<void> _holidays() => showOptionSheet<void>(
    context,
    'Jours fériés',
    (sheet) => StatefulBuilder(
      builder: (_, refresh) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          if (_off.isEmpty) const Text('Aucun jour férié.'),
          for (final h in _off)
            Row(
              children: [
                Expanded(
                  child: Text(
                    [_dayLabel(h.date), if (h.name.isNotEmpty) h.name].join(', '),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: 'Retirer',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    setState(() => _off.remove(h));
                    refresh(() {});
                  },
                ),
              ],
            ),
          MmButton(
            key: const ValueKey('holiday-add'),
            label: 'Ajouter un jour',
            icon: Icons.add,
            variant: MmButtonVariant.secondary,
            onPressed: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: sheet,
                firstDate: now,
                lastDate: now.add(const Duration(days: 730)),
                initialDate: now,
              );
              if (d == null || !sheet.mounted) return;
              final name = await _askName(sheet);
              if (name == null || !mounted) return;
              final key = '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
              setState(() {
                _off
                  ..removeWhere((h) => h.date == key)
                  ..add((date: key, name: name))
                  ..sort((a, b) => a.date.compareTo(b.date));
              });
              refresh(() {});
            },
          ),
        ],
      ),
    ),
  );

  static String _dayLabel(String iso) => iso.split('-').reversed.join('/');

  static Future<String?> _askName(BuildContext context) {
    var name = '';
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Nom du jour'),
        content: TextField(
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(hintText: 'Ex. Tabaski (facultatif)'),
          onChanged: (v) => name = v,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(c, name.trim()), child: const Text('Ajouter')),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    final min = _int(_min.text), shop = _int(_minShop.text);
    if (min == null || shop == null) {
      return MmToast.show(context, 'Montants : un nombre entier en francs.', kind: MmBannerKind.error);
    }
    setState(() => _busy = true);
    await _save(context, ref, {
      'delivery.free_enabled': _free,
      'delivery.free_min': min,
      'delivery.free_cities': [
        for (final c in _allCities)
          if (_cities.contains(c)) c,
      ],
      'delivery.free_payer': _payer,
      'orders.min_shop_amount': shop,
      'delivery.service_hours': {
        for (final (_, days) in _groups)
          if (_days[days.first] case final h?)
            for (final d in days) '$d': [h.open, h.close],
      },
      'delivery.holidays': [
        for (final h in _off) {'date': h.date, 'name': h.name},
      ],
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MmColors.surfaceMuted,
    appBar: AppBar(title: const Text(AdminDeliveryRulesPage.title)),
    bottomNavigationBar: BottomAction(label: 'Enregistrer', loading: _busy, onPressed: _busy ? null : _submit),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          MmPanel(
            children: [
              SwitchRow(
                key: const ValueKey('free-on'),
                divider: false,
                label: 'Livraison offerte',
                value: _free,
                onChanged: (v) => setState(() => _free = v),
              ),
              const MmSettingDivider(),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: MmSettingRow(
                  label: 'Dès un achat de',
                  hint: 'Par boutique, après réduction',
                  child: MmNumberField(
                    key: const ValueKey('free-min'),
                    controller: _min,
                    unit: 'F',
                    label: 'Dès un achat de',
                  ),
                ),
              ),
              OptionRow(
                key: const ValueKey('free-cities'),
                icon: Icons.place_outlined,
                tone: MmTone.ok,
                label: 'Villes',
                value: _cities.isEmpty ? 'Toutes les villes' : _allCities.where(_cities.contains).join(', '),
                onTap: _pickCities,
              ),
              const Padding(
                padding: EdgeInsets.only(top: 8, bottom: 6),
                child: Text('Qui paie le livreur', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              SegmentedButton<String>(
                key: const ValueKey('free-payer'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'platform', label: Text('BurkiBuy')),
                  ButtonSegment(value: 'shop', label: Text('La boutique')),
                ],
                selected: {_payer},
                onSelectionChanged: (s) => setState(() => _payer = s.first),
              ),
              const SizedBox(height: 6),
            ],
          ),
          MmPanel(
            title: 'Commande minimum',
            children: [
              MmSettingRow(
                label: 'Montant par boutique',
                hint: '0 : pas de minimum',
                child: MmNumberField(
                  key: const ValueKey('min-shop'),
                  controller: _minShop,
                  unit: 'F',
                  label: 'Montant minimum par boutique',
                ),
              ),
            ],
          ),
          MmPanel(
            title: 'Heures de service',
            children: [
              for (final (label, days) in _groups)
                OptionRow(
                  key: ValueKey('day-${days.first}'),
                  icon: _days[days.first] == null ? Icons.nightlight_outlined : Icons.schedule_rounded,
                  tone: _days[days.first] == null ? MmTone.mute : MmTone.info,
                  label: label,
                  value: switch (_days[days.first]) {
                    final h? => dayHoursLabel(h),
                    null => 'Pas de livraison',
                  },
                  onTap: () => _editDay(label, days.first),
                ),
              OptionRow(
                key: const ValueKey('holidays'),
                icon: Icons.event_outlined,
                tone: MmTone.wait,
                label: 'Jours fériés',
                value: _off.isEmpty
                    ? 'Aucun jour prévu'
                    : '${_off.length} jour${_off.length > 1 ? 's prévus' : ' prévu'}',
                onTap: _holidays,
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: MmSettingNote(
                  _days.values.every((h) => h == null)
                      ? 'Aucun jour choisi : les délais comptent toutes les heures.'
                      : 'Les délais annoncés aux clients ne comptent que ces heures.',
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

// ------------------------------------------------------------------------------------------------ Bandeau
class AdminNoticePage extends StatelessWidget {
  const AdminNoticePage({super.key});

  static const route = '/admin/parametres/bandeau';
  static const title = 'Bandeau et maintenance';

  @override
  Widget build(BuildContext context) => _RulesPage(
    title: title,
    builder: (v) => _NoticeForm(v: v),
  );
}

class _NoticeForm extends ConsumerStatefulWidget {
  const _NoticeForm({required this.v});

  final Map<String, dynamic> v;

  @override
  ConsumerState<_NoticeForm> createState() => _NoticeFormState();
}

class _NoticeFormState extends ConsumerState<_NoticeForm> {
  late final _start = AppNotice.fromJson(widget.v['app.notice']);
  late final _off = Maintenance.fromJson(widget.v['app.maintenance']);
  late bool _on = _start.on;
  late final _text = TextEditingController(text: _start.text);
  late String _color = _start.color;
  late String _link = _start.link;
  late DateTime? _from = _start.from;
  late DateTime? _to = _start.to;
  late bool _closed = _off.on;
  late final _message = TextEditingController(text: _off.message);
  late DateTime? _until = _off.until;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    _message.dispose();
    super.dispose();
  }

  AppNotice get _notice =>
      AppNotice(on: _on, text: _text.text.trim(), color: _color, link: _link, from: _from, to: _to);
  Maintenance get _maintenance => Maintenance(on: _closed, message: _message.text, until: _until);

  Future<void> _close(bool v) async {
    if (!v) return setState(() => _closed = false);
    int? carts;
    try {
      carts = await ref.read(rulesRepositoryProvider).openCarts();
    } catch (_) {}
    if (!mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (_) => _CloseDialog(carts: carts ?? 0),
    );
    if (yes != true || !mounted) return;
    // Fermée tout de suite, comme l'annonce la fenêtre.
    setState(() => _busy = true);
    final ok = await _save(context, ref, {
      'app.maintenance': Maintenance(on: true, message: _message.text, until: _until).toJson(),
    }, close: false);
    if (mounted) {
      setState(() {
        _busy = false;
        if (ok) _closed = true;
      });
    }
  }

  Future<void> _submit() async {
    if (_on && _text.text.trim().isEmpty) {
      return MmToast.show(context, 'Écrivez le texte du bandeau.', kind: MmBannerKind.error);
    }
    if (_from != null && _to != null && !_to!.isAfter(_from!)) {
      return MmToast.show(context, 'Bandeau : la fin doit suivre le début.', kind: MmBannerKind.error);
    }
    setState(() => _busy = true);
    await _save(context, ref, {'app.notice': _notice.toJson(), 'app.maintenance': _maintenance.toJson()});
    if (mounted) setState(() => _busy = false);
  }

  Widget _moment(String label, DateTime? value, ValueChanged<DateTime?> onChanged, {String empty = 'Tout de suite'}) =>
      InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () async {
          final d = await pickMoment(context, initial: value);
          if (d != null && mounted) onChanged(d);
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: value == null
                ? const Icon(Icons.event_outlined)
                : IconButton(tooltip: 'Effacer', icon: const Icon(Icons.close), onPressed: () => onChanged(null)),
          ),
          child: Text(value == null ? empty : mmDateTime(value)),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MmColors.surfaceMuted,
    appBar: AppBar(title: const Text(AdminNoticePage.title)),
    bottomNavigationBar: BottomAction(label: 'Enregistrer', loading: _busy, onPressed: _busy ? null : _submit),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          MmPanel(
            children: [
              SwitchRow(
                key: const ValueKey('notice-on'),
                divider: false,
                label: 'Bandeau d’information',
                value: _on,
                onChanged: (v) => setState(() => _on = v),
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: NoticeBanner(notice: _notice),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('notice-text'),
                controller: _text,
                minLines: 3,
                maxLines: 5,
                maxLength: 160,
                decoration: const InputDecoration(labelText: 'Texte'),
                onChanged: (_) => setState(() {}),
              ),
              Wrap(
                spacing: 2,
                children: [
                  for (final MapEntry(key: k, value: c) in noticeColors.entries)
                    Semantics(
                      label: c.label,
                      selected: _color == k,
                      button: true,
                      child: InkResponse(
                        key: ValueKey('color-$k'),
                        onTap: () => setState(() => _color = k),
                        child: Container(
                          width: 48,
                          height: 48,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: _color == k ? MmColors.ink : Colors.transparent, width: 2),
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: c.bg,
                              shape: BoxShape.circle,
                              border: Border.all(color: MmColors.border),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              _moment('Affiché du', _from, (d) => setState(() => _from = d)),
              const SizedBox(height: 12),
              _moment('Au', _to, (d) => setState(() => _to = d), empty: 'Sans fin'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('notice-link'),
                initialValue: _link,
                decoration: const InputDecoration(labelText: 'Ouvre (facultatif)'),
                items: [
                  for (final MapEntry(:key, :value) in noticeLinks.entries)
                    DropdownMenuItem(value: key, child: Text(value)),
                ],
                onChanged: (v) => setState(() => _link = v ?? 'none'),
              ),
              const SizedBox(height: 6),
            ],
          ),
          MmPanel(
            children: [
              SwitchRow(
                key: const ValueKey('maintenance-on'),
                divider: false,
                label: 'Mode maintenance',
                value: _closed,
                onChanged: _busy ? null : _close,
              ),
              TextField(
                key: const ValueKey('maintenance-message'),
                controller: _message,
                minLines: 3,
                maxLines: 5,
                maxLength: 300,
                decoration: const InputDecoration(labelText: 'Message aux clients'),
              ),
              _moment('Retour prévu', _until, (d) => setState(() => _until = d), empty: 'Pas de date annoncée'),
              const SizedBox(height: 10),
              const MmSettingNote(
                'Les clients voient cette page et ne peuvent plus commander. L’équipe garde la console, les vendeurs '
                'gardent leurs commandes en cours.',
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// « Passer en maintenance ? » : confirmé en tapant FERMER.
class _CloseDialog extends StatefulWidget {
  const _CloseDialog({required this.carts});

  final int carts;

  @override
  State<_CloseDialog> createState() => _CloseDialogState();
}

class _CloseDialogState extends State<_CloseDialog> {
  String _typed = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Passer en maintenance ?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        const Text('Le site et l’application ferment tout de suite pour les clients.'),
        if (widget.carts > 0)
          Text(
            widget.carts > 1
                ? '${widget.carts} clients ont un panier en cours. Il est gardé.'
                : '1 client a un panier en cours. Il est gardé.',
            style: TextStyle(color: MmTone.wait.foreground, fontWeight: FontWeight.w600),
          ),
        TextField(
          key: const ValueKey('close-word'),
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [LengthLimitingTextInputFormatter(10)],
          decoration: const InputDecoration(labelText: 'Tapez FERMER pour confirmer'),
          onChanged: (v) => setState(() => _typed = v.trim()),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(
        key: const ValueKey('close-go'),
        style: FilledButton.styleFrom(backgroundColor: MmColors.error),
        onPressed: _typed == 'FERMER' ? () => Navigator.pop(context, true) : null,
        child: const Text('Fermer aux clients'),
      ),
    ],
  );
}

// ------------------------------------------------------------------------------------------------ Commission
class AdminCommissionPage extends ConsumerWidget {
  const AdminCommissionPage({super.key});

  static const route = '/admin/parametres/commission';

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (ref.watch(categoryRatesProvider)) {
    AsyncValue(value: final v?) => _CommissionForm(rates: v),
    final other => Scaffold(
      appBar: AppBar(title: const Text('Commission')),
      body: OptionBody<CategoryRates>(
        value: other,
        retry: () => ref.invalidate(categoryRatesProvider),
        builder: (_) => const SizedBox.shrink(),
      ),
    ),
  };
}

class _CommissionForm extends ConsumerStatefulWidget {
  const _CommissionForm({required this.rates});

  final CategoryRates rates;

  @override
  ConsumerState<_CommissionForm> createState() => _CommissionFormState();
}

class _CommissionFormState extends ConsumerState<_CommissionForm> {
  static String _plain(num? r) => r == null ? '' : rateLabel(r).replaceAll(' %', '').trim();

  late final _general = TextEditingController(text: _plain(widget.rates.general));
  late final Map<String, TextEditingController?> _own = {
    for (final c in widget.rates.categories) c.id: c.rate == null ? null : TextEditingController(text: _plain(c.rate)),
  };
  bool _busy = false;

  @override
  void dispose() {
    _general.dispose();
    for (final c in _own.values) {
      c?.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final general = parseRate(_general.text);
    final changed = <String, num?>{};
    var bad = general == null;
    for (final c in widget.rates.categories) {
      final field = _own[c.id];
      final rate = field == null ? null : parseRate(field.text);
      if (field != null && rate == null) bad = true;
      if (rate != c.rate) changed[c.id] = rate;
    }
    if (bad) {
      return MmToast.show(context, 'Un taux entre 0 et 100, avec deux décimales au plus.', kind: MmBannerKind.error);
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(rulesRepositoryProvider)
          .saveRates(general: general == widget.rates.general ? null : general, categories: changed);
      ref
        ..invalidate(categoryRatesProvider)
        ..invalidate(marketSettingsProvider)
        ..invalidate(marketplaceInfoProvider);
      if (!mounted) return;
      MmToast.show(context, 'Commission enregistrée.', kind: MmBannerKind.success);
      context.pop();
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Enregistrement impossible.'), kind: MmBannerKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final edit = widget.rates.canEdit;
    final own = _own.values.nonNulls.length;
    Widget field(String key, String label, TextEditingController c) => IgnorePointer(
      ignoring: !edit,
      child: MmNumberField(key: ValueKey(key), controller: c, unit: '%', width: 96, label: label),
    );
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Commission')),
      bottomNavigationBar: BottomAction(
        label: 'Enregistrer',
        loading: _busy,
        onPressed: _busy || !edit ? null : _submit,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (!edit) const MmBanner(kind: MmBannerKind.info, message: 'Demande le droit « Régler la commission ».'),
            MmPanel(
              children: [
                MmSettingRow(
                  label: 'Taux général',
                  hint: 'Sur le prix des articles, sans la livraison',
                  child: field('general', 'Taux général', _general),
                ),
              ],
            ),
            MmPanel(
              title: 'Par catégorie',
              trailing: own == 0
                  ? null
                  : Text(
                      own > 1 ? '$own taux propres' : '1 taux propre',
                      style: const TextStyle(color: MmColors.inkMuted),
                    ),
              children: [
                for (final c in widget.rates.categories) ...[
                  const MmSettingDivider(),
                  if (_own[c.id] case final ctl?)
                    Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: MmSettingRow(label: c.name, child: field('rate-${c.id}', c.name, ctl)),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Reprendre le taux général',
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: !edit ? null : () => setState(() => _own[c.id] = null),
                        ),
                      ],
                    )
                  else
                    InkWell(
                      key: ValueKey('own-${c.id}'),
                      onTap: !edit
                          ? null
                          : () => setState(() => _own[c.id] = TextEditingController(text: _general.text)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: MmSettingRow(
                          label: c.name,
                          hint: 'Taux général',
                          child: const Icon(Icons.chevron_right, color: MmColors.inkMuted),
                        ),
                      ),
                    ),
                ],
              ],
            ),
            const Text(
              'Le taux d’une boutique passe avant celui de la catégorie. Vaut pour les prochaines commandes.',
              style: TextStyle(color: MmColors.inkMuted),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------------------------------------ Alertes
class AdminTeamAlertsPage extends StatelessWidget {
  const AdminTeamAlertsPage({super.key});

  static const route = '/admin/parametres/alertes';
  static const title = 'Alertes de l’équipe';

  @override
  Widget build(BuildContext context) => _RulesPage(
    title: title,
    builder: (v) => _AlertsForm(v: v),
  );
}

class _AlertsForm extends ConsumerStatefulWidget {
  const _AlertsForm({required this.v});

  final Map<String, dynamic> v;

  @override
  ConsumerState<_AlertsForm> createState() => _AlertsFormState();
}

class _AlertsFormState extends ConsumerState<_AlertsForm> {
  late final Map<String, List<String>> _who = {
    for (final MapEntry(:key, :value) in (widget.v['team.alerts'] as Map? ?? const {}).entries)
      key as String: [for (final r in value as List) r as String],
  };
  late bool _digest = widget.v['team.digest_enabled'] != false;
  late int _hour = (widget.v['team.digest_hour'] as num? ?? 19).toInt();

  Future<void> _edit(String key, String label) async {
    final roles = {...?_who[key]};
    final ok = await showOptionSheet<bool>(
      context,
      label,
      (c) => StatefulBuilder(
        builder: (_, refresh) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Qui reçoit cette alerte ?', style: TextStyle(color: MmColors.inkMuted)),
            for (final MapEntry(key: r, value: name) in alertRoles.entries)
              SwitchRow(
                key: ValueKey('role-$r'),
                label: name,
                value: roles.contains(r),
                onChanged: (v) => refresh(() => v ? roles.add(r) : roles.remove(r)),
              ),
            const SizedBox(height: 10),
            MmButton(key: const ValueKey('alert-save'), label: 'Enregistrer', onPressed: () => Navigator.pop(c, true)),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final next = {
      ..._who,
      key: [
        for (final r in alertRoles.keys)
          if (roles.contains(r)) r,
      ],
    };
    if (await _save(context, ref, {'team.alerts': next}, close: false) && mounted) {
      setState(() => _who[key] = next[key]!);
    }
  }

  Future<void> _setDigest({bool? on, int? hour}) async {
    final ok = await _save(context, ref, {
      'team.digest_enabled': on ?? _digest,
      'team.digest_hour': hour ?? _hour,
    }, close: false);
    if (ok && mounted) {
      setState(() {
        _digest = on ?? _digest;
        _hour = hour ?? _hour;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: MmColors.surfaceMuted,
    appBar: AppBar(title: const Text(AdminTeamAlertsPage.title)),
    body: ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (final MapEntry(key: group, value: items) in teamAlerts.entries) ...[
          MmPanel(
            title: group,
            children: [
              for (final (key, label) in items)
                OptionRow(
                  key: ValueKey('alert-$key'),
                  icon: _icon(key).$1,
                  tone: _icon(key).$2,
                  label: label,
                  value: switch (_who[key]) {
                    final r? when r.isNotEmpty => [for (final x in r) alertRoles[x] ?? x].join(', '),
                    _ => 'Personne',
                  },
                  onTap: () => _edit(key, label),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        MmPanel(
          title: 'Résumé du jour',
          children: [
            SwitchRow(
              key: const ValueKey('digest-on'),
              label: 'Envoyer un résumé chaque soir',
              hint: 'Ventes, encaissé, ce qui reste à faire',
              value: _digest,
              onChanged: (v) => _setDigest(on: v),
            ),
            if (_digest)
              OptionRow(
                key: const ValueKey('digest-hour'),
                icon: Icons.schedule_rounded,
                tone: MmTone.info,
                label: 'Heure',
                value: '$_hour h',
                onTap: () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(hour: _hour, minute: 0),
                  );
                  if (t != null) await _setDigest(hour: t.hour);
                },
              ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 12, 4, 24),
          child: Text(
            'Chaque personne peut couper une alerte pour elle-même. Les alertes de sécurité partent toujours.',
            style: TextStyle(color: MmColors.inkMuted),
          ),
        ),
      ],
    ),
  );

  static (IconData, MmTone) _icon(String key) => switch (key) {
    'order_new' => (MmIcons.orders, MmTone.info),
    'order_late' => (MmIcons.late, MmTone.wait),
    'delivery' => (Icons.local_shipping_outlined, MmTone.info),
    'return' => (Icons.assignment_return_outlined, MmTone.wait),
    'proof' => (MmIcons.proofs, MmTone.wait),
    'payout' => (Icons.payments_outlined, MmTone.ok),
    'payout_late' => (MmIcons.late, MmTone.bad),
    'shop_check' => (Icons.verified_outlined, MmTone.ok),
    'report' => (Icons.flag_outlined, MmTone.bad),
    'review_low' => (Icons.star_outline_rounded, MmTone.wait),
    _ => (MmIcons.lowStock, MmTone.bad),
  };
}
