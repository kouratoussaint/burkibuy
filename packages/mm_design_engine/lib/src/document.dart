import 'geometry.dart';

/// Version du format courant (packages/creation_schema/creation-document.schema.json).
const currentSchemaVersion = 1;

enum ElementType { text, image, shape }

enum TextAlign { left, center, right }

enum ShapeKind { rectangle, ellipse, triangle }

/// Élément d'une zone. Immuable : toute modification produit une nouvelle instance,
/// ce qui rend l'historique annuler/rétablir simple et sûr.
sealed class DesignElement {
  const DesignElement({
    required this.id,
    required this.box,
    this.name,
    this.visible = true,
    this.locked = false,
    this.editable = true,
  });

  final String id;
  final String? name;
  final Box box;
  final bool visible;

  /// Verrouillé par le client (ni déplacé, ni modifié).
  final bool locked;

  /// Faux pour un élément figé par un modèle prédéfini.
  final bool editable;

  ElementType get type;

  /// Vrai si l'utilisateur peut le manipuler.
  bool get canEdit => editable && !locked;

  DesignElement copyWithBase({String? id, String? name, Box? box, bool? visible, bool? locked, bool? editable});

  Map<String, dynamic> _baseJson() => {
    'id': id,
    'type': type.name,
    if (name != null) 'name': name,
    'box': box.toJson(),
    'visible': visible,
    'locked': locked,
    'editable': editable,
  };

  Map<String, dynamic> toJson();

  static DesignElement fromJson(Map<String, dynamic> j) {
    final id = j['id'] as String;
    final box = Box.fromJson(j['box'] as Map<String, dynamic>);
    final name = j['name'] as String?;
    final visible = j['visible'] as bool;
    final locked = j['locked'] as bool;
    final editable = j['editable'] as bool;
    return switch (j['type']) {
      'text' => TextElement(
        id: id,
        name: name,
        box: box,
        visible: visible,
        locked: locked,
        editable: editable,
        text: j['text'] as String,
        fontFamily: j['font_family'] as String,
        fontWeight: (j['font_weight'] as num).toInt(),
        fontSizeMm: (j['font_size_mm'] as num).toDouble(),
        align: TextAlign.values.byName(j['align'] as String),
        color: j['color'] as String,
        lineHeight: (j['line_height'] as num).toDouble(),
      ),
      'image' => ImageElement(
        id: id,
        name: name,
        box: box,
        visible: visible,
        locked: locked,
        editable: editable,
        assetId: j['asset_id'] as String,
        crop: CropRect.fromJson(j['crop'] as Map<String, dynamic>),
      ),
      'shape' => ShapeElement(
        id: id,
        name: name,
        box: box,
        visible: visible,
        locked: locked,
        editable: editable,
        shape: ShapeKind.values.byName(j['shape'] as String),
        fill: j['fill'] as String?,
        stroke: j['stroke'] as String?,
        strokeWidthMm: (j['stroke_width_mm'] as num).toDouble(),
      ),
      final other => throw FormatException('Type d\'élément inconnu : $other'),
    };
  }
}

class TextElement extends DesignElement {
  const TextElement({
    required super.id,
    required super.box,
    required this.text,
    required this.fontFamily,
    this.fontWeight = 400,
    required this.fontSizeMm,
    this.align = TextAlign.center,
    this.color = '#111827',
    this.lineHeight = 1.2,
    super.name,
    super.visible,
    super.locked,
    super.editable,
  });

  final String text;
  final String fontFamily;
  final int fontWeight;

  /// Taille maximale en mm ; le rendu réduit le texte pour qu'il tienne dans sa boîte.
  final double fontSizeMm;
  final TextAlign align;
  final String color;
  final double lineHeight;

  @override
  ElementType get type => ElementType.text;

