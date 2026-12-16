// GÉNÉRÉ par scripts/generate-tokens.mjs depuis packages/design_tokens/tokens.json — ne pas modifier.
// ignore_for_file: public_member_api_docs

import 'package:flutter/widgets.dart';

abstract final class MmColors {
  /// Orange, actions principales
  static const Color primary = Color(0xFFFF7A00);

  /// Texte sur orange (décision D2, contraste 6,79:1)
  static const Color onPrimary = Color(0xFF111827);

  /// Noir profond, texte principal
  static const Color ink = Color(0xFF111827);

  /// Texte secondaire
  static const Color inkMuted = Color(0xFF4B5563);

  /// Blanc cassé, fond principal
  static const Color background = Color(0xFFF9FAFB);

  /// Gris clair : fond des écrans de la boutique (design A retenu, D21)
  static const Color surfaceMuted = Color(0xFFF3F4F6);

  /// Cartes et champs
  static const Color surface = Color(0xFFFFFFFF);

  /// Tuile blanche : fond des sections posées sur le fond de page (règle UI-01)
  static const Color tile = Color(0xFFFFFFFF);

  /// Gris clair, surfaces et bordures
  static const Color border = Color(0xFFE5E7EB);

  /// Fond des champs à l'intérieur d'une tuile blanche (règle UI-01)
  static const Color fieldOnTile = Color(0xFFF9FAFB);

  /// Pastille orange clair derrière l'icône d'en-tête d'une tuile
  static const Color iconTint = Color(0xFFFFE7D1);

  /// Vert de validation
  static const Color success = Color(0xFF10B981);

  /// Texte sur vert (décision D2, contraste 6,99:1)
  static const Color onSuccess = Color(0xFF111827);

  /// Erreur
  static const Color error = Color(0xFFEF4444);

  /// Alerte
  static const Color warning = Color(0xFFF59E0B);

  /// Information
  static const Color info = Color(0xFF3B82F6);

  /// Accent
  static const Color accent = Color(0xFF8B5CF6);

  /// Désactivé
  static const Color disabled = Color(0xFF9CA3AF);

  /// Barre latérale de l'admin Web
  static const Color navDark = Color(0xFF111827);

  /// Prix promotionnel et pourcentage de remise (v2, contraste AA sur blanc)
  static const Color discount = Color(0xFFC2410C);

  /// Texte vert lisible : livraison, encaissé (v2, contraste AA sur blanc)
  static const Color successInk = Color(0xFF047857);

  /// Étoiles des notes (v2)
  static const Color rating = Color(0xFFF59E0B);

  /// Voile des feuilles modales, utilisé avec opacité (v2)
  static const Color scrim = Color(0xFF111827);
}

abstract final class MmFonts {
  static const String heading = 'Poppins';
  static const String body = 'Inter';
}

abstract final class MmFontSizes {
  static const double display = 28;
  static const double h1 = 24;
  static const double h2 = 20;
  static const double h3 = 18;
  static const double title = 16;
  static const double body = 14;
  static const double bodyLarge = 16;
  static const double caption = 12;
  static const double button = 16;
}

abstract final class MmSpace {
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 20;
  static const double s6 = 24;
  static const double s8 = 32;
  static const double s12 = 48;
}

abstract final class MmRadius {
  static const double sm = 6;
  static const double md = 10;
  static const double lg = 12;
  static const double xl = 16;
  static const double tile = 16;
}

abstract final class MmShadows {
  static const List<BoxShadow> light = [
    BoxShadow(color: Color.fromRGBO(17, 24, 39, 0.08), offset: Offset(0, 1), blurRadius: 3),
  ];
  static const List<BoxShadow> medium = [
    BoxShadow(color: Color.fromRGBO(17, 24, 39, 0.1), offset: Offset(0, 4), blurRadius: 12),
  ];
  static const List<BoxShadow> strong = [
    BoxShadow(color: Color.fromRGBO(17, 24, 39, 0.14), offset: Offset(0, 10), blurRadius: 24),
  ];
}

abstract final class MmMotion {
  /// Micro-interactions 100–150 ms
  static const Duration micro = Duration(milliseconds: 120);

  /// Retours 150–200 ms
  static const Duration feedback = Duration(milliseconds: 180);

  /// Transitions d'écran 180–250 ms
  static const Duration transition = Duration(milliseconds: 220);

  /// Confirmations 250–350 ms
  static const Duration success = Duration(milliseconds: 300);
}

abstract final class MmSizes {
  static const double touchTarget = 48;
  static const double buttonHeight = 52;
  static const double inputHeight = 52;
  static const double tilePadding = 16;
  static const double tileGap = 14;
  static const double pageGutter = 16;
  static const double tileIcon = 32;
}
