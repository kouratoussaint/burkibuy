import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/components/mm_banner.dart';
import '../../../design_system/components/mm_toast.dart';
import '../../../design_system/components/mm_tone.dart';
import '../../../design_system/components/mm_v2.dart';
import '../../../design_system/tokens.g.dart';
import '../data/notifications_repository.dart';
import 'notifications_page.dart' show notificationsRepositoryProvider;
import 'blocked_notice.dart';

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
      appBar: AppBar(title: const Text('Notifications')),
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
                  icon: Icons.inventory_2_outlined,
                  tone: MmTone.info,
                  title: 'Suivi de mes commandes',
                  subtitle: 'Confirmée, en route, livrée',
                  value: p.orders,
                  onChanged: _set,
                ),
                _Toggle(
                  keyName: 'payments',
                  icon: Icons.payments_outlined,
                  tone: MmTone.ok,
                  title: 'Paiements et rappels',
                  subtitle: null,
                  value: p.payments,
                  onChanged: _set,
                ),
                _Toggle(
                  keyName: 'promotions',
                  icon: Icons.percent_rounded,
                  tone: MmTone.bad,
                  title: 'Promotions',
                  subtitle: 'Une à deux par semaine au plus',
                  value: p.promotions,
                  onChanged: _set,
                ),
                _Toggle(
                  keyName: 'favorites',
                  icon: Icons.favorite_border_rounded,
                  tone: MmTone.bad,
                  title: 'Mes favoris',
                  subtitle: 'Baisse de prix, retour en stock',
                  value: p.favorites,
                  onChanged: _set,
                ),
                _Toggle(
                  keyName: 'reopen',
                  icon: Icons.storefront_outlined,
                  tone: MmTone.ok,
                  title: 'Réouverture d’une boutique',
                  subtitle: null,
                  value: p.reopen,
                  onChanged: _set,
                ),
                _Toggle(
                  keyName: 'points',
                  icon: Icons.star_outline_rounded,
                  tone: MmTone.wait,
                  title: 'Points de fidélité',
                  subtitle: null,
                  value: p.points,
                  onChanged: _set,
                ),
                _Toggle(
                  keyName: 'account',
                  icon: Icons.person_outline,
                  tone: MmTone.mute,
                  title: 'Mon compte',
                  subtitle: 'Conditions, messages de BurkiBuy',
                  value: p.account,
                  onChanged: _set,
                ),
              ],
            ),
            const BlockedNotice(margin: EdgeInsets.only(bottom: MmSpace.s4)),
            _Section(
              title: 'Comment',
              children: [
                _Toggle(
                  keyName: 'push',
                  title: 'Sur le téléphone',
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
                // Messages WhatsApp : réglage à remettre ici quand un fournisseur les enverra vraiment.
              ],
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Text(
                'Les étapes de vos commandes restent toujours visibles dans l\'application, '
                'dans Commandes et dans les notifications. La sécurité de votre compte est toujours notifiée.',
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
    this.icon,
    this.tone = MmTone.ok,
    required this.value,
    required this.onChanged,
  });

  final String keyName;
  final String title;
  final String? subtitle;
  final IconData? icon;
  final MmTone tone;
  final bool value;
  final Future<void> Function(String key, bool value) onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    key: ValueKey('pref-$keyName'),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    secondary: icon == null ? null : MmToneIcon(icon!, tone: tone),
    subtitle: subtitle == null ? null : Text(subtitle!, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
    value: value,
    activeThumbColor: MmColors.onPrimary,
    activeTrackColor: MmColors.primary,
    onChanged: (v) => onChanged(keyName, v),
  );
}
