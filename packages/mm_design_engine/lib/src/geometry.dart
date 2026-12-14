import 'dart:math' as math;

/// Point ou vecteur 2D.
class Vec {
  const Vec(this.x, this.y);
  final double x;
  final double y;

  Vec operator +(Vec o) => Vec(x + o.x, y + o.y);
  Vec operator -(Vec o) => Vec(x - o.x, y - o.y);

  @override
  String toString() => 'Vec(${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)})';
}

/// Rectangle aligné sur les axes (min/max).
class Rect {
  const Rect(this.left, this.top, this.right, this.bottom);

  factory Rect.around(Iterable<Vec> points) {
    var l = double.infinity, t = double.infinity, r = -double.infinity, b = -double.infinity;
    for (final p in points) {
      l = math.min(l, p.x);
      t = math.min(t, p.y);
      r = math.max(r, p.x);
      b = math.max(b, p.y);
    }
    return Rect(l, t, r, b);
  }

  final double left;
  final double top;
  final double right;
  final double bottom;

  double get width => right - left;
  double get height => bottom - top;

  Rect union(Rect o) =>
      Rect(math.min(left, o.left), math.min(top, o.top), math.max(right, o.right), math.max(bottom, o.bottom));

  /// Vrai si ce rectangle est entièrement dans [other] (tolérance d'arrondi [eps]).
  bool within(Rect other, {double eps = 1e-6}) =>
      left >= other.left - eps && top >= other.top - eps && right <= other.right + eps && bottom <= other.bottom + eps;

  /// Vrai si les deux rectangles se recouvrent au moins en partie.
  bool overlaps(Rect other) => left < other.right && right > other.left && top < other.bottom && bottom > other.top;

  @override
  String toString() =>
      'Rect(${left.toStringAsFixed(2)}, ${top.toStringAsFixed(2)}, '
      '${right.toStringAsFixed(2)}, ${bottom.toStringAsFixed(2)})';
}

/// Boîte d'un élément en coordonnées normalisées de sa zone (ADR-003) :
/// centre (x, y), largeur w et hauteur h rapportées à la largeur et à la hauteur
/// de la zone, rotation en degrés dans le sens horaire autour du centre.
class Box {
  const Box({required this.x, required this.y, required this.w, required this.h, this.rotation = 0});

  factory Box.fromJson(Map<String, dynamic> j) => Box(
    x: (j['x'] as num).toDouble(),
    y: (j['y'] as num).toDouble(),
    w: (j['w'] as num).toDouble(),
    h: (j['h'] as num).toDouble(),
    rotation: (j['rotation'] as num).toDouble(),
  );

  final double x;
  final double y;
  final double w;
  final double h;
  final double rotation;

  Box copyWith({double? x, double? y, double? w, double? h, double? rotation}) =>
      Box(x: x ?? this.x, y: y ?? this.y, w: w ?? this.w, h: h ?? this.h, rotation: rotation ?? this.rotation);

  Map<String, dynamic> toJson() => {'x': _r(x), 'y': _r(y), 'w': _r(w), 'h': _r(h), 'rotation': _r(rotation)};

  @override
  bool operator ==(Object other) =>
      other is Box && other.x == x && other.y == y && other.w == w && other.h == h && other.rotation == rotation;

  @override
  int get hashCode => Object.hash(x, y, w, h, rotation);

  @override
  String toString() => 'Box(x: $x, y: $y, w: $w, h: $h, rotation: $rotation)';
}

/// Arrondi de stockage : 6 décimales en normalisé (0,0003 mm sur une zone de 500 mm).
double _r(double v) => (v * 1e6).roundToDouble() / 1e6;

/// Dimensions physiques d'une zone (mm) et conversions normalisé ↔ millimètres.
///
/// Les axes x et y sont convertis chacun par la dimension correspondante de la zone :
/// un élément de w = 0,5 sur une zone de 280 mm mesure exactement 140 mm. Les
/// proportions réelles sont donc celles calculées en millimètres (jamais en normalisé),
/// ce qui évite toute déformation quand la zone n'est pas carrée (Lot 07 §3).
class ZoneFrame {
  const ZoneFrame(this.widthMm, this.heightMm, {this.safeMarginMm = 0});

  final double widthMm;
  final double heightMm;
  final double safeMarginMm;

  Rect get boundsMm => Rect(0, 0, widthMm, heightMm);

  Rect get safeAreaMm => Rect(safeMarginMm, safeMarginMm, widthMm - safeMarginMm, heightMm - safeMarginMm);

  double toMmX(double nx) => nx * widthMm;
  double toMmY(double ny) => ny * heightMm;
  double fromMmX(double mm) => mm / widthMm;
  double fromMmY(double mm) => mm / heightMm;

  /// Taille physique de la boîte (avant rotation).
  ({double width, double height}) sizeMm(Box b) => (width: b.w * widthMm, height: b.h * heightMm);

  /// Quatre coins de la boîte tournée, en mm (sens horaire depuis le coin haut-gauche).
  List<Vec> cornersMm(Box b) {
    final c = Vec(toMmX(b.x), toMmY(b.y));
    final s = sizeMm(b);
    final hw = s.width / 2, hh = s.height / 2;
    final a = b.rotation * math.pi / 180;
    final cos = math.cos(a), sin = math.sin(a);
    Vec rot(double dx, double dy) => Vec(c.x + dx * cos - dy * sin, c.y + dx * sin + dy * cos);
    return [rot(-hw, -hh), rot(hw, -hh), rot(hw, hh), rot(-hw, hh)];
  }

  /// Rectangle englobant de la boîte tournée, en mm.
  Rect boundsOfMm(Box b) => Rect.around(cornersMm(b));

  /// Boîte normalisée à partir d'une taille et d'un centre en mm.
  Box boxFromMm({
    required double centerXMm,
    required double centerYMm,
    required double widthMm,
    required double heightMm,
    double rotation = 0,
  }) =>
      Box(x: fromMmX(centerXMm), y: fromMmY(centerYMm), w: fromMmX(widthMm), h: fromMmY(heightMm), rotation: rotation);

  /// Boîte centrée qui tient dans la zone sûre en gardant les proportions physiques
  /// [aspect] = largeur / hauteur (ex. une image importée), occupant au plus [fill] de la zone.
  Box fitAspect(double aspect, {double fill = 0.8}) {
    final area = safeAreaMm;
    final maxW = area.width * fill, maxH = area.height * fill;
    var w = maxW, h = maxW / aspect;
    if (h > maxH) {
      h = maxH;
      w = maxH * aspect;
    }
    return boxFromMm(centerXMm: widthMm / 2, centerYMm: heightMm / 2, widthMm: w, heightMm: h);
  }
}

/// Angle ramené dans ]-180, 180].
double normalizeAngle(double degrees) {
  var a = degrees % 360;
  if (a > 180) a -= 360;
  if (a <= -180) a += 360;
  return a;
}
