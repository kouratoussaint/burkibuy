import 'package:material_ui/material_ui.dart';

import '../tokens.g.dart';

typedef MmTab = ({String label, Widget child});

/// Fiche à onglets (lot 3, maquettes L3-13 et L3-14) : l'en-tête défile et s'efface, les onglets restent en haut.
class MmTabbedPage extends StatelessWidget {
  const MmTabbedPage({
    super.key,
    required this.title,
    required this.header,
    required this.tabs,
    this.actions = const [],
    this.onRefresh,
  });

  final String title;
  final Widget header;
  final List<MmTab> tabs;
  final List<Widget> actions;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: tabs.length,
    child: Scaffold(
      appBar: AppBar(title: Text(title), actions: actions),
      body: NestedScrollView(
        headerSliverBuilder: (_, _) => [
          SliverToBoxAdapter(
            child: ColoredBox(
              color: MmColors.tile,
              child: Padding(padding: const EdgeInsets.fromLTRB(16, 6, 16, 4), child: header),
            ),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _TabsHeader(
              TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelColor: MmColors.ink,
                unselectedLabelColor: MmColors.inkMuted,
                indicatorColor: MmColors.primary,
                indicatorWeight: 3,
                dividerColor: MmColors.border,
                labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14),
                labelPadding: const EdgeInsets.symmetric(horizontal: 12),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                tabs: [for (final t in tabs) Tab(height: 46, text: t.label)],
              ),
            ),
          ),
        ],
        body: TabBarView(
          children: [
            for (final t in tabs)
              onRefresh == null
                  ? t.child
                  : RefreshIndicator(color: MmColors.primary, onRefresh: onRefresh!, child: t.child),
          ],
        ),
      ),
    ),
  );
}

class _TabsHeader extends SliverPersistentHeaderDelegate {
  const _TabsHeader(this.bar);

  final TabBar bar;

  @override
  double get minExtent => bar.preferredSize.height;

  @override
  double get maxExtent => bar.preferredSize.height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      Material(color: MmColors.tile, child: bar);

  @override
  bool shouldRebuild(_TabsHeader old) => old.bar != bar;
}

/// Contenu d'un onglet : des cartes l'une sous l'autre.
class MmTabList extends StatelessWidget {
  const MmTabList({super.key, required this.children, this.gap = 12});

  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) => ListView.separated(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
    itemCount: children.length,
    separatorBuilder: (_, _) => SizedBox(height: gap),
    itemBuilder: (_, i) => children[i],
  );
}

/// Carte blanche avec son titre, comme sur la console Web.
class MmPanel extends StatelessWidget {
  const MmPanel({super.key, this.title, this.trailing, required this.children});

  final String? title;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: MmColors.tile,
    borderRadius: BorderRadius.circular(14),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title!,
                      style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w600, fontSize: 16),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ...children,
        ],
      ),
    ),
  );
}

/// Une ligne d'une carte : à gauche une icône ou une photo, au milieu deux textes, à droite un montant et un état.
class MmPanelRow extends StatelessWidget {
  const MmPanelRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.pill,
    this.onTap,
    this.divider = true,
  });

  final Widget? leading;
  final Widget title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? pill;
  final VoidCallback? onTap;
  final bool divider;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: divider ? const Border(top: BorderSide(color: MmColors.border)) : null,
      ),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                DefaultTextStyle.merge(
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  child: title,
                ),
                if (subtitle != null) Text(subtitle!, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
          if (pill != null) ...[const SizedBox(width: 8), pill!],
        ],
      ),
    ),
  );
}

/// Coordonnée : icône verte, valeur, précision.
class MmPanelInfo extends StatelessWidget {
  const MmPanelInfo(this.icon, this.text, {super.key, this.hint});

  final IconData icon;
  final String text;
  final String? hint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: MmColors.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text),
              if (hint != null) Text(hint!, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Trois ou quatre chiffres côte à côte.
class MmFigures extends StatelessWidget {
  const MmFigures(this.figures, {super.key});

  final List<({String label, String value})> figures;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final f in figures)
        Expanded(
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  f.value,
                  style: const TextStyle(fontFamily: MmFonts.heading, fontWeight: FontWeight.w700, fontSize: 17),
                ),
              ),
              Text(
                f.label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: MmColors.inkMuted),
              ),
            ],
          ),
        ),
    ],
  );
}

/// Action d'une fiche : icône au-dessus de son nom.
class MmTileAction extends StatelessWidget {
  const MmTileAction({super.key, required this.icon, required this.label, this.color = MmColors.ink, this.onTap});

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = onTap == null ? MmColors.inkMuted.withValues(alpha: .5) : color;
    return Expanded(
      child: Material(
        color: MmColors.tile,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: MmColors.border),
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 21, color: c),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
