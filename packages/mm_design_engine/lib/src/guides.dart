import 'geometry.dart';

/// Repères de l'éditeur (Lot 07 §4 « guides ») : axes centraux de la zone et bords de la
/// zone sûre (marge de sécurité).
enum Guide { centerVertical, centerHorizontal, safeLeft, safeRight, safeTop, safeBottom }

/// Résultat d'une aimantation : boîte éventuellement recalée et repères atteints (à afficher).
typedef SnapResult = ({Box box, Set<Guide> guides});

/// Aimante une boîte déplacée sur les repères les plus proches, à [toleranceMm] près :
/// centre de l'élément sur les axes centraux de la zone, bords de son rectangle englobant
/// (rotation comprise) sur les bords de la zone sûre. Un seul repère par axe, le plus proche.
SnapResult snapBox(Box box, ZoneFrame frame, {double toleranceMm = 2}) {
  final b = frame.boundsOfMm(box);
  final safe = frame.safeAreaMm;
  final cx = (b.left + b.right) / 2, cy = (b.top + b.bottom) / 2;

  ({Guide guide, double delta})? best(List<({Guide guide, double delta})> candidates) {
    ({Guide guide, double delta})? found;
    for (final c in candidates) {
      if (c.delta.abs() <= toleranceMm && (found == null || c.delta.abs() < found.delta.abs())) found = c;
    }
    return found;
  }

  final x = best([
    (guide: Guide.centerVertical, delta: frame.widthMm / 2 - cx),
    if (frame.safeMarginMm > 0) ...[
      (guide: Guide.safeLeft, delta: safe.left - b.left),
      (guide: Guide.safeRight, delta: safe.right - b.right),
    ],
  ]);
  final y = best([
    (guide: Guide.centerHorizontal, delta: frame.heightMm / 2 - cy),
    if (frame.safeMarginMm > 0) ...[
      (guide: Guide.safeTop, delta: safe.top - b.top),
      (guide: Guide.safeBottom, delta: safe.bottom - b.bottom),
    ],
  ]);
  return (
    box: box.copyWith(
      x: x == null ? null : box.x + frame.fromMmX(x.delta),
      y: y == null ? null : box.y + frame.fromMmY(y.delta),
    ),
    guides: {?x?.guide, ?y?.guide},
  );
}
