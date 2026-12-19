import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/feedback/feedback.dart';
import '../tokens.g.dart';

/// Micro-animations validées le 17/12/2026 (D109) : ajout au panier, favori, paiement validé. Toutes respectent
/// le réglage « Animations » et la demande d'animations réduites du téléphone.

/// Coche de réussite qui se dessine, avec une onde et quelques confettis (commande envoyée). Joue le son « succès ».
class MmSuccessBurst extends ConsumerStatefulWidget {
  const MmSuccessBurst({super.key, this.size = 64, this.sound = true});

  final double size;
  final bool sound;

  @override
  ConsumerState<MmSuccessBurst> createState() => _MmSuccessBurstState();
}

class _MmSuccessBurstState extends ConsumerState<MmSuccessBurst> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  final _confetti = <({double a, double v, double spin, Color color})>[];

  @override
  void initState() {
    super.initState();
    final r = math.Random(7);
    const colors = [MmColors.primary, MmColors.ink, MmColors.success, Color(0xFFFBBF24)];
    for (var i = 0; i < 22; i++) {
      _confetti.add((
        a: r.nextDouble() * math.pi * 2,
        v: 50 + r.nextDouble() * 70,
        spin: r.nextDouble() * 9,
        color: colors[i % colors.length],
      ));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.sound) ref.read(feedbackProvider).fire(MmSound.ok, MmHaptic.success);
      if (mmAnimate(context, ref)) {
        _c.forward();
      } else {
        _c.value = 1;
      }
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.size * 3,
    height: widget.size * 2,
    child: AnimatedBuilder(
      animation: _c,
      builder: (_, _) => CustomPaint(
        key: const ValueKey('success-burst'),
        painter: _BurstPainter(t: _c.value, size: widget.size, confetti: _confetti),
      ),
    ),
  );
}

class _BurstPainter extends CustomPainter {
  _BurstPainter({required this.t, required this.size, required this.confetti});

  final double t;
  final double size;
  final List<({double a, double v, double spin, Color color})> confetti;

  @override
  void paint(Canvas canvas, Size s) {
    final c = Offset(s.width / 2, s.height / 2);
    final grow = Curves.elasticOut.transform((t / .45).clamp(0.0, 1.0));
    final r = size / 2 * grow;
    // Onde.
    final ring = ((t - .15) / .6).clamp(0.0, 1.0);
    if (ring > 0 && ring < 1) {
      canvas.drawCircle(
        c,
        size / 2 + ring * size * .6,
        Paint()
          ..color = MmColors.success.withValues(alpha: 1 - ring)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
    canvas.drawCircle(c, r, Paint()..color = MmColors.success);
    // Coche qui se dessine.
    final k = ((t - .25) / .3).clamp(0.0, 1.0);
    if (k > 0) {
      final u = size / 64;
      final path = Path()
        ..moveTo(c.dx - 13 * u, c.dy + 1 * u)
        ..lineTo(c.dx - 4 * u, c.dy + 10 * u)
        ..lineTo(c.dx + 14 * u, c.dy - 9 * u);
      final m = path.computeMetrics().first;
      canvas.drawPath(
        m.extractPath(0, m.length * k),
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5 * u
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    // Confettis.
    final f = ((t - .2) / .8).clamp(0.0, 1.0);
    if (f > 0 && f < 1) {
      final ease = Curves.easeOutCubic.transform(f);
      for (final p in confetti) {
        final d = p.v * ease * size / 64;
        final pos = c + Offset(math.cos(p.a) * d, math.sin(p.a) * d + 40 * f * f * size / 64);
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(p.spin * f);
        canvas.drawRRect(
          RRect.fromRectAndRadius(const Rect.fromLTWH(-3.5, -5.5, 7, 11), const Radius.circular(2)),
          Paint()..color = p.color.withValues(alpha: 1 - f),
        );
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t;
}

/// Rebondit quand [value] change (compteur du panier).
class MmBounce extends StatefulWidget {
  const MmBounce({super.key, required this.value, required this.child});

  final Object? value;
  final Widget child;

  @override
  State<MmBounce> createState() => _MmBounceState();
}

class _MmBounceState extends State<MmBounce> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 450), value: 1);

  @override
  void didUpdateWidget(MmBounce old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && !MediaQuery.disableAnimationsOf(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) {
      final t = _c.value;
      // Grossit vite, puis revient avec un léger rebond.
      final s = t < .3 ? 1 + .35 * (t / .3) : 1 + .35 * (1 - Curves.elasticOut.transform((t - .3) / .7));
      final turn = t < 1 ? math.sin(t * math.pi * 3) * .12 * (1 - t) : 0.0;
      return Transform.rotate(
        angle: turn,
        child: Transform.scale(scale: s, child: child),
      );
    },
    child: widget.child,
  );
}

/// Fait voler [child] de [from] à [to] (photo de l'article vers le panier), au-dessus de l'écran.
Future<void> mmFlyTo(BuildContext context, {required GlobalKey from, required GlobalKey to, required Widget child}) {
  final overlay = Overlay.maybeOf(context);
  final a = from.currentContext?.findRenderObject() as RenderBox?;
  final b = to.currentContext?.findRenderObject() as RenderBox?;
  if (overlay == null || a == null || b == null || !a.attached || !b.attached) return Future.value();
  final start = a.localToGlobal(a.size.center(Offset.zero));
  final end = b.localToGlobal(b.size.center(Offset.zero));
  // Panier sorti de l'écran (page défilée) : pas de vol.
  if (end.dy < 0 || start.dy < 0) return Future.value();
  final done = Completer<void>();
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Fly(
      start: start,
      end: end,
      onDone: () {
        entry.remove();
        if (!done.isCompleted) done.complete();
      },
      child: child,
    ),
  );
  overlay.insert(entry);
  return done.future;
}

class _Fly extends StatefulWidget {
  const _Fly({required this.start, required this.end, required this.onDone, required this.child});

  final Offset start;
  final Offset end;
  final VoidCallback onDone;
  final Widget child;

  @override
  State<_Fly> createState() => _FlyState();
}

class _FlyState extends State<_Fly> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 560))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    })
    ..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) {
      final t = Curves.easeInOutCubic.transform(_c.value);
      final mid = Offset((widget.start.dx + widget.end.dx) / 2, math.min(widget.start.dy, widget.end.dy) - 80);
      // Courbe de Bézier quadratique : départ → sommet → panier.
      final p = widget.start * ((1 - t) * (1 - t)) + mid * (2 * (1 - t) * t) + widget.end * (t * t);
      final scale = 1 - .8 * t;
      return Positioned(
        left: p.dx - 32,
        top: p.dy - 32,
        child: IgnorePointer(
          child: Opacity(
            opacity: 1 - .5 * t,
            child: Transform.scale(scale: scale, child: child),
          ),
        ),
      );
    },
    child: SizedBox.square(dimension: 64, child: widget.child),
  );
}

