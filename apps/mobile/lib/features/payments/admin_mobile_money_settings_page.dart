import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_button.dart';
import '../../design_system/components/mm_setting_row.dart';
import '../../design_system/components/mm_text_field.dart';
import '../../design_system/components/mm_tile.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart';
import '../../design_system/tokens.g.dart';
import '../admin/presentation/admin_settings_page.dart' show adminSettingsProvider;
import 'mobile_money.dart';
import 'payment_logos.dart';

/// Console · Paramètres › Paiements (D105) : Orange Money, Moov Money et captures sur un seul écran, un seul
/// enregistrement. Aussi ouvert par l'entrée « Paiement mobile » du menu.
class AdminMobileMoneySettingsPage extends ConsumerWidget {
  const AdminMobileMoneySettingsPage({super.key});

  static const route = '/admin/paiement-mobile';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Paiements')),
      body: perms.contains('settings.manage')
          ? const AdminPaymentSettingsView()
          : const MmEmptyState(
              icon: Icons.lock_outline,
              title: 'Accès réservé',
              message: 'Cette page demande la permission « Paramètres ».',
            ),
    );
  }
}

class AdminPaymentSettingsView extends ConsumerWidget {
  const AdminPaymentSettingsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final methods = ref.watch(mobileMoneyMethodsProvider);
    final settings = ref.watch(adminSettingsProvider);
    if (methods.hasError || settings.hasError) {
      return const Padding(
        padding: EdgeInsets.all(MmSizes.pageGutter),
        child: MmBanner(kind: MmBannerKind.error, message: 'Chargement impossible.'),
      );
    }
    if (methods.value == null || settings.value == null) return const MmListSkeleton(rows: 3);
    return _Form(methods: methods.value!, proofs: settings.value!.display.proofsEnabled);
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.methods, required this.proofs});

  final List<MobileMoneyMethod> methods;
  final bool proofs;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  static const _codes = ['orange_money', 'moov_money'];
  late final _c = {
    for (final code in _codes)
      code: () {
        final m = widget.methods.where((x) => x.code == code).firstOrNull;
        return (
          number: TextEditingController(text: m?.number ?? ''),
          holder: TextEditingController(text: m?.holder ?? ''),
          ussd: TextEditingController(text: m?.ussd ?? ''),
        );
      }(),
  };
  late final _enabled = {
    for (final code in _codes) code: widget.methods.where((x) => x.code == code).firstOrNull?.enabled ?? false,
  };
  late bool _proofs = widget.proofs;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final c in _c.values) {
      c.number.addListener(_refresh);
      c.ussd.addListener(_refresh);
    }
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    for (final c in _c.values) {
      c.number.dispose();
      c.holder.dispose();
      c.ussd.dispose();
    }
    super.dispose();
  }

  MobileMoneyMethod _method(String code) {
    var number = _c[code]!.number.text.replaceAll(RegExp(r'[^0-9+]'), '');
    if (number.length == 8) number = '+226$number';
    final holder = _c[code]!.holder.text.trim();
    final ussd = _c[code]!.ussd.text.trim();
    return MobileMoneyMethod(
      code: code,
      enabled: _enabled[code]!,
      number: number,
      holder: holder.isEmpty ? null : holder,
      ussd: ussd.isEmpty ? null : ussd,
    );
  }

  Future<void> _save() async {
    final methods = [for (final code in _codes) _method(code)];
    final bad = methods.where((m) => m.enabled && !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(m.number)).firstOrNull;
    if (bad != null) {
      return setState(() => _error = '${bad.label} : numéro invalide (8 chiffres, ou au format +226…).');
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(mobileMoneyRepositoryProvider).saveMethods(methods, proofsEnabled: _proofs);
      ref
        ..invalidate(mobileMoneyMethodsProvider)
        ..invalidate(adminSettingsProvider);
      if (mounted) MmToast.show(context, 'Paiements enregistrés.', kind: MmBannerKind.success);
    } catch (e) {
      setState(() => _error = mmErrorMessage(e, 'Enregistrement impossible.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _provider(String code) {
    final on = _enabled[code]!;
    final dial = _method(code).dialCode(12500);
    return MmTile(
      children: [
        Row(
          children: [
            MobileMoneyLogo(code: code, size: 44, full: true),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    code == 'orange_money' ? 'Orange Money' : 'Moov Money',
                    style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    on ? 'Proposé aux clients' : 'Non proposé',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: on ? MmColors.successInk : MmColors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            Switch(
              key: ValueKey('enable-$code'),
              value: on,
              activeThumbColor: Colors.white,
              activeTrackColor: MmColors.success,
              onChanged: (v) => setState(() => _enabled[code] = v),
            ),
          ],
        ),
        const MmSettingDivider(),
        MmTextField(
          key: ValueKey('number-$code'),
          label: 'Numéro marchand',
          hint: '8 chiffres ou +226…',
          controller: _c[code]!.number,
          keyboardType: TextInputType.phone,
          showLabelAbove: true,
        ),
        MmTextField(label: 'Nom du titulaire (affiché au client)', controller: _c[code]!.holder, showLabelAbove: true),
        MmTextField(
          key: ValueKey('ussd-$code'),
          label: 'Code à composer',
          hint: code == 'orange_money' ? '*144*2*1*{numero}*{montant}#' : '*555*2*1*{numero}*{montant}#',
          controller: _c[code]!.ussd,
          showLabelAbove: true,
        ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: MmColors.surfaceMuted, borderRadius: BorderRadius.circular(10)),
          child: Row(
            children: [
              const Icon(Icons.dialpad, size: 18, color: MmColors.inkMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const MmSettingNote('Le client compose, pour une commande de 12\u202f500 F :'),
                    Text(
                      dial ?? 'Code à compléter',
                      key: ValueKey('dial-$code'),
                      style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: .3),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const MmSettingNote('{numero} et {montant} sont remplacés par votre numéro et le montant de la commande.'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.all(MmSizes.pageGutter),
          children: [
            for (final code in _codes) ...[_provider(code), const SizedBox(height: MmSpace.s3)],
            MmTile(
              title: 'Captures de paiement',
              icon: Icons.receipt_long_outlined,
              children: [
                MmSettingSwitch(
                  key: const ValueKey('proofs'),
                  label: 'Le client peut envoyer la capture de sa transaction',
                  hint: 'Conservées 12 mois après vérification (textes juridiques).',
                  value: _proofs,
                  onChanged: (v) => setState(() => _proofs = v),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: MmSpace.s3),
              MmBanner(kind: MmBannerKind.error, message: _error!),
            ],
          ],
        ),
      ),
      MmActionBar(
        children: [
          MmButton(
            key: const ValueKey('mm-save'),
            label: 'Enregistrer les paiements',
            loading: _busy,
            onPressed: _busy ? null : _save,
          ),
        ],
      ),
    ],
  );
}
