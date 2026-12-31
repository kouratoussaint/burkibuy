import 'package:material_ui/material_ui.dart';

import '../../../../design_system/tokens.g.dart';

/// Dessins du démarrage et du guide (maquettes DG-1 à DG-3) : l'étal, son auvent, ses articles.
const stallDark = Color(0xFF14361A);
const guideArt = 'assets/guide';

/// Auvent vert et blanc ; [rail] : barre sombre au-dessus, sous l'heure du téléphone.
class StallAwning extends StatelessWidget {
  const StallAwning({super.key, required this.height, this.rail = 0});

  final double height;
  final double rail;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(double.infinity, rail + height), painter: _AwningPainter(rail));
}

class _AwningPainter extends CustomPainter {
  const _AwningPainter(this.rail);

  final double rail;

  @override
  void paint(Canvas canvas, Size size) {
    const n = 6;
    final w = size.width / n;
    final drop = w / 2;
    final flat = size.height - drop;
    for (var i = 0; i < n; i++) {
      final green = i.isEven;
      final x = i * w;
      final edge = Path()
        ..moveTo(x, flat)
        ..arcToPoint(Offset(x + w, flat), radius: Radius.elliptical(w / 2, drop - 2), clockwise: false);
      final cloth = Path()
        ..moveTo(x, 0)
        ..lineTo(x, flat)
        ..arcToPoint(Offset(x + w, flat), radius: Radius.elliptical(w / 2, drop - 2), clockwise: false)
        ..lineTo(x + w, 0)
        ..close();
      canvas
        ..drawPath(cloth, Paint()..color = green ? MmColors.primary : Colors.white)
        ..drawPath(
          edge,
          Paint()
            ..color = green ? stallDark : const Color(0xFFD7DFD8)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
    }
    if (rail > 0) canvas.drawRect(Rect.fromLTWH(0, 0, size.width, rail), Paint()..color = stallDark);
  }

  @override
  bool shouldRepaint(_AwningPainter old) => old.rail != rail;
}

/// Comptoir en bois, avec cinq articles posés dessus.
class StallCounter extends StatelessWidget {
  const StallCounter({super.key, required this.height});

  final double height;

  static const _goods = ['riz', 'robe', 'karite', 'telephone', 'bouilloire'];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final item = (box.maxWidth / 4.2).clamp(60.0, 130.0);
      return SizedBox(
        height: height + item * .9,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: height,
              child: const CustomPaint(painter: _WoodPainter()),
            ),
            for (final (i, g) in _goods.indexed)
              Positioned(
                left: box.maxWidth * (i + .5) / _goods.length - item / 2,
                bottom: height - item * .07,
                width: item,
                height: item * .96,
                child: Image.asset('$guideArt/$g.webp', fit: BoxFit.contain, excludeFromSemantics: true),
              ),
          ],
        ),
      );
    },
  );
}

class _WoodPainter extends CustomPainter {
  const _WoodPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..drawRect(Offset.zero & size, Paint()..color = const Color(0xFF92400E))
      ..drawRect(Rect.fromLTWH(0, 0, size.width, 16), Paint()..color = const Color(0xFFB45309));
    for (var i = 0; i < 4; i++) {
      canvas.drawRect(
        Rect.fromLTWH(size.width * i / 4, 16, 3, size.height - 16),
        Paint()..color = const Color(0xFF7C2D12),
      );
    }
  }

  @override
  bool shouldRepaint(_WoodPainter old) => false;
}
