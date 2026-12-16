import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import 'mobile_money.dart';
import 'payment_logos.dart';

/// Console · Paramètres du paiement mobile (lot 10.5, maquette ADM-M-Paiement-mobile) : activation, numéro
/// marchand, titulaire et code à composer pour Orange Money et Moov Money.
class AdminMobileMoneySettingsPage extends ConsumerStatefulWidget {
  const AdminMobileMoneySettingsPage({super.key});

  static const route = '/admin/paiement-mobile';

  @override
  ConsumerState<AdminMobileMoneySettingsPage> createState() => _State();
}

class _State extends ConsumerState<AdminMobileMoneySettingsPage> {
  final _controllers =
      <String, ({TextEditingController number, TextEditingController holder, TextEditingController ussd})>{};
  final _enabled = <String, bool>{};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.number.dispose();
      c.holder.dispose();
      c.ussd.dispose();
    }
    super.dispose();
  }

  void _init(List<MobileMoneyMethod> methods) {
    for (final code in const ['orange_money', 'moov_money']) {
      if (_controllers.containsKey(code)) continue;
      final m = methods.where((x) => x.code == code).firstOrNull;
      _controllers[code] = (
        number: TextEditingController(text: m?.number ?? ''),
        holder: TextEditingController(text: m?.holder ?? ''),
        ussd: TextEditingController(text: m?.ussd ?? ''),
      );
      _enabled[code] = m?.enabled ?? false;
    }
  }

  Future<void> _save() async {
    final methods = <MobileMoneyMethod>[];
    for (final e in _controllers.entries) {
      var number = e.value.number.text.replaceAll(RegExp(r'[^0-9+]'), '');
      if (number.length == 8) number = '+226$number';
      if (_enabled[e.key]! && !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(number)) {
        return setState(() => _error = 'Numéro invalide : 8 chiffres, ou au format +226…');
      }
      methods.add(
        MobileMoneyMethod(
          code: e.key,
          enabled: _enabled[e.key]!,
          number: number,
          holder: e.value.holder.text.trim().isEmpty ? null : e.value.holder.text.trim(),
          ussd: e.value.ussd.text.trim().isEmpty ? null : e.value.ussd.text.trim(),
        ),
      );
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(mobileMoneyRepositoryProvider).saveMethods(methods);
      ref.invalidate(mobileMoneyMethodsProvider);
      if (mounted) MmToast.show(context, 'Paramètres enregistrés.', kind: MmBannerKind.success);
    } catch (e) {
      setState(() => _error = mmErrorMessage(e, 'Enregistrement impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    if (!perms.contains('settings.manage')) {
      return Scaffold(
        appBar: AppBar(title: const Text('Paiement mobile')),
        body: const MmEmptyState(
          icon: Icons.lock_outline,
          title: 'Accès réservé',
          message: 'Cette page demande la permission « Paramètres ».',
        ),
      );
    }
    final methods = ref.watch(mobileMoneyMethodsProvider);
    if (methods.value == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Paiement mobile')),
        body: const MmListSkeleton(rows: 2),
      );
    }
    _init(methods.value!);
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Paiement mobile')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final code in const ['orange_money', 'moov_money'])
            Card(
              color: MmColors.tile,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  spacing: 10,
                  children: [
                    SwitchListTile(
                      key: ValueKey('enable-$code'),
                      contentPadding: EdgeInsets.zero,
                      secondary: MobileMoneyLogo(code: code, size: 44, full: true),
                      title: Text(
                        code == 'orange_money' ? 'Orange Money' : 'Moov Money',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      value: _enabled[code]!,
                      activeTrackColor: MmColors.success,
                      onChanged: (v) => setState(() => _enabled[code] = v),
                    ),
                    TextField(
                      key: ValueKey('number-$code'),
                      controller: _controllers[code]!.number,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Numéro marchand', border: OutlineInputBorder()),
                    ),
                    TextField(
                      controller: _controllers[code]!.holder,
                      decoration: const InputDecoration(
                        labelText: 'Nom du titulaire (affiché au client)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    TextField(
                      controller: _controllers[code]!.ussd,
                      decoration: const InputDecoration(
                        labelText: 'Code de paiement',
                        helperText: '{numero} et {montant} sont remplacés. Ex. *144*2*1*{numero}*{montant}#',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_error != null) MmBanner(kind: MmBannerKind.error, message: _error!),
          const SizedBox(height: 8),
          FilledButton(
            key: const ValueKey('mm-save'),
            style: FilledButton.styleFrom(
              backgroundColor: MmColors.primary,
              foregroundColor: MmColors.onPrimary,
              minimumSize: const Size.fromHeight(48),
              shape: const StadiumBorder(),
            ),
            onPressed: _busy ? null : _save,
            child: const Text('Enregistrer', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}
