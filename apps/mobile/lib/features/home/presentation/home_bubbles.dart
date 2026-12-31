import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/rules/app_guide.dart';
import '../../../design_system/tokens.g.dart';

/// Endroits de l'accueil montrés par les bulles, dans l'ordre du guide.
enum GuideSpot { search, articles, cart, account }

/// Repère un endroit de l'écran pour les bulles, sans clé globale (l'accueil peut être présent deux fois pendant un
/// changement d'onglet : le dernier affiché gagne).
class GuideTarget extends StatefulWidget {
  const GuideTarget({super.key, required this.spot, required this.child});

  final GuideSpot spot;
  final Widget child;

  static final _live = <GuideSpot, State<GuideTarget>>{};

  static Rect? rectOf(GuideSpot spot, RenderBox within) {
    final box = _live[spot]?.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: within) & box.size;
  }

  @override
  State<GuideTarget> createState() => _GuideTargetState();
}

class _GuideTargetState extends State<GuideTarget> {
  @override
  void initState() {
    super.initState();
    GuideTarget._live[widget.spot] = this;
  }

  @override
  void dispose() {
    if (GuideTarget._live[widget.spot] == this) GuideTarget._live.remove(widget.spot);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Bulles du guide sur le vrai accueil (maquettes DG-4 à DG-7) : l'endroit reste clair, le reste est assombri.
class HomeBubblesLayer extends ConsumerStatefulWidget {
  const HomeBubblesLayer({super.key});

  @override
  ConsumerState<HomeBubblesLayer> createState() => _HomeBubblesLayerState();
}

class _HomeBubblesLayerState extends ConsumerState<HomeBubblesLayer> {
  final _me = GlobalKey();
  Rect? _hole;
  int? _measured;

  void _measure(int step) {
    if (!mounted) return;
    final me = _me.currentContext?.findRenderObject();
    if (me is! RenderBox || !me.hasSize) return;
    final spot = GuideSpot.values[step];
    // Articles et Compte : cases 3 et 5 de la barre du bas, repérée en entier (cinq cases de 60 de haut).
    final bar = spot == GuideSpot.articles || spot == GuideSpot.account;
    var r = GuideTarget.rectOf(bar ? GuideSpot.articles : spot, me);
    if (r != null) {
      final cell = (r.width - 8) / 5;
      r = switch (spot) {
        GuideSpot.search => r.inflate(4),
        GuideSpot.cart => Rect.fromCircle(center: r.center, radius: 21),
        // Le bouton rond dépasse au-dessus de la barre.
        GuideSpot.articles => Rect.fromCircle(center: Offset(r.center.dx, r.top + 8), radius: 33),
        GuideSpot.account => Rect.fromLTWH(r.left + 4 + cell * 4 + (cell - 66) / 2, r.top + 2, 66, 60),
      };
    }
    if (r != _hole || step != _measured) {
      setState(() {
        _hole = r;
        _measured = step;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final step = ref.watch(homeBubblesProvider);
    if (step == null) return const SizedBox.shrink();
    final guide = ref.watch(appGuideProvider).value ?? const AppGuide();
    final items = guide.bubbles.items;
    if (step >= items.length) return const SizedBox.shrink();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure(step));
    final hole = _measured == step ? _hole : null;
    final last = step == items.length - 1;
    final notifier = ref.read(homeBubblesProvider.notifier);
    return BlockSemantics(
      child: LayoutBuilder(
        key: _me,
        builder: (context, box) {
          final below = hole == null || hole.center.dy < box.maxHeight / 2;
          final card = Container(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
            decoration: BoxDecoration(color: MmColors.surface, borderRadius: BorderRadius.circular(20)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  guide.fill(items[step].title),
                  style: const TextStyle(fontFamily: MmFonts.heading, fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  guide.fill(items[step].text),
                  style: const TextStyle(fontSize: 15, height: 1.4, color: MmColors.inkMuted),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Text(
                      '${step + 1} sur ${items.length}',
                      style: const TextStyle(fontWeight: FontWeight.w600, color: MmColors.inkMuted),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Row(
                          children: [
                            if (!last)
                              TextButton(
                                key: const ValueKey('bubble-skip'),
                                style: TextButton.styleFrom(foregroundColor: MmColors.inkMuted),
                                onPressed: notifier.stop,
                                child: const Text(
                                  'Passer',
                                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                                ),
                              ),
                            const SizedBox(width: 6),
                            FilledButton(
                              key: const ValueKey('bubble-next'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(96, 46),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              onPressed: () => notifier.next(items.length),
                              child: Text(
                                last ? 'C’est parti' : 'Suivant',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
          const gap = 20.0;
          return Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                // Rien ne s'ouvre dessous pendant le guide.
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {},
                    child: CustomPaint(painter: _SpotPainter(hole, GuideSpot.values[step] == GuideSpot.search)),
                  ),
                ),
                if (hole != null) ...[
                  Positioned(
                    left: hole.center.dx.clamp(38, box.maxWidth - 38) - 11,
                    top: below ? hole.bottom + gap - 9 : null,
                    bottom: below ? null : box.maxHeight - hole.top + gap - 9,
                    child: Transform.rotate(
                      angle: .7854,
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(color: MmColors.surface, borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    top: below ? hole.bottom + gap : null,
                    bottom: below ? null : box.maxHeight - hole.top + gap,
                    child: card,
                  ),
                ] else if (_measured == step)
                  // Endroit introuvable : la bulle reste lisible, au centre.
                  Positioned.fill(
                    child: Center(
                      child: Padding(padding: const EdgeInsets.all(16), child: card),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SpotPainter extends CustomPainter {
  const _SpotPainter(this.hole, this.wide);

  final Rect? hole;
  final bool wide;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Path()..addRect(Offset.zero & size);
    final h = hole;
    final dim = Paint()..color = const Color(0xB8111827);
    if (h == null) {
      canvas.drawPath(all, dim);
      return;
    }
    final spot = RRect.fromRectAndRadius(h, Radius.circular(wide ? 18 : (h.width == h.height ? h.width / 2 : 18)));
    canvas
      ..drawPath(Path.combine(PathOperation.difference, all, Path()..addRRect(spot)), dim)
      ..drawRRect(
        spot.inflate(2),
        Paint()
          ..color = MmColors.highlight
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
  }

  @override
  bool shouldRepaint(_SpotPainter old) => old.hole != hole || old.wide != wide;
}
