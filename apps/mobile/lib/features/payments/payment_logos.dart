import 'package:material_ui/material_ui.dart';

/// Logos officiels Orange Money et Moov Money, fournis par la boutique le 16/12/2026.
/// Marques des opérateurs : images seulement réduites, jamais redessinées ni recolorées.
/// Originaux : docs/brand/logos-paiement.
abstract final class PaymentLogos {
  static const orangeIcon = 'assets/payments/orange_money_icone.png';
  static const orangeFull = 'assets/payments/orange_money.png';
  static const moovIcon = 'assets/payments/moov_money_icone.png';
  static const moovFull = 'assets/payments/moov_money.png';

  /// Chemin du logo d'un moyen (orange_money, moov_money), ou null pour les autres moyens.
  static String? of(String? code, {bool full = false}) => switch (code) {
    'orange_money' => full ? orangeFull : orangeIcon,
    'moov_money' => full ? moovFull : moovIcon,
    _ => null,
  };
}

/// Logo carré d'un moyen de paiement mobile, coins arrondis. Libellé lu par TalkBack.
class MobileMoneyLogo extends StatelessWidget {
  const MobileMoneyLogo({super.key, required this.code, this.size = 32, this.full = false});

  final String code;
  final double size;

  /// Logo avec le nom de la marque (cartes de paiement) ; sinon l'icône seule (pastilles, listes).
  final bool full;

  @override
  Widget build(BuildContext context) {
    final path = PaymentLogos.of(code, full: full);
    if (path == null) return SizedBox.square(dimension: size);
    return Semantics(
      label: code == 'orange_money' ? 'Orange Money' : 'Moov Money',
      image: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * .22),
        child: Image.asset(
          path,
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: (size * 3).round(),
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}
