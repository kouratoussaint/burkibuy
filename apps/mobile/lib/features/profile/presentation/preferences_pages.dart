import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/rules/text_size.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_tabs.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/components/mm_v2.dart' show mmErrorMessage;
import '../../../design_system/tokens.g.dart';
import '../../payments/payment_logos.dart' show MobileMoneyLogo;
import '../../shops/presentation/options/option_parts.dart';
import '../../taste/taste_pages.dart' show TastePanel;
import '../data/profile_repository.dart';
import 'profile_providers.dart';

const payChoices = <(String, String, String?)>[
  ('orange_money', 'Orange Money', null),
  ('moov_money', 'Moov Money', null),
  ('cod', 'À la livraison', 'Si la boutique l’accepte'),
  ('ask', 'Me demander à chaque fois', null),
];

/// Choix unique dans une liste, avec sa coche.
class PickRow extends StatelessWidget {
  const PickRow({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
    this.hint,
    this.boxed = false,
    this.line = true,
    this.fontSize,
  });

  final String label;
  final String? hint;
  final Widget? leading;
  final bool selected;
  final VoidCallback onTap;

  /// Encadré (paiement), ou simple ligne séparée.
  final bool boxed;

  /// Trait au-dessus d'une ligne simple ; sans objet pour la première.
  final bool line;
  final double? fontSize;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: boxed ? BorderRadius.circular(12) : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        margin: boxed ? const EdgeInsets.only(bottom: 8) : null,
        padding: EdgeInsets.symmetric(horizontal: boxed ? 14 : 4, vertical: 8),
        decoration: boxed
            ? BoxDecoration(
                color: selected ? const Color(0xFFF0F6F0) : null,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: selected ? MmColors.primary : MmColors.border, width: selected ? 2 : 1),
              )
            : line
            ? const BoxDecoration(
                border: Border(top: BorderSide(color: MmColors.border)),
              )
            : null,
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontWeight: selected || boxed ? FontWeight.w600 : FontWeight.w400,
                      fontSize: fontSize,
                    ),
                  ),
                  if (hint != null) Text(hint!, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                ],
              ),
            ),
            if (selected) const Icon(Icons.check, color: MmColors.primary),
          ],
        ),
      ),
    ),
  );
}

/// Mes préférences (maquette L5-13), ouvert depuis Mes informations.
class MyPreferencesPage extends ConsumerWidget {
  const MyPreferencesPage({super.key});

  static const route = '/profil/preferences';

  Future<void> _set(BuildContext context, WidgetRef ref, {String? payment, String? city}) async {
    try {
      await ref.read(shoppingPreferencesProvider.notifier).set(payment: payment, city: city);
    } catch (e) {
      if (context.mounted) {
        MmToast.show(context, mmErrorMessage(e, 'Enregistrement impossible.'), kind: MmBannerKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final addresses = ref.watch(addressesProvider).value ?? const <Address>[];
    final main = addresses.where((a) => a.isDefault).firstOrNull ?? addresses.firstOrNull;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Mes préférences')),
      body: OptionBody(
        value: ref.watch(shoppingPreferencesProvider),
        retry: () => ref.invalidate(shoppingPreferencesProvider),
        builder: (p) => ListView(
          padding: const EdgeInsets.all(12),
          children: [
            MmPanel(
              title: 'Paiement préféré',
              children: [
                for (final (code, label, hint) in payChoices)
                  PickRow(
                    key: ValueKey('pay-$code'),
                    boxed: true,
                    label: label,
                    hint: hint,
                    leading: code.endsWith('_money') ? MobileMoneyLogo(code: code, size: 28) : null,
                    selected: p.payment == code,
                    onTap: () => _set(context, ref, payment: code),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            MmPanel(
              title: 'Livraison',
              children: [
                OptionRow(
                  key: const ValueKey('pref-city'),
                  icon: Icons.place_outlined,
                  tone: MmTone.ok,
                  label: 'Ville',
                  value: p.city ?? main?.city ?? 'À choisir',
                  onTap: () async {
                    final cities = await ref.read(citiesProvider.future);
                    if (!context.mounted) return;
                    final city = await showOptionSheet<String>(
                      context,
                      'Votre ville',
                      (c) => Column(
                        children: [
                          for (final v in cities)
                            PickRow(label: v, selected: v == (p.city ?? main?.city), onTap: () => Navigator.pop(c, v)),
                        ],
                      ),
                    );
                    if (city != null && context.mounted) await _set(context, ref, city: city);
                  },
                ),
                OptionRow(
                  key: const ValueKey('pref-address'),
                  icon: Icons.home_outlined,
                  tone: MmTone.ok,
                  label: 'Adresse par défaut',
                  value: main == null
                      ? 'Aucune adresse'
                      : [
                          main.label,
                          main.district,
                          main.landmark,
                        ].whereType<String>().where((s) => s.isNotEmpty).join(', '),
                  onTap: () => context.push(Routes.addresses),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 12, 4, 0),
              child: Text(
                'Déjà choisis quand vous commandez. Vous pouvez changer à chaque commande.',
                style: TextStyle(color: MmColors.inkMuted),
              ),
            ),
            const TastePanel(),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// Taille du texte, avec un aperçu (maquette L5-15), ouvert depuis Animations et sons.
class TextSizePage extends ConsumerWidget {
  const TextSizePage({super.key});

  static const route = '/profil/taille-du-texte';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = ref.watch(textSizeProvider);
    final set = ref.read(textSizeProvider.notifier).set;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Taille du texte')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          // L'aperçu suit la taille de l'écran entier : elle change dès qu'on la choisit.
          const MmPanel(
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 34,
                    backgroundColor: MmColors.iconTint,
                    child: Icon(Icons.checkroom_outlined, size: 34, color: MmColors.primary),
                  ),
                  SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Chemise homme faso danfani', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                        Text(
                          '12 500 F',
                          style: TextStyle(fontFamily: MmFonts.heading, fontSize: 18, fontWeight: FontWeight.w700),
                        ),
                        Text('Livré demain à Ouagadougou', style: TextStyle(fontSize: 13.5, color: MmColors.inkMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          MmPanel(
            children: [
              for (final s in TextSize.values)
                MediaQuery.withNoTextScaling(
                  child: PickRow(
                    line: s != TextSize.values.first,
                    key: ValueKey('text-${s.name}'),
                    label: s.label,
                    fontSize: 15 * s.scale,
                    selected: size == s,
                    onTap: () => set(s),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          MmPanel(
            children: [
              SwitchRow(
                key: const ValueKey('text-phone'),
                divider: false,
                label: 'Suivre le réglage du téléphone',
                hint: 'Sinon, la taille choisie ici',
                value: size == null,
                onChanged: (v) => set(v ? null : TextSize.normal),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
