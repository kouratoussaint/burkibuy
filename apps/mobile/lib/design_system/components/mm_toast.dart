import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../tokens.g.dart';
import 'mm_banner.dart';

/// Toast du Design System, toujours affiché **en haut de l'écran** (règle UI-04,
/// demandée le 13/12/2026). Un seul toast à la fois ; il survit à la fermeture de
/// l'écran qui l'a déclenché (ex. « Profil enregistré » puis retour).
/// Fermeture : automatique, par appui ou en le glissant vers le haut.
abstract final class MmToast {
  static OverlayEntry? _entry;

  static void show(
    BuildContext context,
    String message, {
    MmBannerKind kind = MmBannerKind.info,
    Duration duration = const Duration(seconds: 3),
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    hide();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ToastView(
        message: message,
        kind: kind,
        duration: duration,
        onDismissed: () {
          if (identical(_entry, entry)) hide();
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }

  /// Retire immédiatement le toast affiché (tests, changement d'écran).
  static void hide() {
    _entry?.remove();
    _entry = null;
  }
}

class _ToastView extends StatefulWidget {
  const _ToastView({required this.message, required this.kind, required this.duration, required this.onDismissed});

  final String message;
  final MmBannerKind kind;
  final Duration duration;
  final VoidCallback onDismissed;

  @override
  State<_ToastView> createState() => _ToastViewState();
}

class _ToastViewState extends State<_ToastView> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: MmMotion.transition)
    ..forward();
  bool _closing = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, dismiss); // minuterie propre à ce toast
  }

  Future<void> dismiss() async {
    if (_closing || !mounted) return;
    _closing = true;
    await _controller.reverse();
    widget.onDismissed();
  }

  @override
  void dispose() {
    _timer.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (widget.kind) {
      MmBannerKind.success => (MmColors.success, Icons.check_circle),
      MmBannerKind.error => (MmColors.error, Icons.cancel),
      MmBannerKind.warning => (MmColors.warning, Icons.warning_amber_rounded),
      MmBannerKind.info => (MmColors.info, Icons.info),
    };
    final curve = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, MmSpace.s2, MmSizes.pageGutter, 0),
          child: SlideTransition(
            position: Tween(begin: const Offset(0, -1.2), end: Offset.zero).animate(curve),
            child: FadeTransition(
              opacity: curve,
              child: Dismissible(
                key: const ValueKey('mm-toast'),
                direction: DismissDirection.up,
                onDismissed: (_) => widget.onDismissed(),
                child: Semantics(
                  liveRegion: true,
                  container: true,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(MmRadius.lg),
                      boxShadow: MmShadows.medium,
                    ),
                    child: Material(
                      color: MmColors.tile,
                      borderRadius: BorderRadius.circular(MmRadius.lg),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: dismiss,
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ColoredBox(color: color, child: const SizedBox(width: 4)),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: MmSpace.s4, vertical: MmSpace.s3),
                                  child: Row(
                                    children: [
                                      Icon(icon, color: color, size: 22),
                                      const SizedBox(width: MmSpace.s3),
                                      Expanded(
                                        child: Text(
                                          widget.message,
                                          style: const TextStyle(
                                            fontFamily: MmFonts.body,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w500,
                                            color: MmColors.ink,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
