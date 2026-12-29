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
import 'market_admin.dart';
import 'market_widgets.dart';
import 'payouts_admin.dart' show adminPayoutsProvider;

/// Retraits et sommes dues : minimum, délai, limite, blocage (maquette V3-A-ReglagesArgent).
class AdminSellerMoneyPage extends ConsumerWidget {
  const AdminSellerMoneyPage({super.key});

  static const route = '/admin/argent-vendeurs';
  static const _title = 'Paiements et argent des vendeurs';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('settings.manage')) {
      return const MarketGate(title: _title, right: 'Paramètres', allowed: false, child: SizedBox.shrink());
    }
    final settings = ref.watch(marketSettingsProvider);
    return switch (settings) {
      AsyncValue(value: final v?) => _Form(initial: v.values),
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

  final Map<String, dynamic> initial;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  /// Clé : (libellé, valeur de départ, minimum, maximum), les mêmes bornes que sur le Web.
  static const _numbers = {
    'payouts.min_amount': ('Montant minimum', 5000, 1, 1000000),
    'payouts.delay_hours': ('Retrait envoyé en', 24, 1, 720),
    'payouts.debt_limit': ('Limite avant blocage', 10000, 1, 1000000),
    'payouts.debt_warn_percent': ('Prévenir le vendeur à', 80, 1, 100),
    'returns.window_days': ('Sinon, après le délai de retour', 7, 1, 365),
  };

  final _fields = <String, TextEditingController>{};
  final _on = <String, bool>{};
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final e in _numbers.entries) {
      _fields[e.key] = TextEditingController(text: mmAmount(widget.initial[e.key] as num? ?? e.value.$2));
    }
    for (final k in const ['payouts.identity_required', 'payouts.debt_block', 'payouts.debt_reopen']) {
      _on[k] = widget.initial[k] as bool? ?? true;
    }
    // Lot du 29/12/2026 : paiement à la livraison des nouvelles boutiques, argent disponible, sans délai (tests).
    _on['payments.cod_default'] = widget.initial['payments.cod_default'] as bool? ?? false;
    _on['payouts.release_on_confirm'] = widget.initial['payouts.release_on_confirm'] as bool? ?? true;
    _on['returns.no_delay'] = widget.initial['returns.no_delay'] as bool? ?? false;
  }

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final values = <String, dynamic>{..._on};
    for (final MapEntry(:key, value: (label, _, min, max)) in _numbers.entries) {
      final v = int.tryParse(_fields[key]!.text.replaceAll(RegExp(r'\s'), ''));
      if (v == null || v < min || v > max) {
        return setState(() => _error = '$label : un nombre entre ${mmAmount(min)} et ${mmAmount(max)}.');
      }
      values[key] = v;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(marketAdminRepositoryProvider).saveSettings(values);
      ref.invalidate(adminPayoutsProvider);
      if (mounted) MmToast.show(context, 'Réglages enregistrés.', kind: MmBannerKind.success);
    } catch (e) {
      if (mounted) setState(() => _error = mmErrorMessage(e, 'Enregistrement impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _number(String key, String unit, {String? hint, String? label}) => MmSettingRow(
    label: label ?? _numbers[key]!.$1,
    hint: hint,
    child: MmNumberField(
      key: ValueKey(key),
      controller: _fields[key]!,
      unit: unit,
      width: unit == 'F' ? 128 : 96,
      label: _numbers[key]!.$1,
    ),
  );

  Widget _switch(String key, String label, [String? hint]) => MmSettingSwitch(
    key: ValueKey(key),
    label: label,
    hint: hint,
    value: _on[key]!,
    onChanged: (v) => setState(() => _on[key] = v),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text(AdminSellerMoneyPage._title)),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(MmSizes.pageGutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          MmTile(
            title: 'Paiement à la livraison',
            icon: Icons.local_shipping_outlined,
            children: [
              _switch('payments.cod_default', 'Pour les nouvelles boutiques', 'Chaque boutique se règle dans sa fiche'),
            ],
          ),
          MmTile(
            title: 'Argent disponible',
            icon: Icons.schedule,
            children: [
              _switch(
                'payouts.release_on_confirm',
                'Dès que le client confirme la réception',
                'Partie livrée, payée et vérifiée',
              ),
              const MmSettingDivider(),
              _number('returns.window_days', 'j', hint: '1 jour au moins'),
              const MmSettingDivider(),
              _switch(
                'returns.no_delay',
                'Sans délai (tests)',
                'Argent disponible tout de suite, aucun retour possible',
              ),
            ],
          ),
          if (_on['returns.no_delay']!)
            const MmBanner(
              key: ValueKey('no-delay-warning'),
              kind: MmBannerKind.warning,
              message: 'Sans délai : pour les tests seulement. L’argent est disponible tout de suite et aucun retour n’est possible.',
            ),
          MmTile(
            title: 'Retraits',
            icon: Icons.account_balance_wallet_outlined,
            children: [
              _number('payouts.min_amount', 'F', label: 'Montant minimum d’un retrait'),
              const MmSettingDivider(),
              _number('payouts.delay_hours', 'h', hint: 'Au plus, après la demande'),
              const MmSettingDivider(),
              _switch('payouts.identity_required', 'Pièce d’identité au premier retrait'),
            ],
          ),
          MmTile(
            title: 'Sommes dues à BurkiBuy',
            icon: Icons.lock_outline,
            children: [
              _number('payouts.debt_limit', 'F'),
              const MmSettingDivider(),
              _number('payouts.debt_warn_percent', '%', hint: 'De la limite'),
              const MmSettingDivider(),
              _switch('payouts.debt_block', 'Bloquer automatiquement', 'Articles cachés, plus de nouvelles commandes'),
              const MmSettingDivider(),
              _switch('payouts.debt_reopen', 'Rouvrir dès le paiement vérifié'),
            ],
          ),
          const MmSettingNote('Les commandes en cours d’une boutique bloquée continuent.'),
        ],
      ),
    ),
    bottomNavigationBar: MmActionBar(
      children: [
        if (_error != null) ...[MmBanner(kind: MmBannerKind.error, message: _error!), const SizedBox(height: 10)],
        MmButton(key: const ValueKey('seller-money-save'), label: 'Enregistrer', loading: _busy, onPressed: _save),
      ],
    ),
  );
}
