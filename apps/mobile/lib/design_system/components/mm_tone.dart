import 'package:material_ui/material_ui.dart';

/// En-têtes sombres de la console, en vert très foncé de la marque, comme le menu Web (lot C5).
const mmConsoleDark = Color(0xFF12351A);

/// Sens des couleurs, communs aux deux consoles (lot C1, planche Repères) : vert = argent et terminé, ambre = en
/// attente, bleu = en cours ou information, rouge = problème seulement, gris = neutre.
enum MmTone {
  ok(Color(0xFFE2EFE3), Color(0xFF306E35)),
  wait(Color(0xFFFEF3C7), Color(0xFF92400E)),
  info(Color(0xFFDBEAFE), Color(0xFF1E40AF)),
  bad(Color(0xFFFEE2E2), Color(0xFFB91C1C)),

  /// Droits et annonces (journal et notifications, lot 3).
  note(Color(0xFFEDE9FE), Color(0xFF6D28D9)),
  mute(Color(0xFFF3F4F6), Color(0xFF374151));

  const MmTone(this.background, this.foreground);

  final Color background;
  final Color foreground;
}

/// Icône d'une notion dans un carré teinté selon son sens (une icône par notion, la même partout).
class MmToneIcon extends StatelessWidget {
  const MmToneIcon(this.icon, {super.key, this.tone = MmTone.ok, this.size = 36});

  final IconData icon;
  final MmTone tone;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: tone.background, borderRadius: BorderRadius.circular(size * .3)),
    child: Icon(icon, size: size * .55, color: tone.foreground),
  );
}

/// Lexique des icônes du lot C1 : une notion, une icône, sur l'application comme sur la console Web.
abstract final class MmIcons {
  static const sales = Icons.shopping_bag_outlined;
  static const cashedPlatform = Icons.account_balance_wallet_outlined;
  static const cashedSellers = Icons.payments_outlined;
  static const forSellers = Icons.outbox_outlined;
  static const toCollect = Icons.hourglass_empty_rounded;
  static const codUpcoming = Icons.local_shipping_outlined;
  static const lowStock = Icons.inventory_outlined;
  static const orders = Icons.inventory_2_outlined;
  static const proofs = Icons.receipt_long_outlined;
  static const shops = Icons.storefront_outlined;
  static const late = Icons.schedule_rounded;
  static const remind = Icons.notifications_active_outlined;
  static const retry = Icons.refresh_rounded;
  static const home = Icons.home_outlined;
  static const info = Icons.info_outline_rounded;
  static const cancel = Icons.close_rounded;
}
