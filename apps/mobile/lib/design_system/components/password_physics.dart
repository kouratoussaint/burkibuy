import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/feedback/feedback.dart';
import '../tokens.g.dart';

/// Pilote le champ mot de passe « physique » (D109, vidéo du 17/12/2026) depuis la page qui le contient.
class PasswordPhysicsController {
  _PasswordPhysicsState? _s;

  /// Mot de passe refusé : la ligne bascule, les points glissent et tombent, le champ se vide (choix du 17/12).
  Future<void> fail() => _s?._fail() ?? Future.value();

  /// Mot de passe accepté : les points se rassemblent en une coche verte. Le texte est gardé ailleurs par l'appelant.
  Future<void> succeed() => _s?._succeed() ?? Future.value();

  /// Retour à l'état normal (par exemple si l'inscription échoue après la coche).
  void reset() => _s?._reset();
}

/// Force d'un mot de passe : nombre de règles respectées (0 à [max]).
typedef PasswordStrength = int Function(String password);

/// Enveloppe un champ mot de passe : ligne de force sous le champ (rouge et courbée si faible, verte et droite si
/// solide) et animations d'échec et de réussite. Sans animations (réglage ou accessibilité) : la ligne reste, les
/// points disparaissent simplement.
class PasswordPhysics extends ConsumerStatefulWidget {
  const PasswordPhysics({
    super.key,
    required this.controller,
    required this.physics,
    required this.strength,
    required this.max,
    required this.child,
    this.textLeft = 52,
  });

  final TextEditingController controller;
  final PasswordPhysicsController physics;
  final PasswordStrength strength;
  final int max;
  final Widget child;

  /// Début du texte dans le champ (icône à gauche comprise).
  final double textLeft;

  @override
  ConsumerState<PasswordPhysics> createState() => _PasswordPhysicsState();
}

class _Dot {
  _Dot(this.x, this.y);

  double x;
  double y;
  double vx = 0;
  double vy = 0;
  double o = 1;
  double delay = 0;
  int state = 0; // 0 chute vers la ligne, 1 glisse, 2 tombe
  double sx = 0;
  double sy = 0;
}

enum _Phase { idle, fail, win, done }

