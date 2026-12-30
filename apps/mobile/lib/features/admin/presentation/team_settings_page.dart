import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/supabase/providers.dart';
import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_tabs.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/components/mm_v2.dart' show mmErrorMessage;
import '../../../design_system/tokens.g.dart';
import '../../profile/presentation/preferences_pages.dart' show PickRow;
import '../../shops/presentation/options/option_parts.dart';
import '../data/rules_repository.dart';
import '../domain/opening_page.dart';

/// « Mes réglages » d'un membre de l'équipe (maquette L5-17) : page d'ouverture et alertes de son rôle.
class TeamSettingsPage extends ConsumerStatefulWidget {
  const TeamSettingsPage({super.key});

  static const route = '/admin/mes-reglages';

  @override
  ConsumerState<TeamSettingsPage> createState() => _TeamSettingsPageState();
}

class _TeamSettingsPageState extends ConsumerState<TeamSettingsPage> {
  TeamSettings? _saved;

  static const _icons = {
    OpeningPage.client: (Icons.home_outlined, MmTone.ok),
    OpeningPage.team: (Icons.bar_chart_rounded, MmTone.ok),
    OpeningPage.orders: (MmIcons.orders, MmTone.info),
    OpeningPage.deliveries: (Icons.local_shipping_outlined, MmTone.info),
    OpeningPage.proofs: (MmIcons.proofs, MmTone.wait),
  };

  Future<void> _set(String key, Object value) async {
    try {
      final s = await ref.read(rulesRepositoryProvider).setMySettings({key: value});
      await OpeningMemory.save(ref.read(currentUserIdProvider), s.opening);
      if (mounted) setState(() => _saved = s);
    } catch (e) {
      if (mounted) MmToast.show(context, mmErrorMessage(e, 'Enregistrement impossible.'), kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(myPermissionsProvider).value ?? const <String>{};
    bool allowed(OpeningPage p) => switch (p) {
      OpeningPage.orders => perms.contains('orders.read'),
      OpeningPage.deliveries => perms.contains('deliveries.manage') || perms.contains('orders.manage'),
      OpeningPage.proofs => perms.contains('payments.record'),
      _ => true,
    };
    return Scaffold(
      backgroundColor: MmColors.surfaceMuted,
      appBar: AppBar(title: const Text('Mes réglages')),
      body: OptionBody(
        value: ref.watch(teamSettingsProvider),
        retry: () => ref.invalidate(teamSettingsProvider),
        builder: (loaded) {
          final s = _saved ?? loaded;
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              MmPanel(
                title: 'Page d’ouverture',
                children: [
                  for (final p in OpeningPage.values)
                    if (allowed(p))
                      PickRow(
                        key: ValueKey('open-${p.name}'),
                        leading: MmToneIcon(_icons[p]!.$1, tone: _icons[p]!.$2),
                        label: p.label,
                        selected: s.opening == p,
                        onTap: () => _set('opening', p.name),
                      ),
                ],
              ),
              const SizedBox(height: 12),
              MmPanel(
                title: 'Mes alertes',
                trailing: Text(s.roles.join(', '), style: const TextStyle(color: MmColors.inkMuted)),
                children: [
                  if (s.alerts.isEmpty) const Text('Aucune alerte pour votre rôle.'),
                  for (final a in s.alerts)
                    SwitchRow(
                      key: ValueKey('alert-${a.key}'),
                      label: a.label,
                      value: a.on,
                      onChanged: (v) => _set(a.key, v),
                    ),
                  if (s.digest case final d?)
                    SwitchRow(
                      key: const ValueKey('alert-digest'),
                      label: 'Résumé du soir',
                      hint: 'À ${d.hour} h',
                      value: d.on,
                      onChanged: (v) => _set('digest', v),
                    ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 12, 4, 24),
                child: Text(
                  'Seules les alertes de votre rôle apparaissent. La sécurité est toujours notifiée.',
                  style: TextStyle(color: MmColors.inkMuted),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
