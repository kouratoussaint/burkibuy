import 'dart:ui' show FontVariation, FontWeight;

/// Police proposée dans l'éditeur (M13, validée le 14/12/2026).
///
/// [family] est le nom enregistré dans le document de création (`font_family`) et
/// déclaré dans `pubspec.yaml` ; les mêmes fichiers serviront au rendu de production
/// TypeScript (ADR-009). Une police variable reçoit la graisse par son axe `wght`.
class EditorFont {
  const EditorFont({required this.family, required this.style, required this.weights, this.variable = false});

  final String family;

  /// Style affiché au client (« Condensée impact », « Manuscrite fluide »…).
  final String style;

  /// Graisses disponibles ; l'éditeur ne propose que celles-ci.
  final List<int> weights;
  final bool variable;

  /// Graisse disponible la plus proche de [weight].
  int closestWeight(int weight) => weights.reduce((a, b) => (a - weight).abs() <= (b - weight).abs() ? a : b);

  FontWeight fontWeight(int weight) =>
      FontWeight.values.firstWhere((w) => w.value == closestWeight(weight), orElse: () => FontWeight.w400);

  List<FontVariation>? variations(int weight) =>
      variable ? [FontVariation('wght', closestWeight(weight).toDouble())] : null;
}

/// Liste M13 (ordre de la proposition validée). Paramètre : ajouter une police = son
/// fichier et sa licence dans `assets/fonts`, sa déclaration dans `pubspec.yaml`, une ligne ici.
const editorFonts = <EditorFont>[
  EditorFont(family: 'Poppins', style: 'Moderne', weights: [400, 600, 700, 800]),
  EditorFont(family: 'Montserrat', style: 'Moderne lisible', weights: [400, 700, 800], variable: true),
  EditorFont(family: 'Anton', style: 'Condensée impact', weights: [400]),
  EditorFont(family: 'Bebas Neue', style: 'Condensée titre', weights: [400]),
  EditorFont(family: 'Oswald', style: 'Condensée classique', weights: [400, 700], variable: true),
  EditorFont(family: 'Archivo Black', style: 'Épaisse', weights: [400]),
  EditorFont(family: 'Playfair Display', style: 'Élégante', weights: [400, 700], variable: true),
  EditorFont(family: 'Dancing Script', style: 'Manuscrite fluide', weights: [400, 700], variable: true),
  EditorFont(family: 'Pacifico', style: 'Rétro', weights: [400]),
  EditorFont(family: 'Lobster', style: 'Rétro gras', weights: [400]),
  EditorFont(family: 'Caveat', style: 'Écriture main', weights: [400, 700], variable: true),
  EditorFont(family: 'Bangers', style: 'Bande dessinée', weights: [400]),
  EditorFont(family: 'Black Ops One', style: 'Militaire / pochoir', weights: [400]),
];

/// Police d'un document (une police retirée de la liste reste lisible : repli sur Poppins).
EditorFont editorFont(String family) =>
    editorFonts.firstWhere((f) => f.family == family, orElse: () => editorFonts.first);

const weightLabels = {400: 'Normal', 600: 'Demi-gras', 700: 'Gras', 800: 'Extra-gras'};