class _PasswordPhysicsState extends ConsumerState<PasswordPhysics> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  _Phase _phase = _Phase.idle;
  List<_Dot> _dots = [];
  double _tilt = 0;
  double _t = 0;
  Duration? _last;
  Size _size = Size.zero;
  double _check = 0; // 0 → 1 : coche
  void Function([FutureOr<void>?])? _complete;

  @override
  void initState() {
    super.initState();
    widget.physics._s = this;
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(PasswordPhysics old) {
    super.didUpdateWidget(old);
    widget.physics._s = this;
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    _ticker.dispose();
    super.dispose();
  }

  void _onText() {
    if (_phase == _Phase.idle && mounted) setState(() {});
  }

  bool get _animate => mmAnimate(context, ref);

  List<_Dot> _dotsFromText() {
    final n = math.min(widget.controller.text.length, 24);
    final y = _size.height / 2;
    return [for (var i = 0; i < n; i++) _Dot(widget.textLeft + 4 + i * 9.0, y)];
  }

  Future<void> _run(_Phase p) {
    final fx = ref.read(feedbackProvider);
    if (p == _Phase.fail) {
      fx.fire(MmSound.err, MmHaptic.error);
    }
    if (!_animate || _size == Size.zero) {
      if (p == _Phase.fail) widget.controller.clear();
      setState(() => _phase = p == _Phase.fail ? _Phase.idle : _Phase.done);
      if (p == _Phase.win) fx.fire(MmSound.ok, MmHaptic.success);
      return Future.value();
    }
    _dots = _dotsFromText();
    for (final (i, d) in _dots.indexed) {
      d.delay = i * .02;
      d.sx = d.x;
      d.sy = d.y;
    }
    widget.controller.clear();
    _phase = p;
    _t = 0;
    _tilt = 0;
    _check = 0;
    _last = null;
    final c = Completer<void>();
    _complete = c.complete;
    _ticker.start();
    return c.future;
  }

  Future<void> _fail() => _run(_Phase.fail);

  Future<void> _succeed() => _run(_Phase.win);

  void _reset() {
    _ticker.stop();
    setState(() {
      _phase = _Phase.idle;
      _dots = [];
      _tilt = 0;
      _check = 0;
    });
  }

  void _finish(_Phase next) {
    _ticker.stop();
    setState(() {
      _phase = next;
      if (next == _Phase.idle) {
        _dots = [];
        _tilt = 0;
      }
    });
    final c = _complete;
    _complete = null;
    c?.call();
  }

  void _tick(Duration elapsed) {
    final dt = _last == null ? 1 / 60 : ((elapsed - _last!).inMicroseconds / 1e6).clamp(0.0, 1 / 20);
    _last = elapsed;
    _t += dt;
    final w = _size.width;
    final base = _size.height - 1.5;
    if (_phase == _Phase.fail) {
      _tilt = math.min(.12, _t * .5);
      final slope = math.tan(_tilt);
      var alive = 0;
      for (final d in _dots) {
        if (_t < d.delay) {
          alive++;
          continue;
        }
        final ly = base + slope * (d.x - 12) - 4.5;
        switch (d.state) {
          case 0:
            d.vy += 900 * dt;
            d.y += d.vy * dt;
            if (d.y >= ly) {
              d.y = ly;
              d.state = 1;
              d.vy = 0;
            }
          case 1:
            d.vx += 1600 * math.sin(_tilt) * dt;
            d.x += d.vx * dt;
            d.y = base + slope * (d.x - 12) - 4.5;
            if (d.x > w - 12) {
              d.state = 2;
              d.vy = d.vx * slope;
            }
          default:
            d.x += d.vx * dt;
            d.vy += 1400 * dt;
            d.y += d.vy * dt;
            d.o = math.max(0, d.o - 2 * dt);
        }
        if (d.o > 0 && d.y < _size.height + 160) alive++;
      }
      setState(() {});
      if (alive == 0 || _t > 2.4) _finish(_Phase.idle);
    } else if (_phase == _Phase.win) {
      final k = math.min(1.0, _t / .45);
      final e = 1 - math.pow(1 - k, 3).toDouble();
      final cx = w / 2;
      for (final (i, d) in _dots.indexed) {
        d.x = d.sx + (cx - d.sx) * e;
        d.y = d.sy - math.sin(e * math.pi) * 10 * (i.isOdd ? 1 : -1);
      }
      if (k >= 1) {
        _dots = [];
        _check = math.min(1, (_t - .45) / .5);
      }
      setState(() {});
      if (_t > 1.0) {
        ref.read(feedbackProvider).fire(MmSound.ok, MmHaptic.success);
        _finish(_Phase.done);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.controller.text;
    final s = widget.strength(text);
    final color = text.isEmpty
        ? null
        : s >= widget.max
        ? MmColors.success
        : s >= widget.max - 1
        ? MmColors.warning
        : MmColors.error;
    return LayoutBuilder(
      builder: (context, c) => Stack(
        clipBehavior: Clip.none,
        children: [
          _Measure(onSize: (sz) => _size = sz, child: widget.child),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                key: const ValueKey('password-physics'),
                painter: _Painter(
                  phase: _phase,
                  dots: _dots,
                  tilt: _tilt,
                  check: _check,
                  color: _phase == _Phase.win || _phase == _Phase.done ? MmColors.success : color,
                  sag: text.isEmpty || s >= widget.max ? 0 : (s >= widget.max - 1 ? 3 : 7),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Measure extends SingleChildRenderObjectWidget {
  const _Measure({required this.onSize, required super.child});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasure(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasure r) => r.onSize = onSize;
}

class _RenderMeasure extends RenderProxyBox {
  _RenderMeasure(this.onSize);

  ValueChanged<Size> onSize;

  @override
  void performLayout() {
    super.performLayout();
    onSize(size);
  }
}

class _Painter extends CustomPainter {
  _Painter({
    required this.phase,
    required this.dots,
    required this.tilt,
    required this.check,
    required this.color,
    required this.sag,
  });

  final _Phase phase;
  final List<_Dot> dots;
  final double tilt;
  final double check;
  final Color? color;
  final double sag;

  @override
  void paint(Canvas canvas, Size size) {
    final base = size.height - 1.5;
    const x0 = 12.0;
    final x1 = size.width - 12;
    if (color != null || phase == _Phase.fail) {
      final dy = math.tan(tilt) * (x1 - x0);
      final path = Path()
        ..moveTo(x0, base)
        ..quadraticBezierTo((x0 + x1) / 2, base + sag + dy / 2, x1, base + dy);
      canvas.drawPath(
        path,
        Paint()
          ..color = color ?? MmColors.error
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );
    }
    for (final d in dots) {
      canvas.drawCircle(
        Offset(d.x, d.y),
        4.2,
        Paint()..color = (phase == _Phase.win ? MmColors.success : MmColors.ink).withValues(alpha: d.o),
      );
    }
    if (check > 0 || phase == _Phase.done) {
      final k = phase == _Phase.done ? 1.0 : check;
      final c = Offset(size.width / 2, size.height / 2);
      final double r = 4 + 9 * math.min(1.0, k * 2);
      canvas.drawCircle(
        c,
        12 + k * 22,
        Paint()
          ..color = MmColors.success.withValues(alpha: (1 - k).clamp(0.0, 1.0))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      canvas.drawCircle(c, r, Paint()..color = MmColors.success);
      final p = math.max(0, k * 2 - 1).toDouble();
      if (p > 0) {
        final path = Path()
          ..moveTo(c.dx - 5, c.dy)
          ..lineTo(c.dx - 1.5, c.dy + 3.5)
          ..lineTo(c.dx + 5, c.dy - 3.5);
        final metric = path.computeMetrics().first;
        canvas.drawPath(
          metric.extractPath(0, metric.length * p),
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Painter old) => true;
}
