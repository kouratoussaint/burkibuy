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
import 'market_admin.dart';
import 'market_widgets.dart';

/// Qui livre les commandes des vendeurs, délais annoncés, commandes sans réponse (maquette V2-A-Livraison).
class AdminSellerDeliveryPage extends ConsumerWidget {
  const AdminSellerDeliveryPage({super.key});

  static const route = '/admin/livraison-vendeurs';
  static const _title = 'Livraison des vendeurs';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('settings.manage')) {
      return const MarketGate(title: _title, right: 'Paramètres', allowed: false, child: SizedBox.shrink());
    }
    final settings = ref.watch(marketSettingsProvider);
    return switch (settings) {
      AsyncValue(value: final v?) => _Form(initial: v),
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
  const _Form({required this.initial});

  final MarketSettings initial;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  /// « seller » ou « platform ».
  String _default = 'seller';
  final _cities = <String, String>{};
  final _lead = <String, TextEditingController>{};
  late final TextEditingController _otherLead;
  late final TextEditingController _remind;
  late final TextEditingController _alert;
  bool _feeToCarrier = true;
  bool _autoCancel = false;
  bool _busy = false;
  String? _error;

  Map<String, dynamic> get _v => widget.initial.values;

  @override
  void initState() {
    super.initState();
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
    _feeToCarrier = _v['delivery.fee_to_carrier'] as bool? ?? true;
    _autoCancel = _v['orders.seller_auto_cancel'] as bool? ?? false;
  }

  @override
  void dispose() {
    for (final c in [..._lead.values, _otherLead, _remind, _alert]) {
      c.dispose();
    }
    super.dispose();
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

  Future<void> _save() async {
    int? hours(TextEditingController c, int max) {
      final v = int.tryParse(c.text.trim());
      return v == null || v < 1 || v > max ? null : v;
    }

    final lead = {for (final e in _lead.entries) e.key: hours(e.value, 720)};
    final other = hours(_otherLead, 720);
    final remind = hours(_remind, 168);
    final alert = hours(_alert, 168);
    if (other == null || lead.values.contains(null)) {
      return setState(() => _error = 'Délais annoncés : un nombre d’heures entre 1 et 720.');
    }
    if (remind == null || alert == null) {
      return setState(() => _error = 'Commandes sans réponse : un nombre d’heures entre 1 et 168.');
    }
    if (remind > alert) return setState(() => _error = 'Le rappel au vendeur vient avant l’alerte à BurkiBuy.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(marketAdminRepositoryProvider).saveSettings({
        'delivery.default_carrier': _default,
        'delivery.city_carriers': _cities,
        'delivery.lead_hours': lead,
        'delivery.default_lead_hours': other,
        'delivery.fee_to_carrier': _feeToCarrier,
        'orders.seller_remind_hours': remind,
        'orders.seller_alert_hours': alert,
        'orders.seller_auto_cancel': _autoCancel,
      });
      ref.invalidate(deliveryLeadProvider);
      if (mounted) MmToast.show(context, 'Réglages enregistrés.', kind: MmBannerKind.success);
    } on CatalogFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _hours(String key, String label, TextEditingController c) => MmSettingRow(
    label: label,
    child: MmNumberField(key: ValueKey(key), controller: c, unit: 'h', width: 96, label: label),
  );

  @override
  Widget build(BuildContext context) {
    final cities = _cities.keys.toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text(AdminSellerDeliveryPage._title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(MmSizes.pageGutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            MmTile(
              title: 'Qui livre',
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
                MmSettingSwitch(
                  key: const ValueKey('fee-to-carrier'),
                  label: 'Vont à celui qui livre',
                  hint: 'Sans commission dessus',
                  value: _feeToCarrier,
                  onChanged: (v) => setState(() => _feeToCarrier = v),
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
          ],
        ),
      ),
      bottomNavigationBar: MmActionBar(
        children: [
          if (_error != null) ...[MmBanner(kind: MmBannerKind.error, message: _error!), const SizedBox(height: 10)],
          MmButton(key: const ValueKey('delivery-save'), label: 'Enregistrer', loading: _busy, onPressed: _save),
        ],
      ),
    );
  }
}
