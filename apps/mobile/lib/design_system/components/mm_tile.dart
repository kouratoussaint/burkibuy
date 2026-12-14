import 'package:material_ui/material_ui.dart';

import '../tokens.g.dart';

/// Tuile blanche — règle UI-01 (docs/ux/REGLES_UI.md).
///
/// Toute section de contenu d'un écran client ou admin est posée sur une tuile
/// blanche, sur le fond de page #F9FAFB. À l'intérieur d'une tuile, les champs
/// de saisie prennent automatiquement le fond [MmColors.fieldOnTile] pour rester
/// lisibles : l'écran n'a rien à configurer.
class MmTile extends StatelessWidget {
  const MmTile({
    super.key,
    required this.children,
    this.title,
    this.icon,
    this.trailing,
    this.highlighted = false,
    this.padding = const EdgeInsets.all(MmSizes.tilePadding),
  });

  /// Titre de la section (Poppins 15, demi-gras). Facultatif.
  final String? title;

  /// Icône affichée dans une pastille orange clair devant le titre. Facultative.
  final IconData? icon;

  /// Élément aligné à droite du titre (badge, lien). Facultatif.
  final Widget? trailing;

  /// Bordure orange pour l'élément mis en avant (ex. adresse par défaut).
  final bool highlighted;

  final EdgeInsetsGeometry padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final header = title == null
        ? null
        : Row(
            children: [
              if (icon != null) ...[
                Container(
                  width: MmSizes.tileIcon,
                  height: MmSizes.tileIcon,
                  decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(8)),
                  child: Icon(icon, size: 18, color: MmColors.ink),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    title!,
                    style: const TextStyle(
                      fontFamily: MmFonts.heading,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: MmColors.ink,
                    ),
                  ),
                ),
              ),
              // Jamais de débordement sur petit écran (Itel 360 dp) : l'élément de droite se réduit.
              if (trailing != null) ...[const SizedBox(width: MmSpace.s2), Flexible(child: trailing!)],
            ],
          );

    final content = <Widget>[?header, ...children];
    return Theme(
      data: theme.copyWith(inputDecorationTheme: theme.inputDecorationTheme.copyWith(fillColor: MmColors.fieldOnTile)),
      child: Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: MmColors.tile,
          borderRadius: BorderRadius.circular(MmRadius.tile),
          border: highlighted ? Border.all(color: MmColors.primary, width: 1.5) : null,
          boxShadow: MmShadows.light,
        ),
        // Material transparent : les lignes interactives (ListTile, SwitchListTile) gardent
        // leur effet au toucher au-dessus du fond blanc de la tuile.
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < content.length; i++) ...[
                if (i > 0) const SizedBox(height: MmSizes.tileGap),
                content[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Barre d'actions blanche fixée en bas d'écran (règle UI-02) : bouton
/// principal toujours accessible au pouce, au-dessus de la barre système.
class MmActionBar extends StatelessWidget {
  const MmActionBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: MmColors.tile,
        border: Border(top: BorderSide(color: MmColors.border)),
        boxShadow: [BoxShadow(color: Color.fromRGBO(17, 24, 39, 0.06), offset: Offset(0, -4), blurRadius: 12)],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 14, MmSizes.pageGutter, MmSpace.s4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}
