import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/push/phone_notifications.dart';
import '../../../design_system/tokens.g.dart';

/// Rappel fermé sur l'accueil : il revient au bout de sept jours si les notifications restent bloquées.
final blockedNoticeHiddenProvider = AsyncNotifierProvider<BlockedNoticeHidden, bool>(BlockedNoticeHidden.new);

class BlockedNoticeHidden extends AsyncNotifier<bool> {
  static const _key = 'notifications.blocked_closed_at';

  @override
  Future<bool> build() async {
    final at = (await SharedPreferences.getInstance()).getInt(_key);
    return at != null && DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at)).inDays < 7;
  }

  Future<void> close() async {
    state = const AsyncData(true);
    await (await SharedPreferences.getInstance()).setInt(_key, DateTime.now().millisecondsSinceEpoch);
  }
}

/// « Notifications bloquées sur ce téléphone », avec le bouton vers le réglage du téléphone. Rien si tout est autorisé.
class BlockedNotice extends ConsumerWidget {
  const BlockedNotice({super.key, this.closable = false, this.margin = EdgeInsets.zero});

  /// Sur l'accueil : la personne peut le fermer.
  final bool closable;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(notificationsBlockedProvider)) return const SizedBox.shrink();
    if (closable && ref.watch(blockedNoticeHiddenProvider).value != false) return const SizedBox.shrink();
    return Padding(
      padding: margin,
      child: Material(
        key: const ValueKey('notifications-blocked'),
        color: const Color(0xFFFFF6D1),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(Icons.notifications_off_outlined, color: MmColors.ink),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Notifications bloquées sur ce téléphone',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                    Text(
                      'Vous ne serez pas prévenu de l’avancement de vos commandes.',
                      style: TextStyle(fontSize: 13.5, height: 1.35, color: MmColors.inkMuted),
                    ),
                    SizedBox(height: 8),
                    FilledButton(
                      key: ValueKey('notifications-allow'),
                      onPressed: PhoneNotifications.openSettings,
                      child: Text('Autoriser'),
                    ),
                  ],
                ),
              ),
              if (closable)
                IconButton(
                  tooltip: 'Fermer',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => ref.read(blockedNoticeHiddenProvider.notifier).close(),
                )
              else
                const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
