import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/supabase/providers.dart';
import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_setting_row.dart';
import '../../design_system/components/mm_tabs.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart' show mmErrorMessage;
import '../../design_system/tokens.g.dart';
import '../admin/data/rules_repository.dart';
import '../shops/presentation/options/option_parts.dart';
import 'taste.dart';

/// Compte › Mes préférences : voir, couper ou effacer ses goûts. Rien quand la fonction est coupée dans la console.
class TastePanel extends ConsumerWidget {
  const TastePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(myTastesProvider).value;
    if (t == null || !t.open) return const SizedBox.shrink();
    Future<void> run(Future<void> Function(TasteRepository) op, [String? done]) async {
      try {
        await op(ref.read(tasteRepositoryProvider));
        ref.invalidate(myTastesProvider);
        await ref.read(feedProvider.notifier).refresh();
        if (done != null && context.mounted) MmToast.show(context, done, kind: MmBannerKind.success);
      } catch (e) {
        if (context.mounted) {
          MmToast.show(context, mmErrorMessage(e, 'Enregistrement impossible.'), kind: MmBannerKind.error);
        }
      }
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: MmPanel(
        title: 'Articles selon mes goûts',
        children: [
          SwitchRow(
            key: const ValueKey('taste-on'),
            divider: false,
            label: 'Montrer d’abord ce que j’aime',
            hint: !t.on
                ? 'Coupé : vos goûts sont effacés et ne sont plus gardés.'
                : t.names.isEmpty
                ? 'Rien pour le moment. L’ordre des articles suivra ce que vous regardez.'
                : 'En ce moment : ${t.names.join(', ')}.',
            value: t.on,
            onChanged: (v) => run((r) => r.turn(on: v)),
          ),
          if (t.on && t.names.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('taste-clear'),
                onPressed: () => run((r) => r.clear(), 'Vos goûts sont effacés.'),
                child: const Text('Effacer mes goûts'),
              ),
            ),
        ],
      ),
    );
  }
}

const _parts = <(String, String, String)>[
  ('same', 'Ce que le client regarde', 'Articles de ses catégories préférées'),
  ('near', 'Même grande catégorie', 'Articles proches de ses goûts'),
  ('other', 'Découverte', 'Meilleures ventes, nouveautés et promos d’ailleurs'),
];

/// Console › Paramètres › Articles selon les goûts : marche ou arrêt, et le mélange sur dix articles.
class AdminTastePage extends ConsumerStatefulWidget {
  const AdminTastePage({super.key});

  static const route = '/admin/parametres/gouts';
  static const title = 'Articles selon les goûts';

  @override
  ConsumerState<AdminTastePage> createState() => _AdminTastePageState();
}

class _AdminTastePageState extends ConsumerState<AdminTastePage> {
  bool? _on;
  final _values = {for (final (k, _, _) in _parts) k: TextEditingController()};
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _values.values) {
      c.dispose();
    }
    super.dispose();
  }

  int get _total => _values.values.fold(0, (a, c) => a + (int.tryParse(c.text) ?? 0));

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await ref.read(rulesRepositoryProvider).save({
        'reco.taste': {
          'on': _on,
          for (final MapEntry(:key, :value) in _values.entries) key: int.tryParse(value.text) ?? 0,
        },
      });
      ref
        ..invalidate(rulesSettingsProvider)
        ..invalidate(myTastesProvider);
      if (mounted) MmToast.show(context, 'Réglage enregistré.', kind: MmBannerKind.success);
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
    if (settings.value case final v? when _on == null) {
      final t = v['reco.taste'] is Map ? v['reco.taste'] as Map : const {};
      _on = t['on'] == true;
      for (final MapEntry(:key, :value) in _values.entries) {
        value.text = '${t[key] ?? 0}';
      }
    }
    final allowed = !perms.hasValue || perms.value!.contains('settings.manage');
    final ready = _on != null && allowed;
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text(AdminTastePage.title)),
      bottomNavigationBar: !ready
          ? null
          : BottomAction(label: 'Enregistrer', loading: _busy, onPressed: _busy || _total != 10 ? null : _save),
      body: !allowed
          ? ListView(
              padding: const EdgeInsets.all(MmSizes.pageGutter),
              children: const [
                MmBanner(kind: MmBannerKind.info, message: 'Cette page demande la permission « Paramètres ».'),
              ],
            )
          : !ready
          ? OptionBody<Map<String, dynamic>>(
              value: settings,
              retry: () => ref.invalidate(rulesSettingsProvider),
              builder: (_) => const SizedBox.shrink(),
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                MmPanel(
                  children: [
                    SwitchRow(
                      key: const ValueKey('reco.taste'),
                      divider: false,
                      label: AdminTastePage.title,
                      hint: 'Chaque client voit d’abord ce qu’il aime, dans l’application et sur le site',
                      value: _on!,
                      onChanged: (v) => setState(() => _on = v),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                MmPanel(
                  title: 'Sur 10 articles',
                  children: [
                    for (final (k, label, hint) in _parts)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: MmSettingRow(
                          label: label,
                          hint: hint,
                          child: SizedBox(
                            width: 90,
                            child: TextField(
                              key: ValueKey('taste-$k'),
                              controller: _values[k],
                              textAlign: TextAlign.end,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(2),
                              ],
                              decoration: const InputDecoration(isDense: true),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                        ),
                      ),
                    Text(
                      _total == 10 ? 'Total : 10 articles' : 'Le total doit faire 10 articles ($_total ici).',
                      key: const ValueKey('taste-total'),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: _total == 10 ? MmColors.ink : MmColors.error,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const MmSettingNote(
                  'Dans « Pour vous » et l’onglet Articles. Un filtre ou un tri choisi par le client ne change pas. '
                  'Chaque client peut couper la fonction ou effacer ses goûts dans son compte.',
                ),
              ],
            ),
    );
  }
}
