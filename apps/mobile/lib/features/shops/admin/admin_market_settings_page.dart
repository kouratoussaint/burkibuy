import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_button.dart';
import '../../../design_system/components/mm_setting_row.dart';
import '../../../design_system/components/mm_tile.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../../admin/presentation/admin_settings_page.dart' show AdminSettingsSectionPage, SettingsSection;
import '../../catalog/data/catalog_repository.dart' show CatalogFailure;
import '../../catalog/presentation/shop/shop_providers.dart' show deliveryLeadProvider;
import '../../orders/presentation/order_group_page.dart' show partButtonStyle;
import '../shops.dart';
import 'market_admin.dart';
import 'market_widgets.dart';
import 'payouts_admin.dart' show adminPayoutsProvider;

/// Réglages de la market place sur une seule page (lot C2, maquette C2-6-A-PlaceDeMarche) : boutiques,
/// paiement, argent des vendeurs, livraison des vendeurs, retours, articles, signalements et pièces, équipe.
/// Les mêmes options que sur le Web ; un seul « Enregistrer ».
class AdminMarketSettingsPage extends ConsumerWidget {
  const AdminMarketSettingsPage({super.key});

  static const route = '/admin/place-de-marche';
  static const _title = 'Market place';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('settings.manage')) {
      return const MarketGate(title: _title, right: 'Paramètres', allowed: false, child: SizedBox.shrink());
    }
    final settings = ref.watch(marketSettingsProvider);
    return switch (settings) {
      AsyncValue(value: final v?) => _Form(initial: v, canRate: perms.contains('shops.commission')),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(title: const Text(_title)),
        body: MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          onRetry: () => ref.invalidate(marketSettingsProvider),
        ),
      ),
      _ => Scaffold(
        appBar: AppBar(title: const Text(_title)),
        body: const MmListSkeleton(rows: 5, thumbnail: false),
      ),
    };
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.initial, required this.canRate});

  final MarketSettings initial;
  final bool canRate;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final Map<String, bool> _on = {for (final k in MarketSettings.switches.keys) k: widget.initial.isOn(k)};
  late final Map<String, TextEditingController> _numbers = {
    for (final k in MarketSettings.numbers.keys) k: TextEditingController(text: '${widget.initial.number(k)}'),
  };
  final _rate = TextEditingController();

  /// Dernier taux enregistré : le taux n'est envoyé que s'il a changé.
  String _savedRate = '';
  late final List<String> _words = [...widget.initial.words];
  final _word = TextEditingController();
  late final _invitation = TextEditingController(text: widget.initial.invitation);

  /// Argent des vendeurs. Clé : (libellé, valeur de départ, minimum, maximum), les mêmes bornes que sur le Web.
  static const _moneyNumbers = {
    'payouts.min_amount': ('Montant minimum', 5000, 1, 1000000),
    'payouts.delay_hours': ('Retrait envoyé en', 24, 1, 720),
    'payouts.debt_limit': ('Limite avant blocage', 10000, 1, 1000000),
    'payouts.debt_warn_percent': ('Prévenir le vendeur à', 80, 1, 100),
    'returns.window_days': ('Sinon, après le délai de retour', 7, 1, 365),
    // Lot C3 : rappels « J'ai bien reçu » au client.
    'orders.receipt_remind_hours': ('Premier rappel après', 24, 1, 720),
    'orders.receipt_remind_again_hours': ('Second rappel après', 48, 0, 720),
  };
  final _moneyFields = <String, TextEditingController>{};
  final _moneyOn = <String, bool>{};

  /// Livraison des vendeurs : « seller » ou « platform ».
  String _default = 'seller';
  final _cities = <String, String>{};
  final _lead = <String, TextEditingController>{};
  late final TextEditingController _otherLead;
  late final TextEditingController _remind;
  late final TextEditingController _alert;
  bool _autoCancel = false;

  bool _busy = false;
  String? _error;

  Map<String, dynamic> get _v => widget.initial.values;

  @override
  void initState() {
    super.initState();
    final rate = widget.initial.rate;
    if (rate != null) _savedRate = rateLabel(rate).replaceAll(' %', '');
    _rate.text = _savedRate;
    for (final e in _moneyNumbers.entries) {
      _moneyFields[e.key] = TextEditingController(text: mmAmount(_v[e.key] as num? ?? e.value.$2));
    }
    for (final k in const ['payouts.identity_required', 'payouts.debt_block', 'payouts.debt_reopen']) {
      _moneyOn[k] = _v[k] as bool? ?? true;
    }
    _moneyOn['payments.cod_default'] = _v['payments.cod_default'] as bool? ?? false;
    _moneyOn['payouts.release_on_confirm'] = _v['payouts.release_on_confirm'] as bool? ?? true;
    _moneyOn['returns.no_delay'] = _v['returns.no_delay'] as bool? ?? false;
    _moneyOn['orders.receipt_reminder'] = _v['orders.receipt_reminder'] as bool? ?? true;
    if (_v['delivery.default_carrier'] == 'platform') _default = 'platform';
    for (final e in (_v['delivery.city_carriers'] as Map? ?? const {}).entries) {
      _cities[e.key as String] = e.value == 'platform' ? 'platform' : 'seller';
    }
    for (final e in (_v['delivery.lead_hours'] as Map? ?? const {'Ouagadougou': 6}).entries) {
      _lead[e.key as String] = TextEditingController(text: '${e.value}');
    }
    TextEditingController number(String key, int start) => TextEditingController(text: '${_v[key] as num? ?? start}');
    _otherLead = number('delivery.default_lead_hours', 24);
    _remind = number('orders.seller_remind_hours', 2);
    _alert = number('orders.seller_alert_hours', 6);
    _autoCancel = _v['orders.seller_auto_cancel'] as bool? ?? false;
  }

  @override
  void dispose() {
    for (final c in [..._numbers.values, ..._moneyFields.values, ..._lead.values, _otherLead, _remind, _alert]) {
      c.dispose();
    }
    _rate.dispose();
    _word.dispose();
    _invitation.dispose();
    super.dispose();
  }

  void _addWord() {
    final w = _word.text.trim();
    if (w.isNotEmpty && !_words.any((x) => x.toLowerCase() == w.toLowerCase())) _words.add(w);
    setState(_word.clear);
  }

  static String _who(String carrier) => carrier == 'platform' ? 'BurkiBuy' : 'Le vendeur';

  Future<void> _addCity() async {
    final all = [for (final c in (_v['address.cities'] as List? ?? const [])) '$c'];
    final free = all.where((c) => !_cities.keys.any((k) => k.toLowerCase() == c.toLowerCase())).toList();
    final city = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: MmColors.tile,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .7),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: MmSizes.pageGutter),
                child: Text('Ajouter une ville', style: Theme.of(c).textTheme.titleLarge),
              ),
              for (final x in free) ListTile(title: Text(x), onTap: () => Navigator.pop(c, x)),
            ],
          ),
        ),
      ),
    );
    // Une exception n'a de sens que si elle diffère de la règle générale.
    if (city != null) setState(() => _cities[city] = _default == 'seller' ? 'platform' : 'seller');
  }

  /// Toutes les valeurs de la page, contrôlées ; null et message si l'une est hors bornes.
  Map<String, dynamic>? _collect() {
    final values = <String, dynamic>{..._on};
    for (final MapEntry(:key, value: (label, _, min, max)) in MarketSettings.numbers.entries) {
      final v = int.tryParse(_numbers[key]!.text.trim());
      if (v == null || v < min || v > max) return _fail('$label : un nombre entre $min et $max.');
      values[key] = v;
    }
    values.addAll(_moneyOn);
    for (final MapEntry(:key, value: (label, _, min, max)) in _moneyNumbers.entries) {
      final v = int.tryParse(_moneyFields[key]!.text.replaceAll(RegExp(r'\s'), ''));
      if (v == null || v < min || v > max) {
        return _fail('$label : un nombre entre ${mmAmount(min)} et ${mmAmount(max)}.');
      }
      values[key] = v;
    }
    final first = values['orders.receipt_remind_hours'] as int;
    final again = values['orders.receipt_remind_again_hours'] as int;
    if (again > 0 && again <= first) return _fail('Le second rappel « J’ai bien reçu » vient après le premier.');
    int? hours(TextEditingController c, int max) {
      final v = int.tryParse(c.text.trim());
      return v == null || v < 1 || v > max ? null : v;
    }

    final lead = {for (final e in _lead.entries) e.key: hours(e.value, 720)};
    final other = hours(_otherLead, 720);
    final remind = hours(_remind, 168);
    final alert = hours(_alert, 168);
    if (other == null || lead.values.contains(null)) {
      return _fail('Délais annoncés : un nombre d’heures entre 1 et 720.');
    }
    if (remind == null || alert == null) return _fail('Commandes sans réponse : un nombre d’heures entre 1 et 168.');
    if (remind > alert) return _fail('Le rappel au vendeur vient avant l’alerte à BurkiBuy.');
    values.addAll({
      'delivery.default_carrier': _default,
      'delivery.city_carriers': _cities,
      'delivery.lead_hours': lead,
      'delivery.default_lead_hours': other,
      'orders.seller_remind_hours': remind,
      'orders.seller_alert_hours': alert,
      'orders.seller_auto_cancel': _autoCancel,
    });
    // Un mot tapé mais pas encore ajouté compte aussi.
    if (_word.text.trim().isNotEmpty) _addWord();
    values[MarketSettings.blockedWords] = _words;
    values[MarketSettings.invitationMessage] = _invitation.text.trim();
    return values;
  }

  Map<String, dynamic>? _fail(String message) {
    setState(() => _error = message);
    return null;
  }

  Future<void> _save() async {
    final rateChanged = widget.canRate && _rate.text.trim() != _savedRate;
    final rate = parseRate(_rate.text);
    if (rateChanged && rate == null) {
      return setState(() => _error = 'Commission générale : un taux entre 0 et 100, avec deux décimales au plus.');
    }
    final values = _collect();
    if (values == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(marketAdminRepositoryProvider);
      await repo.saveSettings(values);
      if (rateChanged) await repo.setCommission(rate);
      _savedRate = _rate.text.trim();
      if (!mounted) return;
      ref
        ..invalidate(marketplaceInfoProvider)
        ..invalidate(adminShopProvider)
        ..invalidate(adminPayoutsProvider)
        ..invalidate(deliveryLeadProvider);
      MmToast.show(context, 'Réglages enregistrés.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = mmErrorMessage(e, 'Enregistrement impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _switch(String key, String label, [String? hint]) => MmSettingSwitch(
    key: ValueKey(key),
    label: label,
    hint: hint,
    value: _on[key]!,
    onChanged: (v) => setState(() => _on[key] = v),
  );

  Widget _number(String key, String label, {String? hint, String? unit, bool enabled = true}) => MmSettingRow(
    label: label,
    hint: hint,
    enabled: enabled,
    child: MmNumberField(key: ValueKey(key), controller: _numbers[key]!, unit: unit, label: label),
  );

  Widget _moneySwitch(String key, String label, [String? hint]) => MmSettingSwitch(
    key: ValueKey(key),
    label: label,
    hint: hint,
    value: _moneyOn[key]!,
    onChanged: (v) => setState(() => _moneyOn[key] = v),
  );

  Widget _money(String key, String unit, {String? hint, String? label}) => MmSettingRow(
    label: label ?? _moneyNumbers[key]!.$1,
    hint: hint,
    child: MmNumberField(
      key: ValueKey(key),
      controller: _moneyFields[key]!,
      unit: unit,
      width: unit == 'F' ? 128 : 96,
      label: _moneyNumbers[key]!.$1,
    ),
  );

  Widget _hours(String key, String label, TextEditingController c) => MmSettingRow(
    label: label,
    child: MmNumberField(key: ValueKey(key), controller: c, unit: 'h', width: 96, label: label),
  );

  @override
  Widget build(BuildContext context) {
    final cities = _cities.keys.toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text(AdminMarketSettingsPage._title)),
      // Colonne entière : aucun champ n'est perdu en faisant défiler.
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: MmColors.primary, borderRadius: BorderRadius.circular(MmRadius.tile)),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Commission générale',
                          style: TextStyle(
                            fontFamily: MmFonts.heading,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: MmColors.onPrimary,
                          ),
                        ),
                        Text(
                          widget.canRate
                              ? 'Taux par catégorie dans Paramètres, Commission. Taux d’une boutique dans sa fiche.'
                              : 'Demande le droit « Régler la commission ».',
                          style: const TextStyle(fontSize: 13, color: MmColors.onPrimary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 74,
                    child: Semantics(
                      label: 'Commission générale en pourcentage',
                      child: TextField(
                        key: const ValueKey('general-rate'),
                        controller: _rate,
                        enabled: widget.canRate,
                        textAlign: TextAlign.right,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: MmColors.ink),
                        decoration: const InputDecoration(filled: true, fillColor: Colors.white, isDense: true),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    '%',
                    style: TextStyle(
                      fontFamily: MmFonts.heading,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: MmColors.highlight,
                    ),
                  ),
                ],
              ),
            ),
            MmTile(
              title: 'Boutiques',
              icon: Icons.storefront_outlined,
              children: [
                _switch(
                  'marketplace.open_enabled',
                  'Ouverture de nouvelles boutiques',
                  'Coupée : les boutiques ouvertes continuent',
                ),
                const MmSettingDivider(),
                _switch('marketplace.badge_enabled', 'Demandes de vérification'),
                const MmSettingDivider(),
                _switch('marketplace.pickup_enabled', 'Retrait chez le vendeur', 'Le vendeur choisit de le proposer'),
                const MmSettingDivider(),
                _number('marketplace.return_days_max', 'Délai de retour le plus long', unit: 'jours'),
              ],
            ),
            MmTile(
              key: const ValueKey('seller-options'),
              title: 'Options des vendeurs',
              icon: Icons.tune_rounded,
              children: [
                _switch('marketplace.seller_promos', 'Promotions sur plusieurs articles'),
                const MmSettingDivider(),
                _switch('marketplace.seller_codes', 'Codes de réduction', 'À la charge du vendeur'),
                const MmSettingDivider(),
                _switch('marketplace.thanks_enabled', 'Message de remerciement', 'Envoyé une fois la commande remise'),
                const MmSettingDivider(),
                _switch('marketplace.pause_enabled', 'Mise en pause', 'Le vendeur ferme sa boutique quelques jours'),
                if (_on['marketplace.pause_enabled']!) ...[
                  const MmSettingDivider(),
                  _number('marketplace.pause_max_days', 'Pause la plus longue', unit: 'jours'),
                ],
              ],
            ),
            MmTile(
              title: 'Bannières des boutiques',
              icon: Icons.panorama_outlined,
              children: [
                _switch(
                  'marketplace.banners_enabled',
                  'Afficher les bannières',
                  'Coupé : elles sont gardées, mais plus visibles',
                ),
                if (_on['marketplace.banners_enabled']!) ...[
                  const MmSettingDivider(),
                  const Text('Qui peut en ajouter une', style: TextStyle(fontWeight: FontWeight.w600)),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final (verified, label) in const [
                        (false, 'Toutes les boutiques'),
                        (true, 'Boutiques vérifiées'),
                      ])
                        ChoiceChip(
                          key: ValueKey('banners-${verified ? 'verified' : 'all'}'),
                          label: Text(label),
                          selected: _on['marketplace.banners_verified_only'] == verified,
                          onSelected: (_) => setState(() => _on['marketplace.banners_verified_only'] = verified),
                        ),
                    ],
                  ),
                  if (_on['marketplace.banners_verified_only']!)
                    const MmSettingNote('Celles des autres boutiques sont gardées, mais plus visibles.'),
                ],
              ],
            ),
            MmTile(
              title: 'Paiement',
              icon: Icons.account_balance_wallet_outlined,
              children: [
                _moneySwitch(
                  'payments.cod_default',
                  'Paiement à la livraison pour les nouvelles boutiques',
                  'Chaque boutique se règle dans sa fiche',
                ),
              ],
            ),
            MmTile(
              title: 'Argent des vendeurs',
              icon: Icons.outbox_outlined,
              children: [
                _moneySwitch(
                  'payouts.release_on_confirm',
                  'Dès que le client confirme la réception',
                  'Partie livrée, payée et vérifiée',
                ),
                const MmSettingDivider(),
                _money('returns.window_days', 'j', hint: '1 jour au moins'),
                const MmSettingDivider(),
                _moneySwitch(
                  'returns.no_delay',
                  'Sans délai (tests)',
                  'Argent disponible tout de suite, aucun retour possible',
                ),
              ],
            ),
            if (_moneyOn['returns.no_delay']!)
              const MmBanner(
                key: ValueKey('no-delay-warning'),
                kind: MmBannerKind.warning,
                message: 'Sans délai : pour les tests seulement. L’argent est disponible tout de suite et aucun retour n’est possible.',
              ),
            MmTile(
              key: const ValueKey('receipt-reminders'),
              title: 'Rappels « J’ai bien reçu »',
              icon: Icons.notifications_active_outlined,
              children: [
                _moneySwitch('orders.receipt_reminder', 'Rappeler au client', 'Commande remise, pas encore confirmée'),
                const MmSettingDivider(),
                _money('orders.receipt_remind_hours', 'h'),
                const MmSettingDivider(),
                _money('orders.receipt_remind_again_hours', 'h', hint: '0 : un seul rappel'),
              ],
            ),
            MmTile(
              title: 'Retraits',
              icon: Icons.payments_outlined,
              children: [
                _money('payouts.min_amount', 'F', label: 'Montant minimum d’un retrait'),
                const MmSettingDivider(),
                _money('payouts.delay_hours', 'h', hint: 'Au plus, après la demande'),
                const MmSettingDivider(),
                _moneySwitch('payouts.identity_required', 'Pièce d’identité au premier retrait'),
              ],
            ),
            MmTile(
              title: 'Sommes dues à BurkiBuy',
              icon: Icons.lock_outline,
              children: [
                _money('payouts.debt_limit', 'F'),
                const MmSettingDivider(),
                _money('payouts.debt_warn_percent', '%', hint: 'De la limite'),
                const MmSettingDivider(),
                _moneySwitch(
                  'payouts.debt_block',
                  'Bloquer automatiquement',
                  'Articles cachés, plus de nouvelles commandes',
                ),
                const MmSettingDivider(),
                _moneySwitch('payouts.debt_reopen', 'Rouvrir dès le paiement vérifié'),
              ],
            ),
            const MmSettingNote('Les commandes en cours d’une boutique bloquée continuent.'),
            MmTile(
              title: 'Livraison des vendeurs',
              icon: Icons.local_shipping_outlined,
              children: [
                RadioGroup<String>(
                  groupValue: _default,
                  onChanged: (v) => setState(() => _default = v ?? _default),
                  child: const Column(
                    children: [
                      RadioListTile<String>(
                        key: ValueKey('default-seller'),
                        value: 'seller',
                        contentPadding: EdgeInsets.zero,
                        title: Text('Chaque vendeur livre ses commandes'),
                      ),
                      RadioListTile<String>(
                        key: ValueKey('default-platform'),
                        value: 'platform',
                        contentPadding: EdgeInsets.zero,
                        title: Text('BurkiBuy livre tout'),
                      ),
                    ],
                  ),
                ),
                const MmSettingDivider(),
                const Text('Exceptions par ville', style: TextStyle(fontWeight: FontWeight.w600)),
                for (final c in cities)
                  Row(
                    children: [
                      Expanded(
                        child: Text(c, style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      OutlinedButton(
                        key: ValueKey('city-$c'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: MmColors.ink,
                          side: const BorderSide(color: Color(0xFFD1D5DB)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: () => setState(() => _cities[c] = _cities[c] == 'platform' ? 'seller' : 'platform'),
                        child: Text(_who(_cities[c]!)),
                      ),
                      IconButton(
                        tooltip: 'Retirer $c',
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => setState(() => _cities.remove(c)),
                      ),
                    ],
                  ),
                OutlinedButton.icon(
                  key: const ValueKey('add-city'),
                  style: partButtonStyle,
                  onPressed: _addCity,
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter une ville'),
                ),
                const MmSettingNote(
                  'Pour un seul vendeur, réglez-le dans sa fiche. Vaut pour les prochaines commandes.',
                ),
              ],
            ),
            MmTile(
              title: 'Délais annoncés',
              icon: Icons.schedule,
              children: [
                for (final e in _lead.entries) ...[
                  _hours('lead-${e.key}', 'Boutique et client à ${e.key}', e.value),
                  const MmSettingDivider(),
                ],
                _hours('lead-other', 'Tous les autres cas', _otherLead),
              ],
            ),
            MmTile(
              title: 'Frais de livraison',
              icon: Icons.account_balance_wallet_outlined,
              children: [
                MmSettingRow(
                  label: 'Frais par ville',
                  hint: 'Comptés une fois par vendeur',
                  child: TextButton(
                    key: const ValueKey('fee-grid'),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const AdminSettingsSectionPage(section: SettingsSection.orders),
                      ),
                    ),
                    child: const Text('Voir la grille', style: TextStyle(decoration: TextDecoration.underline)),
                  ),
                ),
                const MmSettingDivider(),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'Payés en espèces au livreur, à la réception. Ils ne comptent ni dans les ventes, ni dans l’argent des '
                    'boutiques, ni dans la commission.',
                    style: TextStyle(fontSize: 13, color: MmColors.inkMuted),
                  ),
                ),
              ],
            ),
            MmTile(
              title: 'Commandes sans réponse',
              icon: Icons.warning_amber_rounded,
              children: [
                _hours('remind-hours', 'Rappel au vendeur après', _remind),
                const MmSettingDivider(),
                _hours('alert-hours', 'Alerte à BurkiBuy après', _alert),
                const MmSettingDivider(),
                MmSettingSwitch(
                  key: const ValueKey('auto-cancel'),
                  label: 'Annuler automatiquement',
                  hint: 'Au moment de l’alerte',
                  value: _autoCancel,
                  onChanged: (v) => setState(() => _autoCancel = v),
                ),
              ],
            ),
            MmTile(
              title: 'Retours',
              icon: Icons.assignment_return_outlined,
              children: [
                _number('returns.seller_hours', 'Le vendeur répond en', hint: 'Ensuite, BurkiBuy décide', unit: 'h'),
                const MmSettingDivider(),
                _number('returns.remind_hours', 'Rappel au vendeur', hint: 'Avant la fin du délai', unit: 'h'),
                const MmSettingDivider(),
                _number('returns.contest_days', 'Contester un refus', hint: '0 : jamais', unit: 'jours'),
                const MmSettingDivider(),
                _switch('returns.client_pays', 'Transport payé par le client', 'Affiché au client et au vendeur'),
              ],
            ),
            MmTile(
              title: 'Articles des vendeurs',
              icon: Icons.shopping_bag_outlined,
              children: [
                _number('marketplace.max_products', 'Articles par boutique', hint: '0 : sans limite'),
                const MmSettingDivider(),
                _number('marketplace.max_photos', 'Photos par article'),
                const MmSettingDivider(),
                _switch(
                  'marketplace.staff_edits_products',
                  'L’équipe modifie leurs articles',
                  'Coupé : elle peut seulement les retirer',
                ),
                const MmSettingDivider(),
                _switch(
                  'marketplace.review_replies',
                  'Ils répondent aux avis',
                  'Coupé : seule l’équipe BurkiBuy répond',
                ),
                const MmSettingDivider(),
                _switch(
                  'marketplace.questions',
                  'Questions sur les articles',
                  'Le vendeur répond, tout le monde voit la réponse',
                ),
                const MmSettingDivider(),
                _switch(
                  'addresses.position',
                  'Position sur la carte',
                  'Le client peut placer sa porte ; le livreur a l’itinéraire',
                ),
                const MmSettingDivider(),
                _switch('addresses.voice', 'Repère vocal', 'Le client explique le chemin, 30 secondes au plus'),
                const MmSettingDivider(),
                _switch(
                  'marketplace.brand_proposals',
                  'Ils peuvent proposer une marque',
                  'Coupé : choix dans la liste',
                ),
                const MmSettingDivider(),
                _switch('marketplace.brand_auto', 'Accepter les marques sans les vérifier'),
                const MmSettingDivider(),
                _number('marketplace.brand_pending_max', 'Marques en attente par boutique'),
                const MmSettingDivider(),
                _switch('site.empty_types', 'Montrer sur le site les types sans article'),
                const MmSettingDivider(),
                const Text('Mots refusés', style: TextStyle(fontWeight: FontWeight.w600)),
                const MmSettingNote('Un article qui contient un de ces mots ne peut pas être mis en vente.'),
                if (_words.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final w in _words)
                        InputChip(
                          label: Text(w),
                          deleteButtonTooltipMessage: 'Retirer « $w »',
                          onDeleted: () => setState(() => _words.remove(w)),
                        ),
                    ],
                  ),
                Row(
                  spacing: 10,
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('blocked-word'),
                        controller: _word,
                        maxLength: 100,
                        decoration: const InputDecoration(hintText: 'Nouveau mot', counterText: ''),
                        onSubmitted: (_) => _addWord(),
                      ),
                    ),
                    MmButton(label: 'Ajouter', variant: MmButtonVariant.secondary, expand: false, onPressed: _addWord),
                  ],
                ),
              ],
            ),
            MmTile(
              title: 'Signalements et pièces',
              icon: Icons.outlined_flag,
              children: [
                _switch('marketplace.reports_enabled', 'Signalements par les clients'),
                const MmSettingDivider(),
                _number(
                  'marketplace.reports_daily_max',
                  'Par client et par jour',
                  enabled: _on['marketplace.reports_enabled']!,
                ),
                const MmSettingDivider(),
                _number('marketplace.document_minutes', 'Lecture d’une pièce ouverte', unit: 'min'),
              ],
            ),
            MmTile(
              title: 'Équipe',
              icon: Icons.people_outline,
              children: [
                _number('team.invitation_days', 'Durée d’une invitation', unit: 'jours'),
                const MmSettingDivider(),
                _switch(
                  'team.invitation_email',
                  'Envoyer l’invitation par e-mail',
                  'Coupé : à prévenir par WhatsApp ou en copiant le message',
                ),
                const MmSettingDivider(),
                const Text('Message à la personne invitée', style: TextStyle(fontWeight: FontWeight.w600)),
                TextField(
                  key: const ValueKey('team.invitation_message'),
                  controller: _invitation,
                  minLines: 5,
                  maxLines: 8,
                  maxLength: 500,
                  decoration: const InputDecoration(hintText: 'Vide : le texte de départ'),
                ),
                const MmSettingNote(
                  '{{roles}}, {{email}} et {{date}} sont remplacés par ses rôles, son adresse et la date limite.',
                ),
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          if (_error != null) ...[MmBanner(kind: MmBannerKind.error, message: _error!), const SizedBox(height: 10)],
          MmButton(key: const ValueKey('market-save'), label: 'Enregistrer', loading: _busy, onPressed: _save),
        ],
      ),
    );
  }
}