  TextElement copyWith({
    String? text,
    String? fontFamily,
    int? fontWeight,
    double? fontSizeMm,
    TextAlign? align,
    String? color,
    double? lineHeight,
  }) => TextElement(
    id: id,
    name: name,
    box: box,
    visible: visible,
    locked: locked,
    editable: editable,
    text: text ?? this.text,
    fontFamily: fontFamily ?? this.fontFamily,
    fontWeight: fontWeight ?? this.fontWeight,
    fontSizeMm: fontSizeMm ?? this.fontSizeMm,
    align: align ?? this.align,
    color: color ?? this.color,
    lineHeight: lineHeight ?? this.lineHeight,
  );

  @override
  TextElement copyWithBase({String? id, String? name, Box? box, bool? visible, bool? locked, bool? editable}) =>
      TextElement(
        id: id ?? this.id,
        name: name ?? this.name,
        box: box ?? this.box,
        visible: visible ?? this.visible,
        locked: locked ?? this.locked,
        editable: editable ?? this.editable,
        text: text,
        fontFamily: fontFamily,
        fontWeight: fontWeight,
        fontSizeMm: fontSizeMm,
        align: align,
        color: color,
        lineHeight: lineHeight,
      );

  @override
  Map<String, dynamic> toJson() => {
    ..._baseJson(),
    'text': text,
    'font_family': fontFamily,
    'font_weight': fontWeight,
    'font_size_mm': fontSizeMm,
    'align': align.name,
    'color': color,
    'line_height': lineHeight,
  };
}

/// Recadrage normalisé de l'image source.
class CropRect {
  const CropRect({this.x = 0, this.y = 0, this.w = 1, this.h = 1});

  factory CropRect.fromJson(Map<String, dynamic> j) => CropRect(
    x: (j['x'] as num).toDouble(),
    y: (j['y'] as num).toDouble(),
    w: (j['w'] as num).toDouble(),
    h: (j['h'] as num).toDouble(),
  );

  final double x;
  final double y;
  final double w;
  final double h;

  Map<String, dynamic> toJson() => {'x': x, 'y': y, 'w': w, 'h': h};
}

class ImageElement extends DesignElement {
  const ImageElement({
    required super.id,
    required super.box,
    required this.assetId,
    this.crop = const CropRect(),
    super.name,
    super.visible,
    super.locked,
    super.editable,
  });

  /// Original importé conservé séparément (Lot 07 §4).
  final String assetId;
  final CropRect crop;

  @override
  ElementType get type => ElementType.image;

  ImageElement copyWith({String? assetId, CropRect? crop}) => ImageElement(
    id: id,
    name: name,
    box: box,
    visible: visible,
    locked: locked,
    editable: editable,
    assetId: assetId ?? this.assetId,
    crop: crop ?? this.crop,
  );

  @override
  ImageElement copyWithBase({String? id, String? name, Box? box, bool? visible, bool? locked, bool? editable}) =>
      ImageElement(
        id: id ?? this.id,
        name: name ?? this.name,
        box: box ?? this.box,
        visible: visible ?? this.visible,
        locked: locked ?? this.locked,
        editable: editable ?? this.editable,
        assetId: assetId,
        crop: crop,
      );

  @override
  Map<String, dynamic> toJson() => {..._baseJson(), 'asset_id': assetId, 'crop': crop.toJson()};
}

class ShapeElement extends DesignElement {
  const ShapeElement({
    required super.id,
    required super.box,
    this.shape = ShapeKind.rectangle,
    this.fill = '#FF7A00',
    this.stroke,
    this.strokeWidthMm = 0,
    super.name,
    super.visible,
    super.locked,
    super.editable,
  });

  final ShapeKind shape;
  final String? fill;
  final String? stroke;
  final double strokeWidthMm;

  @override
  ElementType get type => ElementType.shape;

  ShapeElement copyWith({
    ShapeKind? shape,
    String? Function()? fill,
    String? Function()? stroke,
    double? strokeWidthMm,
  }) => ShapeElement(
    id: id,
    name: name,
    box: box,
    visible: visible,
    locked: locked,
    editable: editable,
    shape: shape ?? this.shape,
    fill: fill != null ? fill() : this.fill,
    stroke: stroke != null ? stroke() : this.stroke,
    strokeWidthMm: strokeWidthMm ?? this.strokeWidthMm,
  );