/// Étincelles autour d'un cœur qui vient d'être aimé ; [trigger] change à chaque nouveau « j'aime ».
class MmLikeBurst extends StatefulWidget {
  const MmLikeBurst({super.key, required this.trigger, required this.child});

  final int trigger;
  final Widget child;

  @override
  State<MmLikeBurst> createState() => _MmLikeBurstState();
}

class _MmLikeBurstState extends State<MmLikeBurst> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));

  @override
  void didUpdateWidget(MmLikeBurst old) {
    super.didUpdateWidget(old);
    if (old.trigger != widget.trigger && !MediaQuery.disableAnimationsOf(context)) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (_, child) {
      final t = _c.value;
      final beat = t == 0 || t == 1 ? 1.0 : .6 + .4 * Curves.elasticOut.transform(t);
      return CustomPaint(
        foregroundPainter: _SparkPainter(t == 1 ? 0 : t),
        child: Transform.scale(scale: beat, child: child),
      );
    },
    child: widget.child,
  );
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0) return;
    final c = size.center(Offset.zero);
    final e = Curves.easeOutCubic.transform(t);
    for (var i = 0; i < 8; i++) {
      final a = i / 8 * math.pi * 2;
      final d = size.width * .25 + size.width * .45 * e;
      canvas.drawCircle(
        c + Offset(math.cos(a) * d, math.sin(a) * d),
        3.5 * (1 - t) + 1,
        Paint()..color = (i.isOdd ? MmColors.primary : const Color(0xFFFBBF24)).withValues(alpha: 1 - t),
      );
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.t != t;
}

/// Transition « Agrandissement » (choix du 17/12/2026) : la fiche article s'ouvre depuis la carte touchée et s'y
/// referme au retour. La carte note sa place avec [MmOpenFrom.capture] juste avant d'ouvrir la fiche.
abstract final class MmOpenFrom {
  static Rect? _rect;

  /// Note la place à l'écran de la carte qui contient [context].
  static void capture(BuildContext context) {
    final box = context.findRenderObject();
    _rect = box is RenderBox && box.hasSize && box.attached ? box.localToGlobal(Offset.zero) & box.size : null;
  }

  /// Rend la place notée (une seule fois).
  static Rect? take() {
    final r = _rect;
    _rect = null;
    return r;
  }
}

/// Page qui s'agrandit depuis [from] (sinon fondu) ; respecte le réglage « Animations ».
class MmExpandPage<T> extends Page<T> {
  const MmExpandPage({super.key, super.name, super.arguments, required this.child, this.from, this.animate = true});

  final Widget child;
  final Rect? from;
  final bool animate;

  @override
  Route<T> createRoute(BuildContext context) => PageRouteBuilder<T>(
    settings: this,
    transitionDuration: Duration(milliseconds: animate ? 350 : 200),
    reverseTransitionDuration: Duration(milliseconds: animate ? 300 : 150),
    pageBuilder: (_, _, _) => child,
    transitionsBuilder: (context, a, _, page) {
      final f = from;
      if (!animate || f == null || MediaQuery.disableAnimationsOf(context)) {
        return FadeTransition(opacity: a, child: page);
      }
      final curved = CurvedAnimation(parent: a, curve: Curves.easeInOutCubic, reverseCurve: Curves.easeInOutCubic);
      return AnimatedBuilder(
        animation: curved,
        builder: (context, child) {
          final size = MediaQuery.sizeOf(context);
          final t = curved.value;
          final r = Rect.lerp(f, Offset.zero & size, t)!;
          return ClipRRect(
            clipper: _RectClipper(r, 12 * (1 - t)),
            child: Opacity(opacity: (.4 + .6 * t).clamp(0.0, 1.0), child: child),
          );
        },
        child: page,
      );
    },
  );
}

class _RectClipper extends CustomClipper<RRect> {
  _RectClipper(this.rect, this.radius);

  final Rect rect;
  final double radius;

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(rect, Radius.circular(radius));

  @override
  bool shouldReclip(_RectClipper old) => old.rect != rect || old.radius != radius;
}
