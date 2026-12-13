import 'package:material_ui/material_ui.dart';

import '../tokens.g.dart';

enum MmBannerKind { success, error, warning, info }

/// États de feedback du Design System (succès, échec, attention, information).
class MmBanner extends StatelessWidget {
  const MmBanner({super.key, required this.kind, required this.message, this.title});

  final MmBannerKind kind;
  final String message;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (kind) {
      MmBannerKind.success => (MmColors.success, Icons.check_circle),
      MmBannerKind.error => (MmColors.error, Icons.cancel),
      MmBannerKind.warning => (MmColors.warning, Icons.warning_amber_rounded),
      MmBannerKind.info => (MmColors.info, Icons.info),
    };
    return Semantics(
      liveRegion: true,
      child: AnimatedContainer(
        duration: MmMotion.feedback,
        padding: const EdgeInsets.all(MmSpace.s4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(MmRadius.lg),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: MmSpace.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title != null)
                    Text(title!, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: MmColors.ink)),
                  Text(message, style: Theme.of(context).textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
