import 'package:material_ui/material_ui.dart';

import '../../../../design_system/tokens.g.dart';

/// Rouge de la déconnexion, seule action de sortie de la page.
const accountRed = Color(0xFFB91C1C);

/// Ligne épurée de Compte (maquettes CB, 30/12/2026) : icône au trait sans pastille, valeur grise à droite.
/// Le trait de séparation s'aligne sur le texte ; [AccountBlock] le retire à la première ligne.
class AccountRow extends StatelessWidget {
  const AccountRow(
    this.icon,
    this.label, {
    super.key,
    required this.onTap,
    this.value,
    this.count = 0,
    this.warn = false,
    this.color,
    this.chevron = true,
  });

  final IconData icon;
  final String label;

  /// Information utile, courte ; coupée si la place manque.
  final String? value;

  /// Nombre à traiter, en pastille jaune ; rien à zéro.
  final int count;

  /// La valeur demande une action (« À compléter », « Suspendue »).
  final bool warn;
  final Color? color;
  final bool chevron;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Icon(icon, size: 22, color: color ?? MmColors.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: color),
                    ),
                  ),
                  if (count > 0) ...[const SizedBox(width: 8), AccountCount(count)],
                  if (value case final v? when v.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .42),
                      child: Text(
                        v,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: warn ? FontWeight.w700 : null,
                          color: warn ? const Color(0xFF92400E) : MmColors.inkMuted,
                        ),
                      ),
                    ),
                  ],
                  if (chevron) ...[
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right, size: 20, color: MmColors.inkMuted),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Pastille jaune d'un nombre à traiter.
class AccountCount extends StatelessWidget {
  const AccountCount(this.n, {super.key});

  final int n;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 22),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: MmColors.brandYellow, borderRadius: BorderRadius.circular(999)),
    child: Text(
      n > 99 ? '99+' : '$n',
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: MmColors.ink),
    ),
  );
}

/// Bloc blanc de lignes, avec son titre gris au-dessus s'il en a un.
class AccountBlock extends StatelessWidget {
  const AccountBlock({super.key, this.title, required this.rows});

  final String? title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
            child: Text(
              title!,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: MmColors.inkMuted),
            ),
          ),
        Material(
          color: MmColors.tile,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (i, r) in rows.indexed) ...[
                if (i > 0) const Divider(height: 1, thickness: 1, indent: 50, endIndent: 14, color: MmColors.border),
                r,
              ],
            ],
          ),
        ),
      ],
    ),
  );
}
