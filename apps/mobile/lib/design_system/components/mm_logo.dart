import 'package:material_ui/material_ui.dart';

import '../tokens.g.dart';

/// Emplacement du logo officiel MON MOOD.
///
/// Règle du dossier : le logo n'est jamais redessiné. Tant que le fichier source
/// officiel (décision D1, information T8) n'est pas livré dans
/// `assets/brand/logo.png`, un emplacement neutre est affiché à la place.
class MmLogo extends StatelessWidget {
  const MmLogo({super.key, this.height = 56, this.onDark = false});

  final double height;
  final bool onDark;

  static const assetPath = 'assets/brand/logo.png';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'MON MOOD.',
      image: true,
      child: Image.asset(
        assetPath,
        height: height,
        errorBuilder: (_, _, _) => _Placeholder(height: height, onDark: onDark),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.height, required this.onDark});

  final double height;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final color = onDark ? MmColors.surface : MmColors.inkMuted;
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: MmSpace.s4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(MmRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      alignment: Alignment.center,
      child: Text(
        'Logo officiel à fournir',
        style: TextStyle(fontFamily: MmFonts.body, fontSize: MmFontSizes.caption, color: color),
      ),
    );
  }
}
