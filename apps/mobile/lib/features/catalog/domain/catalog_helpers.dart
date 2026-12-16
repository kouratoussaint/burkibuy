/// Utilitaires du catalogue partagés par l'admin Android et la boutique (lot 3.3).
/// Mêmes règles que l'admin Web (`apps/admin_web/src/features/catalog/helpers.ts`).
library;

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

// --- Tailles, couleurs et stock à la création (D72) ----------------------------
typedef BuilderColor = ({String name, String hex});

/// Variante à créer : taille et couleur facultatives, quantité initiale en stock.
typedef VariantDraft = ({String? size, String? colorName, String? colorHex, int quantity});

Map<String, dynamic> variantDraftJson(VariantDraft d) => {
  'size': d.size,
  'color_name': d.colorName,
  'color_hex': d.colorHex,
  'quantity': d.quantity,
};

/// Clé d'une case de la grille des quantités (taille × couleur).
String comboKey(String? size, String? color) => '${size ?? ''}|${(color ?? '').trim().toLowerCase()}';

/// Couleurs nommées, sans doublon (le nom fait foi, casse ignorée).
List<BuilderColor> cleanColors(List<BuilderColor> colors) {
  final seen = <String>{};
  return [
    for (final c in colors)
      if (c.name.trim().isNotEmpty && seen.add(c.name.trim().toLowerCase())) (name: c.name.trim(), hex: c.hex),
  ];
}

/// Une variante par combinaison taille × couleur ; sans taille : une par couleur ; sans couleur : une par taille ;
/// ni l'un ni l'autre : une variante unique. Mêmes règles que la console Web (helpers.ts).
List<VariantDraft> builderVariants(List<String> sizes, List<BuilderColor> colors, Map<String, int> quantities) {
  final ss = sizes.isEmpty ? <String?>[null] : <String?>[...sizes];
  final named = cleanColors(colors);
  final cs = named.isEmpty ? <BuilderColor?>[null] : <BuilderColor?>[...named];
  return [
    for (final c in cs)
      for (final s in ss)
        (
          size: s,
          colorName: c?.name,
          colorHex: c == null ? null : normalizeHex(c.hex),
          quantity: (quantities[comboKey(s, c?.name)] ?? 0).clamp(0, 100000),
        ),
  ];
}
