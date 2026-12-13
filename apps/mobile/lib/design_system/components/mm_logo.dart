import 'package:material_ui/material_ui.dart';

import '../tokens.g.dart';

/// Logo officiel MON MOOD. (fichier reçu le 13/12/2026, `docs/brand/README.md`).
///
/// Règle du dossier : le logo n'est jamais redessiné, recoloré ni recadré.
/// Fichier à fond transparent : affiché directement sur fond clair. Sur fond sombre
/// ([onDark]), le bleu nuit du « m » et de « Mon » serait illisible : il est posé
/// sur une tuile blanche.
class MmLogo extends StatelessWidget {
  const MmLogo({super.key, this.height = 72, this.onDark = false});

  /// Hauteur de l'image du logo (marges blanches du fichier comprises).
  final double height;
  final bool onDark;

  static const assetPath = 'assets/brand/logo.png';

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      assetPath,
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) => SizedBox(height: height),
    );
    return Semantics(
      label: 'MON MOOD.',
      image: true,
      child: ExcludeSemantics(
        child: onDark
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: MmColors.tile,
                  borderRadius: BorderRadius.circular(MmRadius.tile),
                  boxShadow: MmShadows.medium,
                ),
                child: Padding(padding: const EdgeInsets.all(MmSpace.s2), child: image),
              )
            : image,
      ),
    );
  }
}
