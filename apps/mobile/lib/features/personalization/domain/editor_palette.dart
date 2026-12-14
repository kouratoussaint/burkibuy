import 'dart:ui' show Color;

/// Couleurs proposées pour les textes et les formes. Simple choix d'interface : le nombre
/// de couleurs réellement imprimables et leur coût dépendent de la technique (sérigraphie…)
/// et seront contrôlés par la tarification et la revue humaine, pas par cette liste.
const editorPalette = <({String hex, String name})>[
  (hex: '#111827', name: 'Noir'),
  (hex: '#FFFFFF', name: 'Blanc'),
  (hex: '#6B7280', name: 'Gris'),
  (hex: '#FF7A00', name: 'Orange'),
  (hex: '#EF4444', name: 'Rouge'),
  (hex: '#991B1B', name: 'Bordeaux'),
  (hex: '#FACC15', name: 'Jaune'),
  (hex: '#10B981', name: 'Vert'),
  (hex: '#166534', name: 'Vert foncé'),
  (hex: '#3B82F6', name: 'Bleu'),
  (hex: '#1E3A8A', name: 'Bleu marine'),
  (hex: '#8B5CF6', name: 'Violet'),
  (hex: '#EC4899', name: 'Rose'),
  (hex: '#92400E', name: 'Marron'),
  (hex: '#E7D3B0', name: 'Beige'),
];

/// « #FF7A00 » → couleur opaque ; valeur invalide → noir.
Color colorFromHex(String hex) {
  final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
  return v == null || hex.length != 7 ? const Color(0xFF111827) : Color(0xFF000000 | v);
}

String colorName(String hex) =>
    editorPalette.where((c) => c.hex.toUpperCase() == hex.toUpperCase()).firstOrNull?.name ?? hex;
