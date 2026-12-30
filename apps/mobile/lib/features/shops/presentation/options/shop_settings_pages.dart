import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/format/date_time.dart';
import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/components/mm_tabs.dart';
import '../../../../design_system/components/mm_tone.dart';
import '../../../../design_system/components/mm_v2.dart';
import '../../../../design_system/tokens.g.dart';
import '../../../banners/banner_editor.dart' show pickMoment;
import '../../../payments/payment_logos.dart' show MobileMoneyLogo;
import '../../seller_money.dart';
import '../../shop_options.dart';
import '../../shops.dart';
import '../shop_form_page.dart';
import 'option_parts.dart';

const _soft = TextStyle(color: MmColors.inkMuted);

/// « 70 •• •• 01 ».
String maskedPhone(String e164) {
  final p = localPhone(e164).split(' ');
  return p.length == 4 ? '${p.first} •• •• ${p.last}' : e164;
}

/// Réglages de la boutique : une ligne par sujet (maquette L4-5).
class ShopSettingsPage extends ConsumerWidget {
  const ShopSettingsPage({super.key});

  static const route = '/ma-boutique/reglages';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(myShopProvider).value;
    void go(String route) => context.push(route);
    return Scaffold(
      appBar: AppBar(title: const Text('Réglages de la boutique')),
      body: OptionBody(
        value: ref.watch(shopOptionsProvider),
        retry: () => ref.invalidate(shopOptionsProvider),
        builder: (o) {
          final account = o.accounts.firstOrNull;
          final on = ShopNotice.values.length - o.muted.length;
          return MmTabList(
            children: [
              MmPanel(
                title: 'Ma boutique',
                children: [
                  OptionRow(
                    key: const ValueKey('settings-identity'),
                    icon: Icons.storefront_outlined,
                    tone: MmTone.ok,
                    label: 'Nom, logo et adresse',
                    value: shop == null ? null : [shop.city, ?shop.district].join(', '),
                    onTap: () => go(ShopIdentityPage.route),
                  ),
                  OptionRow(
                    key: const ValueKey('settings-hours'),
                    icon: Icons.schedule_rounded,
                    tone: MmTone.info,
                    label: 'Horaires',
                    value: o.opening?.summary ?? 'Pas encore indiqués',
                    onTap: () => go(ShopHoursPage.route),
                  ),
                  if (o.enabled.contains('pause') || o.paused)
                    OptionRow(
                      key: const ValueKey('settings-pause'),
                      icon: Icons.pause_rounded,
                      tone: MmTone.wait,
                      label: o.paused ? 'En pause' : 'Mettre en pause',
                      value: o.paused ? 'Jusqu’au ${mmDateTime(o.pausedUntil!)}' : 'Boutique ouverte',
                      onTap: () => openPauseSheet(context, ref, o),
                    ),
                ],
              ),
              MmPanel(
                title: 'Commandes et stock',
                children: [
                  OptionRow(
                    key: const ValueKey('settings-orders'),
                    icon: Icons.inventory_2_outlined,
                    tone: MmTone.info,
                    label: 'Préparation et stock bas',
                    value:
                        '${o.prepDays == 0 ? 'Le jour même' : '${o.prepDays} jour${o.prepDays > 1 ? 's' : ''}'}, '
                        'alerte à ${o.lowStock} article${o.lowStock > 1 ? 's' : ''}',
                    onTap: () => go(ShopOrdersSettingsPage.route),
                  ),
                  if (o.enabled.contains('thanks'))
                    OptionRow(
                      key: const ValueKey('settings-thanks'),
                      icon: Icons.favorite_border_rounded,
                      tone: MmTone.bad,
                      label: 'Message de remerciement',
                      value: o.thanksEnabled ? 'Envoyé après la livraison' : 'Coupé',
                      onTap: () => go(ShopOrdersSettingsPage.route),
                    ),
                ],
              ),
              MmPanel(
                title: 'Argent et alertes',
                children: [
                  OptionRow(
                    key: const ValueKey('settings-account'),
                    icon: Icons.payments_outlined,
                    tone: MmTone.ok,
                    label: 'Compte de retrait',
                    value: account == null
                        ? 'Pas encore indiqué'
                        : '${moneyMethodLabel(account.method)}, ${maskedPhone(account.phone)}',
                    onTap: () => go(ShopAccountPage.route),
                  ),
                  OptionRow(
                    key: const ValueKey('settings-notices'),
                    icon: Icons.notifications_none_rounded,
                    tone: MmTone.note,
                    label: 'Mes notifications',
                    value: '$on sur ${ShopNotice.values.length} activées',
                    onTap: () => go(ShopNoticesPage.route),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Pause : date de retour et message (maquette L4-7), ou réouverture.
Future<void> openPauseSheet(BuildContext context, WidgetRef ref, ShopOptions o) async {
  final repo = ref.read(shopOptionsRepositoryProvider);
  if (o.paused) {
    final yes = await confirmOption(
      context,
      'Rouvrir la boutique ?',
      'Les clients peuvent commander tout de suite. Ceux qui attendaient sont prévenus.',
      'Rouvrir',
    );
    if (yes && context.mounted) await runOption(context, ref, () => repo.pause(null), 'Votre boutique est rouverte.');
    return;
  }
  final r = await showOptionSheet<(DateTime, String)>(
    context,
    'Mettre la boutique en pause',
    (_) => _PauseForm(maxDays: o.pauseMaxDays),
  );
  if (r != null && context.mounted) {
    await runOption(context, ref, () => repo.pause(r.$1, r.$2), 'Boutique en pause jusqu’au ${mmDateTime(r.$1)}.');
  }
}

class _PauseForm extends StatefulWidget {
  const _PauseForm({required this.maxDays});

  final int maxDays;

  @override
  State<_PauseForm> createState() => _PauseFormState();
}

class _PauseFormState extends State<_PauseForm> {
  final _message = TextEditingController();
  int? _days = 1;
  DateTime? _date;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  /// Retour à 8 h, le jour choisi.
  DateTime? get _until {
    if (_days == null) return _date;
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + _days!, 8);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      const Text(
        'Vos articles restent visibles, mais les clients ne peuvent plus commander. Vos commandes en cours continuent.',
      ),
      const Text('Jusqu’à quand ?', style: TextStyle(fontWeight: FontWeight.w700)),
      Wrap(
        spacing: 8,
        children: [
          for (final (d, l) in const [(1, 'Demain'), (7, 'Dans 7 jours')])
            if (d <= widget.maxDays)
              ChoiceChip(label: Text(l), selected: _days == d, onSelected: (_) => setState(() => _days = d)),
          ChoiceChip(
            key: const ValueKey('pause-date'),
            label: const Text('Une date'),
            selected: _days == null,
            onSelected: (_) async {
              final at = await pickMoment(context, initial: _until, days: widget.maxDays - 1);
              if (at != null && mounted) {
                setState(() {
                  _date = at;
                  _days = null;
                });
              }
            },
          ),
        ],
      ),
      MmPanelInfo(Icons.event_outlined, 'Retour le ${mmDateTime(_until!)}'),
      TextField(
        key: const ValueKey('pause-message'),
        controller: _message,
        maxLength: 160,
        minLines: 3,
        maxLines: 4,
        decoration: const InputDecoration(
          labelText: 'Message aux clients (facultatif)',
          hintText: 'Nous sommes en congé, à très bientôt.',
        ),
      ),
      MmButton(
        key: const ValueKey('pause-save'),
        label: 'Mettre en pause',
        icon: Icons.pause_rounded,
        onPressed: () => Navigator.pop(context, (_until!, _message.text)),
      ),
    ],
  );
}

/// Jours et heures d'ouverture, jours fermés (maquette L4-6).
class ShopHoursPage extends ConsumerStatefulWidget {
  const ShopHoursPage({super.key});

  static const route = '/ma-boutique/horaires';

  @override
  ConsumerState<ShopHoursPage> createState() => _ShopHoursPageState();
}

class _ShopHoursPageState extends ConsumerState<ShopHoursPage> {
  static const DayHours _usual = (open: '08:00', close: '19:00');
  Map<int, DayHours?>? _days;
  List<ClosedDay> _closed = [];
  bool _busy = false;

  void _init(ShopOptions o) {
    if (_days != null) return;
    _days = {
      ...o.opening?.days ?? {for (var d = 1; d <= 7; d++) d: d < 7 ? _usual : null},
    };
    _closed = [...o.closedDays];
  }

  Future<String?> _time(String now, String help) async {
    final p = now.split(':');
    final t = await showTimePicker(
      context: context,
      helpText: help,
      initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
    );
    return t == null ? null : '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';
  }

  Future<void> _edit(int d) async {
    final h = _days![d] ?? _usual;
    final open = await _time(h.open, '${weekDays[d - 1]}, ouverture');
    if (open == null || !mounted) return;
    final close = await _time(h.close, '${weekDays[d - 1]}, fermeture');
    if (close == null || !mounted) return;
    setState(() => _days![d] = (open: open, close: close));
  }

  Future<void> _addClosed() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      initialDate: now,
    );
    if (d == null || !mounted || _closed.any((c) => c.date == d)) return;
    setState(() {
      _closed
        ..add((date: d, label: null))
        ..sort((a, b) => a.date.compareTo(b.date));
    });
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    String day(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
    final ok = await runOption(
      context,
      ref,
      () => ref.read(shopOptionsRepositoryProvider).update({
        'opening': Opening(_days!).toJson(),
        'closed_days': [
          for (final c in _closed) {'date': day(c.date), 'label': c.label},
        ],
      }),
      'Horaires enregistrés.',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) context.pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Horaires')),
    body: OptionBody(
      value: ref.watch(shopOptionsProvider),
      retry: () => ref.invalidate(shopOptionsProvider),
      builder: (o) {
        _init(o);
        return Column(
          children: [
            Expanded(
              child: MmTabList(
                children: [
                  MmPanel(
                    children: [
                      for (var d = 1; d <= 7; d++)
                        InkWell(
                          key: ValueKey('day-$d'),
                          onTap: _days![d] == null ? null : () => _edit(d),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 54),
                            decoration: BoxDecoration(
                              border: d == 1 ? null : const Border(top: BorderSide(color: MmColors.border)),
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 92,
                                  child: Text(weekDays[d - 1], style: const TextStyle(fontWeight: FontWeight.w600)),
                                ),
                                Expanded(
                                  child: _days![d] == null
                                      ? const Text('Fermé', style: _soft)
                                      : Text(
                                          dayHoursLabel(_days![d]!),
                                          style: const TextStyle(
                                            decoration: TextDecoration.underline,
                                            decorationColor: MmColors.disabled,
                                          ),
                                        ),
                                ),
                                Switch(
                                  value: _days![d] != null,
                                  activeTrackColor: MmColors.primary,
                                  onChanged: (v) => setState(() => _days![d] = v ? _usual : null),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  MmPanel(
                    title: 'Jours fermés',
                    trailing: TextButton(
                      key: const ValueKey('closed-add'),
                      onPressed: _addClosed,
                      child: const Text('Ajouter'),
                    ),
                    children: [
                      if (_closed.isEmpty) const Text('Aucun jour de fermeture prévu.', style: _soft),
                      for (final c in _closed)
                        MmPanelRow(
                          title: Text(c.label ?? '${weekDays[c.date.weekday - 1]} ${mmDate(c.date)}'),
                          subtitle: c.label == null ? 'Toute la journée' : '${mmDate(c.date)}, toute la journée',
                          trailing: IconButton(
                            tooltip: 'Retirer le ${mmDate(c.date)}',
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(() => _closed.remove(c)),
                          ),
                        ),
                    ],
                  ),
                  const Text(
                    'Les clients peuvent commander à toute heure. Le délai pour confirmer s’arrête à la fermeture et '
                    'repart à l’ouverture.',
                    style: _soft,
                  ),
                ],
              ),
            ),
            BottomAction(key: const ValueKey('hours-save'), label: 'Enregistrer', loading: _busy, onPressed: _save),
          ],
        );
      },
    ),
  );
}

/// Préparation, seuil de stock et remerciement (maquette L4-10).
class ShopOrdersSettingsPage extends ConsumerStatefulWidget {
  const ShopOrdersSettingsPage({super.key});

  static const route = '/ma-boutique/commandes-et-stock';

  @override
  ConsumerState<ShopOrdersSettingsPage> createState() => _ShopOrdersSettingsPageState();
}

class _ShopOrdersSettingsPageState extends ConsumerState<ShopOrdersSettingsPage> {
  final _thanks = TextEditingController();
  int? _prep;
  int _low = 0;
  bool _on = false;
  bool _busy = false;

  @override
  void dispose() {
    _thanks.dispose();
    super.dispose();
  }

  Future<void> _save(ShopOptions o) async {
    setState(() => _busy = true);
    final ok = await runOption(
      context,
      ref,
      () => ref.read(shopOptionsRepositoryProvider).update({
        'prep_days': _prep,
        // Un seuil réglé article par article reste, tant que celui-ci ne change pas.
        if (_low != o.lowStock) 'low_stock_threshold': _low,
        if (o.enabled.contains('thanks')) ...{'thanks_message': _thanks.text, 'thanks_enabled': _on},
      }),
      'Réglages enregistrés.',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) context.pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Commandes et stock')),
    body: OptionBody(
      value: ref.watch(shopOptionsProvider),
      retry: () => ref.invalidate(shopOptionsProvider),
      builder: (o) {
        if (_prep == null) {
          _prep = o.prepDays;
          _low = o.lowStock;
          _on = o.thanksEnabled;
          _thanks.text = o.thanksMessage ?? '';
        }
        return Column(
          children: [
            Expanded(
              child: MmTabList(
                children: [
                  MmPanel(
                    title: 'Préparation',
                    children: [
                      _Stepper(
                        id: 'prep',
                        label: 'Délai pour préparer',
                        hint: 'Ajouté au délai de livraison affiché au client',
                        value: _prep!,
                        max: 15,
                        text: _prep == 0 ? '0 jour' : '$_prep jour${_prep! > 1 ? 's' : ''}',
                        onChanged: (v) => setState(() => _prep = v),
                      ),
                    ],
                  ),
                  MmPanel(
                    title: 'Stock',
                    children: [
                      _Stepper(
                        id: 'low',
                        label: 'M’alerter à partir de',
                        hint: 'Vaut pour tous vos articles',
                        value: _low,
                        max: 1000,
                        text: '$_low',
                        onChanged: (v) => setState(() => _low = v),
                      ),
                    ],
                  ),
                  if (o.enabled.contains('thanks'))
                    MmPanel(
                      title: 'Message de remerciement',
                      trailing: Switch(
                        key: const ValueKey('thanks-on'),
                        value: _on,
                        activeTrackColor: MmColors.primary,
                        onChanged: (v) => setState(() {
                          _on = v;
                          if (v && _thanks.text.trim().isEmpty) {
                            _thanks.text = 'Merci pour votre achat. Dites-nous si tout va bien en laissant un avis.';
                          }
                        }),
                      ),
                      children: [
                        const SizedBox(height: 8),
                        TextField(
                          key: const ValueKey('thanks-text'),
                          controller: _thanks,
                          maxLength: 200,
                          minLines: 4,
                          maxLines: 6,
                          decoration: const InputDecoration(
                            labelText: 'Envoyé au client après la livraison',
                            helperText: 'Sans numéro ni lien.',
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            BottomAction(
              key: const ValueKey('orders-save'),
              label: 'Enregistrer',
              loading: _busy,
              onPressed: () => _save(o),
            ),
          ],
        );
      },
    ),
  );
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.id,
    required this.label,
    required this.hint,
    required this.value,
    required this.max,
    required this.text,
    required this.onChanged,
  });

  final String id;
  final String label;
  final String hint;
  final int value;
  final int max;
  final String text;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(hint, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
          ],
        ),
      ),
      const SizedBox(width: 12),
      DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0xFFD1D5DB)),
          borderRadius: BorderRadius.circular(MmRadius.md),
        ),
        child: Row(
          children: [
            IconButton(
              key: ValueKey('$id-less'),
              tooltip: 'Moins',
              onPressed: value <= 0 ? null : () => onChanged(value - 1),
              icon: const Icon(Icons.remove),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            IconButton(
              key: ValueKey('$id-more'),
              tooltip: 'Plus',
              onPressed: value >= max ? null : () => onChanged(value + 1),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ),
    ],
  );
}

/// Notifications au choix (maquette L4-9) : chaque interrupteur s'enregistre tout de suite.
class ShopNoticesPage extends ConsumerStatefulWidget {
  const ShopNoticesPage({super.key});

  static const route = '/ma-boutique/notifications';

  @override
  ConsumerState<ShopNoticesPage> createState() => _ShopNoticesPageState();
}

class _ShopNoticesPageState extends ConsumerState<ShopNoticesPage> {
  Set<String>? _muted;

  Future<void> _set(ShopNotice n, bool on) async {
    final before = _muted!;
    final next = {...before};
    on ? next.remove(n.db) : next.add(n.db);
    setState(() => _muted = next);
    final ok = await runOption(
      context,
      ref,
      () => ref.read(shopOptionsRepositoryProvider).update({'muted': next.toList()}),
      on ? '${n.label} : activée.' : '${n.label} : coupée.',
    );
    if (!ok && mounted) setState(() => _muted = before);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Mes notifications')),
    body: OptionBody(
      value: ref.watch(shopOptionsProvider),
      retry: () => ref.invalidate(shopOptionsProvider),
      builder: (o) {
        _muted ??= o.muted;
        Widget group(String title, bool orders) => MmPanel(
          title: title,
          children: [
            for (final n in ShopNotice.values)
              if (n.isOrder == orders)
                SwitchRow(
                  key: ValueKey('notice-${n.db}'),
                  label: n.label,
                  hint: n.hint,
                  value: !_muted!.contains(n.db),
                  onChanged: (v) => _set(n, v),
                ),
          ],
        );
        return MmTabList(
          children: [
            group('Commandes', true),
            group('Boutique', false),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Icon(Icons.lock_outline, size: 20, color: MmColors.inkMuted),
                Expanded(
                  child: Text(
                    'L’argent, les retraits et la sécurité de votre compte sont toujours notifiés.',
                    style: _soft,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}

/// Compte mobile money où arrivent les retraits ; celui par défaut est proposé en premier.
class ShopAccountPage extends ConsumerWidget {
  const ShopAccountPage({super.key});

  static const route = '/ma-boutique/compte-de-retrait';

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Compte de retrait')),
    body: OptionBody(
      value: ref.watch(shopOptionsProvider),
      retry: () => ref.invalidate(shopOptionsProvider),
      builder: (o) => MmTabList(
        children: [
          for (final m in const ['orange_money', 'moov_money'])
            Builder(
              builder: (context) {
                final a = o.accounts.where((a) => a.method == m).firstOrNull;
                return MmPanel(
                  children: [
                    MmPanelRow(
                      key: ValueKey('account-$m'),
                      divider: false,
                      leading: MobileMoneyLogo(code: m, size: 40),
                      title: Text(moneyMethodLabel(m)),
                      subtitle: a == null ? 'Ajouter un numéro' : '${localPhone(a.phone)}\n${a.holder}',
                      pill: (a?.isDefault ?? false)
                          ? const MmStatusPill(label: 'Par défaut', kind: MmPillKind.ok)
                          : const Icon(Icons.chevron_right, color: MmColors.inkMuted),
                      onTap: () => showOptionSheet<void>(
                        context,
                        moneyMethodLabel(m),
                        (_) => _AccountForm(method: m, account: a, first: o.accounts.isEmpty),
                      ),
                    ),
                  ],
                );
              },
            ),
          const Text('Vous pouvez encore changer de compte au moment de demander un retrait.', style: _soft),
        ],
      ),
    ),
  );
}

class _AccountForm extends ConsumerStatefulWidget {
  const _AccountForm({required this.method, required this.account, required this.first});

  final String method;
  final ShopAccount? account;
  final bool first;

  @override
  ConsumerState<_AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends ConsumerState<_AccountForm> {
  late final _phone = TextEditingController(
    text: widget.account == null ? '' : localPhone(widget.account!.phone).replaceAll(' ', ''),
  );
  late final _holder = TextEditingController(text: widget.account?.holder);
  late bool _default = widget.account?.isDefault ?? widget.first;
  bool _busy = false;

  @override
  void dispose() {
    _phone.dispose();
    _holder.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    final ok = await runOption(
      context,
      ref,
      () => ref
          .read(shopOptionsRepositoryProvider)
          .saveAccount(widget.method, '+226${_phone.text.trim()}', _holder.text, isDefault: _default),
      'Compte enregistré.',
    );
    ref.invalidate(sellerMoneyProvider);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      TextField(
        key: const ValueKey('account-phone'),
        controller: _phone,
        keyboardType: TextInputType.phone,
        maxLength: 8,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(labelText: 'Numéro', prefixText: '+226 '),
        onChanged: (_) => setState(() {}),
      ),
      TextField(
        key: const ValueKey('account-holder'),
        controller: _holder,
        maxLength: 80,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'Au nom de'),
        onChanged: (_) => setState(() {}),
      ),
      SwitchRow(
        label: 'Compte par défaut',
        hint: 'Proposé en premier à chaque retrait',
        value: _default,
        // Le compte par défaut change en choisissant l'autre.
        onChanged: widget.account?.isDefault ?? widget.first ? null : (v) => setState(() => _default = v),
      ),
      MmButton(
        key: const ValueKey('account-save'),
        label: 'Enregistrer',
        loading: _busy,
        onPressed: _phone.text.length == 8 && _holder.text.trim().length >= 2 ? _save : null,
      ),
    ],
  );
}
