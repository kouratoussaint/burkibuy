import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/rules/app_rules.dart';

/// Bandeau fermé : il revient à la prochaine ouverture, ou si le texte change.
class NoticeClosed extends Notifier<String?> {
  @override
  String? build() => null;

  void close(String text) => state = text;
}

final noticeClosedProvider = NotifierProvider<NoticeClosed, String?>(NoticeClosed.new);

/// Bandeau d'information sous l'en-tête de l'accueil (maquette L5-9).
class NoticeStrip extends ConsumerWidget {
  const NoticeStrip({super.key, required this.onOpen, this.gap = 0});

  final void Function(String link) onOpen;

  /// Espace au-dessus, sous la carte de la commande en cours.
  final double gap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notice = ref.watch(appRulesProvider).value?.notice;
    if (notice == null || !notice.isLive(DateTime.now()) || ref.watch(noticeClosedProvider) == notice.text) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: EdgeInsets.only(top: gap),
      child: NoticeBanner(
        notice: notice,
        onTap: notice.link == 'none' ? null : () => onOpen(notice.link),
        onClose: () => ref.read(noticeClosedProvider.notifier).close(notice.text),
      ),
    );
  }
}

/// Dessin du bandeau, aussi utilisé comme aperçu dans la console.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({super.key, required this.notice, this.onTap, this.onClose});

  final AppNotice notice;
  final VoidCallback? onTap;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final c = noticeColors[notice.color] ?? noticeColors['yellow']!;
    return Material(
      key: const ValueKey('notice'),
      color: c.bg,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(
            children: [
              Icon(Icons.campaign_outlined, size: 21, color: c.ink),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    notice.text.isEmpty ? 'Votre message' : notice.text,
                    style: TextStyle(color: c.ink, fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                ),
              ),
              if (onClose != null)
                IconButton(
                  tooltip: 'Fermer le message',
                  icon: Icon(Icons.close, size: 20, color: c.ink),
                  onPressed: onClose,
                )
              else
                const SizedBox(width: 16),
            ],
          ),
        ),
      ),
    );
  }
}
