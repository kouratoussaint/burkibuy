import 'package:material_ui/material_ui.dart';

import '../tokens.g.dart';

/// Recherche toujours visible au-dessus d'une liste qui défile (maquette L1-9, B98).
class MmPinnedSearch extends StatelessWidget {
  const MmPinnedSearch({super.key, required this.search, required this.child});

  /// Champ de recherche ; null : la liste seule.
  final Widget? search;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (search != null)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 8, MmSizes.pageGutter, 10),
          decoration: const BoxDecoration(
            color: MmColors.tile,
            border: Border(bottom: BorderSide(color: MmColors.border)),
          ),
          child: search,
        ),
      Expanded(
        // La barre du haut ne se teinte pas : la liste passe sous la recherche, pas sous elle.
        child: search == null
            ? child
            : NotificationListener<Notification>(
                onNotification: (n) => n is ScrollNotification || n is ScrollMetricsNotification,
                child: child,
              ),
      ),
    ],
  );
}
