/// Utilitaires du catalogue partagés par l'admin Android et la boutique (lot 3.3).
/// Mêmes règles que l'admin Web (`apps/admin_web/src/features/catalog/helpers.ts`).
library;

import 'product_choices.dart';

export 'product_choices.dart';

enum PublicationStatus {
  draft('Brouillon'),
  published('Publié'),
  archived('Archivé');

  const PublicationStatus(this.label);
  final String label;

  static PublicationStatus parse(String value) => PublicationStatus.values.byName(value);
}

enum MediaKind {
  photo('Photo'),
  faceFront('Face avant'),
  faceBack('Face arrière'),
  faceLeft('Côté gauche'),
  faceRight('Côté droit'),
  model3d('Modèle 3D');

  const MediaKind(this.label);
  final String label;

  /// Valeur stockée en base (`product_media_kind`).
  String get db => switch (this) {
    photo => 'photo',
    faceFront => 'face_front',
    faceBack => 'face_back',
    faceLeft => 'face_left',
    faceRight => 'face_right',
    model3d => 'model_3d',
  };

  static MediaKind parse(String value) => MediaKind.values.firstWhere((k) => k.db == value);
}

const _accents = {
  'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ã': 'a', 'å': 'a', //
  'ç': 'c', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', //
  'î': 'i', 'ï': 'i', 'í': 'i', 'ì': 'i', 'ñ': 'n', //
  'ô': 'o', 'ö': 'o', 'ó': 'o', 'ò': 'o', 'õ': 'o', //
  'ù': 'u', 'û': 'u', 'ü': 'u', 'ú': 'u', 'ÿ': 'y', 'œ': 'oe', 'æ': 'ae',
};

/// Catégories dans l'ordre du site, chacune suivie de ses types ; `depth` sert au retrait dans les listes.
List<({T item, int depth})> treeOrder<T>(
  Iterable<T> list, {
  required String Function(T) id,
  required String? Function(T) parent,
}) {
  final ids = {for (final c in list) id(c)};
  final out = <({T item, int depth})>[];
  void add(String? under, int depth) {
    if (depth > 6) return;
    for (final c in list) {
      final p = ids.contains(parent(c)) ? parent(c) : null;
      if (p != under) continue;
      out.add((item: c, depth: depth));
      add(id(c), depth + 1);
    }
  }

  add(null, 0);
  return out;
}

/// « T-shirt Coton Bio » → « t-shirt-coton-bio ».
String slugify(String input) {
  final lower = input.toLowerCase();
  final buf = StringBuffer();
  for (final ch in lower.split('')) {
    buf.write(_accents[ch] ?? ch);
  }
  final s = buf
      .toString()
      .replaceAll(RegExp("['’]"), '')
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return s.length > 80 ? s.substring(0, 80) : s;
}

/// Proposition de SKU : produit + taille + couleur, en majuscules.
String suggestSku(String productSlug, String? size, String? color) {
  final parts = [
    productSlug,
    size,
    color,
  ].whereType<String>().map((p) => slugify(p).toUpperCase()).where((p) => p.isNotEmpty).join('-');
  return parts.length > 60 ? parts.substring(0, 60) : parts;
}

/// « ff7a00 » → « #FF7A00 » ; null si invalide.
String? normalizeHex(String input) {
  final v = input.trim().replaceFirst('#', '').toUpperCase();
  return RegExp(r'^[0-9A-F]{6}$').hasMatch(v) ? '#$v' : null;
}

// --- Couleurs, tailles, prix par taille et stock d'un article (D73) --------------
/// Couleur proposée ; `from` = ancien nom d'une couleur renommée (ses photos la suivent).
class ColorOption {
  const ColorOption({required this.name, this.hex, this.from, this.photos = 0});

  factory ColorOption.fromJson(Map<String, dynamic> j) => ColorOption(
    name: j['name'] as String,
    hex: j['hex'] as String?,
    from: j['name'] as String,
    photos: (j['photos'] as num? ?? 0).toInt(),
  );

  final String name;
  final String? hex;
  final String? from;
  final int photos;

  Map<String, dynamic> toJson() => {'name': name, 'hex': hex, 'from': from};
}

class ProductOptions {
  const ProductOptions({
    this.colors = const [],
    this.sizes = const [],
    this.sizePrices = const {},
    this.onHand = 0,
    this.reserved = 0,
    this.threshold = 0,
    this.choices = const [],
    this.prices = const [],
    this.features = const [],
  });

  factory ProductOptions.fromJson(Map<String, dynamic> j) {
    final st = j['stock'] as Map<String, dynamic>? ?? const {};
    return ProductOptions(
      colors: [for (final c in (j['colors'] as List? ?? const [])) ColorOption.fromJson(c as Map<String, dynamic>)],
      sizes: [for (final s in (j['sizes'] as List? ?? const [])) s as String],
      sizePrices: {
        for (final e in (j['size_prices'] as Map? ?? const {}).entries) e.key as String: (e.value as num).toInt(),
      },
      onHand: (st['on_hand'] as num? ?? 0).toInt(),
      reserved: (st['reserved'] as num? ?? 0).toInt(),
      threshold: (st['reorder_threshold'] as num? ?? 0).toInt(),
      choices: [for (final c in (j['choices'] as List? ?? const [])) ProductChoice.fromJson(c as Map<String, dynamic>)],
      prices: [for (final c in (j['prices'] as List? ?? const [])) ComboPrice.fromJson(c as Map<String, dynamic>)],
      features: [
        for (final f in (j['features'] as List? ?? const [])) ProductFeature.fromJson(f as Map<String, dynamic>),
      ],
    );
  }

  /// Choix du client, prix par combinaison et caractéristiques (B72).
  final List<ProductChoice> choices;
  final List<ComboPrice> prices;
  final List<ProductFeature> features;

  final List<ColorOption> colors;
  final List<String> sizes;
  final Map<String, int> sizePrices;
  final int onHand;
  final int reserved;
  final int threshold;

  int get available => onHand - reserved;
}

const builderSizes = ['S', 'M', 'L', 'XL', 'XXL', 'XXXL', 'XXXXL'];

/// Valeurs saisies en une fois, séparées par un point-virgule (B98) : sans vide ni doublon, dans l'ordre.
/// « · » et « | » servent aux combinaisons : retirés.
List<String> splitValues(String input) {
  final out = <String>[];
  for (final part in input.split(';')) {
    final v = part.replaceAll(RegExp('[·|]'), '').trim();
    if (v.isNotEmpty && !out.any((o) => o.toLowerCase() == v.toLowerCase())) out.add(v);
  }
  return out;
}