  @override
  ShapeElement copyWithBase({String? id, String? name, Box? box, bool? visible, bool? locked, bool? editable}) =>
      ShapeElement(
        id: id ?? this.id,
        name: name ?? this.name,
        box: box ?? this.box,
        visible: visible ?? this.visible,
        locked: locked ?? this.locked,
        editable: editable ?? this.editable,
        shape: shape,
        fill: fill,
        stroke: stroke,
        strokeWidthMm: strokeWidthMm,
      );

  @override
  Map<String, dynamic> toJson() => {
    ..._baseJson(),
    'shape': shape.name,
    'fill': fill,
    'stroke': stroke,
    'stroke_width_mm': strokeWidthMm,
  };
}

/// Zone de personnalisation et ses éléments (l'ordre de la liste = ordre des calques).
class ZoneDesign {
  const ZoneDesign({
    required this.zoneId,
    required this.zoneCode,
    required this.widthMm,
    required this.heightMm,
    this.safeMarginMm = 0,
    this.elements = const [],
  });

  factory ZoneDesign.fromJson(Map<String, dynamic> j) => ZoneDesign(
    zoneId: j['zone_id'] as String,
    zoneCode: j['zone_code'] as String,
    widthMm: (j['width_mm'] as num).toDouble(),
    heightMm: (j['height_mm'] as num).toDouble(),
    safeMarginMm: (j['safe_margin_mm'] as num).toDouble(),
    elements: (j['elements'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(DesignElement.fromJson)
        .toList(growable: false),
  );

  final String zoneId;
  final String zoneCode;
  final double widthMm;
  final double heightMm;
  final double safeMarginMm;
  final List<DesignElement> elements;

  ZoneFrame get frame => ZoneFrame(widthMm, heightMm, safeMarginMm: safeMarginMm);

  ZoneDesign withElements(List<DesignElement> elements) => ZoneDesign(
    zoneId: zoneId,
    zoneCode: zoneCode,
    widthMm: widthMm,
    heightMm: heightMm,
    safeMarginMm: safeMarginMm,
    elements: List.unmodifiable(elements),
  );

  Map<String, dynamic> toJson() => {
    'zone_id': zoneId,
    'zone_code': zoneCode,
    'width_mm': widthMm,
    'height_mm': heightMm,
    'safe_margin_mm': safeMarginMm,
    'elements': [for (final e in elements) e.toJson()],
  };
}

/// Document de création (ADR-003). Immuable.
class CreationDocument {
  const CreationDocument({
    required this.productId,
    required this.variantId,
    required this.zones,
    this.templateVersionId,
    this.schemaVersion = currentSchemaVersion,
  });

  /// Lecture d'un document déjà migré à la version courante (voir [migrateDocument]).
  factory CreationDocument.fromJson(Map<String, dynamic> j) {
    final version = j['schema_version'];
    if (version != currentSchemaVersion) {
      throw FormatException('Version de document $version : migration nécessaire avant lecture.');
    }
    return CreationDocument(
      productId: j['product_id'] as String,
      variantId: j['variant_id'] as String,
      templateVersionId: j['template_version_id'] as String?,
      zones: (j['zones'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map(ZoneDesign.fromJson)
          .toList(growable: false),
    );
  }

  final int schemaVersion;
  final String productId;
  final String variantId;
  final String? templateVersionId;
  final List<ZoneDesign> zones;

  ZoneDesign? zone(String zoneId) => zones.where((z) => z.zoneId == zoneId).firstOrNull;

  CreationDocument withZone(ZoneDesign zone) => CreationDocument(
    productId: productId,
    variantId: variantId,
    templateVersionId: templateVersionId,
    zones: List.unmodifiable([for (final z in zones) z.zoneId == zone.zoneId ? zone : z]),
  );

  Map<String, dynamic> toJson() => {
    'schema_version': schemaVersion,
    'product_id': productId,
    'variant_id': variantId,
    'template_version_id': templateVersionId,
    'zones': [for (final z in zones) z.toJson()],
  };
}
