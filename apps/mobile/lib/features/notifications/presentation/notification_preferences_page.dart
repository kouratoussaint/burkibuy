import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../data/notifications_repository.dart';
import 'notifications_page.dart' show notificationsRepositoryProvider;

final notificationPreferencesProvider = FutureProvider.autoDispose<NotificationPreferences>(
  (ref) => ref.watch(notificationsRepositoryProvider).preferences(),
);

/// Préférences de notification (lot 10.2) : ce que l'on reçoit, et sur quel canal. Les étapes des commandes
/// restent toujours visibles dans l'application ; seule leur copie sur le téléphone se coupe.
class NotificationPreferencesPage extends ConsumerStatefulWidget {
  const NotificationPreferencesPage({super.key});

  static const route = '/notifications/preferences';

  @override
  ConsumerState<NotificationPreferencesPage> createState() => _NotificationPreferencesPageState();
}

class _NotificationPreferencesPageState extends ConsumerState<NotificationPreferencesPage> {
  NotificationPreferences? _local;

  Future<void> _set(String key, bool value) async {
    final before = _local;
    setState(() => _local = NotificationPreferences.fromJson({..._local!.toJson(), key: value}));
    try {
      final saved = await ref.read(notificationsRepositoryProvider).setPreferences({key: value});
      if (mounted) setState(() => _local = saved);
    } catch (e) {
      if (!mounted) return;
      setState(() => _local = before);
      MmToast.show(context, mmErrorMessage(e, 'Enregistrement impossible.'), kind: MmBannerKind.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(notificationPreferencesProvider);
    if (prefs case AsyncData(:final value) when _local == null) _local = value;
    final p = _local;
    return Scaffold(
      backgroundColor: MmColors.background,
      appBar: AppBar(title: const Text('Préférences de notification')),
      body: switch (prefs) {
        AsyncError(:final error) when p == null => MmErrorState(
          message: mmErrorMessage(error, 'Chargement impossible.'),
          offline: mmIsOffline(error),
          onRetry: () => ref.invalidate(notificationPreferencesProvider),
        ),
        _ when p == null => const MmListSkeleton(rows: 4, thumbnail: false),
        _ => ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            _Section(
              title: 'Ce que je reçois',
              children: [
                _Toggle(
                  keyName: 'orders',
                  title: 'Mes commandes',
                  subtitle: 'Confirmation, préparation, livraison, paiements',
                  value: p.orders,
                  onChanged: _set,
                ),
                _Toggle(
                  keyName: 'promotions',
                  title: 'Promotions et alertes',
                  subtitle: 'Points, baisses de prix et retours en stock de mes favoris',
                  value: p.promotions,
                  onChanged: _set,
                ),
                _Toggle(
                  keyName: 'account',
                  title: 'Mon compte',
                  subtitle: 'Sécurité, conditions, messages de la boutique',
                  value: p.account,
                  onChanged: _set,
                ),
              ],
            ),
            _Section(
              title: 'Comment',
              children: [
                _Toggle(
                  keyName: 'push',
                  title: 'Notifications sur le téléphone',
                  subtitle: 'Même quand l\'application est fermée',
                  value: p.push,
                  onChanged: _set,
                ),
                // E-mails (D96, maquette EC-M-Preferences) : seulement si une adresse est connue.
                if (p.email != null) ...[
                  ListTile(
                    key: const ValueKey('pref-email'),
                    leading: const Icon(Icons.mail_outline, color: MmColors.ink),
                    title: const Text('E-mails', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(p.email!, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 14),
                    child: Column(
                      children: [
                        _Toggle(
                          keyName: 'email_orders',
                          title: 'Mes commandes par e-mail',
                          subtitle: 'Reçu de paiement en pièce jointe',
                          value: p.emailOrders,
                          onChanged: _set,
                        ),
                        _Toggle(
                          keyName: 'email_promotions',
                          title: 'Promotions par e-mail',
                          subtitle: 'Points, retours en stock, baisses de prix, offres',
                          value: p.emailPromotions,
                          onChanged: _set,
                        ),
                      ],
                    ),
                  ),
                ],
                _Toggle(
                  keyName: 'whatsapp',
                  title: 'Messages WhatsApp',
                  subtitle: 'Choix mémorisé ; envoi dès que la boutique active ce canal',
                  value: p.whatsapp,
                  onChanged: _set,
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Text(
                'Les étapes de vos commandes restent toujours visibles dans l\'application, '
                'dans Commandes et dans les notifications. Les e-mails de sécurité du compte (confirmation, '
                'mot de passe) sont toujours envoyés.',
                style: TextStyle(fontSize: 12, color: MmColors.inkMuted),
              ),
            ),
          ],
        ),
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
        child: Text(
          title.toUpperCase(),
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: .6,
            color: MmColors.inkMuted,
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Material(
          color: MmColors.tile,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: Column(children: children),
        ),
      ),
    ],
  );
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.keyName,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String keyName;
  final String title;
  final String subtitle;
  final bool value;
  final Future<void> Function(String key, bool value) onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    key: ValueKey('pref-$keyName'),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text(subtitle, style: const TextStyle(fontSize: 12, color: MmColors.inkMuted)),
    value: value,
    activeThumbColor: MmColors.onPrimary,
    activeTrackColor: MmColors.primary,
    onChanged: (v) => onChanged(keyName, v),
  );
}
