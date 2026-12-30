import 'package:material_ui/material_ui.dart';

import '../../core/format/date_time.dart';
import '../tokens.g.dart';
import 'mm_button.dart';

/// Listes (lot 2, maquettes L2-7 à L2-10 validées le 30/12/2026) : regrouper, trier, filtrer et sélectionner de la même
/// façon partout ; une icône et une couleur par action, comme sur la console Web.
const mmAmber = Color(0xFFB45309);
const mmDanger = Color(0xFFB91C1C);

// ---------------------------------------------------------------------------- Regrouper
typedef MmGroup<T> = ({String id, String label, List<T> rows});

/// Regroupe en gardant l'ordre des lignes : le premier groupe est celui de la première ligne.
List<MmGroup<T>> mmGroupRows<T>(Iterable<T> rows, ({String id, String label}) Function(T row) by) {
  final groups = <String, MmGroup<T>>{};
  for (final r in rows) {
    final k = by(r);
    (groups[k.id] ??= (id: k.id, label: k.label, rows: <T>[])).rows.add(r);
  }
  return groups.values.toList();
}

const _days = ['Lundi', 'Mardi', 'Mercredi', 'Jeudi', 'Vendredi', 'Samedi', 'Dimanche'];

/// « Mercredi 30/12/2026 ».
({String id, String label}) mmDayGroup(DateTime at) {
  final d = at.toLocal();
  final day = mmDateTime(d).split(' ').first;
  return (id: day, label: '${_days[d.weekday - 1]} $day');
}

/// Groupe qui s'ouvre et se ferme : nom, nombre, total et pastille de ce qui attend.
class MmGroupCard extends StatelessWidget {
  const MmGroupCard({
    super.key,
    required this.title,
    required this.detail,
    required this.open,
    required this.onToggle,
    required this.children,
    this.leading,
    this.waiting = 0,
    this.waitingLabel = 'à traiter',
  });

  final String title;
  final String detail;
  final bool open;
  final VoidCallback onToggle;
  final List<Widget> children;
  final Widget? leading;

  /// Nombre de lignes qui attendent une action.
  final int waiting;
  final String waitingLabel;

  @override
  Widget build(BuildContext context) => Material(
    color: MmColors.tile,
    borderRadius: BorderRadius.circular(14),
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            onTap: onToggle,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  children: [
                    if (leading != null) ...[leading!, const SizedBox(width: 10)],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontFamily: MmFonts.heading,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          Text(detail, style: const TextStyle(fontSize: 13, color: MmColors.inkMuted)),
                        ],
                      ),
                    ),
                    if (waiting > 0)
                      Semantics(
                        label: '$waiting $waitingLabel',
                        excludeSemantics: true,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 26),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: Text(
                            '$waiting',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF92400E)),
                          ),
                        ),
                      ),
                    const SizedBox(width: 6),
                    Icon(open ? Icons.expand_less : Icons.expand_more, color: MmColors.inkMuted),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (open)
          for (final c in children) ...[const Divider(height: 1, color: MmColors.border), c],
      ],
    ),
  );
}

/// Groupes d'une liste : les deux premiers sont ouverts, puis le choix de la personne l'emporte.
class MmGroupedList<T> extends StatefulWidget {
  const MmGroupedList({
    super.key,
    required this.groups,
    required this.detail,
    required this.row,
    this.leading,
    this.waiting,
    this.waitingLabel = 'à traiter',
    this.expandAll = false,
  });

  final List<MmGroup<T>> groups;
  final String Function(MmGroup<T> g) detail;
  final Widget Function(T row) row;
  final Widget Function(MmGroup<T> g)? leading;
  final int Function(MmGroup<T> g)? waiting;
  final String waitingLabel;

  /// Recherche, filtre ou sélection en cours : tout est ouvert.
  final bool expandAll;

  @override
  State<MmGroupedList<T>> createState() => _MmGroupedListState<T>();
}

class _MmGroupedListState<T> extends State<MmGroupedList<T>> {
  final _choice = <String, bool>{};

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, g) in widget.groups.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: () {
            final open = _choice[g.id] ?? (widget.expandAll || i < 2);
            return MmGroupCard(
              key: ValueKey('group-${g.id}'),
              title: g.label,
              detail: widget.detail(g),
              leading: widget.leading?.call(g),
              waiting: widget.waiting?.call(g) ?? 0,
              waitingLabel: widget.waitingLabel,
              open: open,
              onToggle: () => setState(() => _choice[g.id] = !open),
              children: [
                if (open)
                  for (final r in g.rows) widget.row(r),
              ],
            );
          }(),
        ),
    ],
  );
}

// ---------------------------------------------------------------------------- Organiser
class MmOrganizeSection {
  const MmOrganizeSection(this.id, this.title, this.options, {this.multiple = false});

  final String id;
  final String title;

  /// (code, libellé).
  final List<(String, String)> options;

  /// Filtre : plusieurs choix, ou aucun. Sinon (regrouper, trier), toujours un seul.
  final bool multiple;
}

typedef MmOrganized = Map<String, Set<String>>;

extension MmOrganizedX on MmOrganized {
  String one(String id, String fallback) => this[id]?.firstOrNull ?? fallback;

  /// Vrai si rien n'est choisi pour ce filtre, ou si la valeur en fait partie.
  bool keeps(String id, String value) => (this[id]?.isEmpty ?? true) || this[id]!.contains(value);
}

/// Bouton rond à droite de la recherche, avec le nombre de filtres en cours.
class MmOrganizeButton extends StatelessWidget {
  const MmOrganizeButton({super.key, required this.filters, required this.onPressed});

  final int filters;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Badge(
    isLabelVisible: filters > 0,
    label: Text('$filters'),
    backgroundColor: MmColors.primary,
    textColor: MmColors.onPrimary,
    child: IconButton(
      key: const ValueKey('organize'),
      tooltip: 'Regrouper, trier, filtrer',
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: MmColors.iconTint,
        foregroundColor: MmColors.primary,
        fixedSize: const Size.square(46),
      ),
      icon: const Icon(Icons.filter_list),
    ),
  );
}

/// Recherche et bouton « Organiser » sur une ligne.
class MmSearchRow extends StatelessWidget {
  const MmSearchRow({super.key, required this.field, required this.organize});

  final Widget field;
  final Widget organize;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: field),
      const SizedBox(width: 8),
      organize,
    ],
  );
}

/// Feuille « Organiser la liste ». Renvoie les choix, ou null si la personne la referme.
Future<MmOrganized?> showMmOrganize(
  BuildContext context, {
  required List<MmOrganizeSection> sections,
  required MmOrganized value,
  required String Function(MmOrganized v) result,
}) => showModalBottomSheet<MmOrganized>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: MmColors.tile,
  builder: (_) => _OrganizeSheet(sections: sections, value: value, result: result),
);

class _OrganizeSheet extends StatefulWidget {
  const _OrganizeSheet({required this.sections, required this.value, required this.result});

  final List<MmOrganizeSection> sections;
  final MmOrganized value;
  final String Function(MmOrganized v) result;

  @override
  State<_OrganizeSheet> createState() => _OrganizeSheetState();
}

class _OrganizeSheetState extends State<_OrganizeSheet> {
  late final MmOrganized _value = {
    for (final e in widget.value.entries) e.key: {...e.value},
  };

  void _pick(MmOrganizeSection s, String id) => setState(() {
    final now = _value[s.id] ?? {};
    if (!s.multiple) {
      _value[s.id] = {id};
    } else {
      _value[s.id] = now.contains(id) ? ({...now}..remove(id)) : {...now, id};
    }
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(MmSpace.s4, 10, 6, 0),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Organiser la liste',
                    style: TextStyle(fontFamily: MmFonts.heading, fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(tooltip: 'Fermer', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(MmSpace.s4, 0, MmSpace.s4, MmSpace.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final s in widget.sections)
                    if (s.options.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 4),
                        child: Text(s.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final (id, label) in s.options)
                            ChoiceChip(
                              key: ValueKey('organize-${s.id}-$id'),
                              label: Text(label),
                              selected: _value[s.id]?.contains(id) ?? false,
                              onSelected: (_) => _pick(s, id),
                            ),
                        ],
                      ),
                    ],
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(MmSpace.s4, 10, MmSpace.s4, 12),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: MmColors.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: MmButton(
                    label: 'Effacer',
                    variant: MmButtonVariant.secondary,
                    onPressed: () => setState(() {
                      for (final s in widget.sections) {
                        if (s.multiple) _value.remove(s.id);
                      }
                    }),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: MmButton(
                    key: const ValueKey('organize-apply'),
                    label: widget.result(_value),
                    onPressed: () => Navigator.pop(context, _value),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------- Sélectionner
/// Barre du haut pendant la sélection : verte, nombre choisi, tout sélectionner.
AppBar mmSelectionAppBar({required String title, required VoidCallback onClose, required VoidCallback onAll}) => AppBar(
  backgroundColor: MmColors.primary,
  foregroundColor: MmColors.onPrimary,
  iconTheme: const IconThemeData(color: MmColors.onPrimary),
  leading: IconButton(
    key: const ValueKey('selection-close'),
    icon: const Icon(Icons.close),
    tooltip: 'Fermer la sélection',
    onPressed: onClose,
  ),
  title: Text(title, style: const TextStyle(color: MmColors.onPrimary)),
  actions: [
    IconButton(
      key: const ValueKey('selection-all'),
      icon: const Icon(Icons.checklist, color: MmColors.highlight),
      tooltip: 'Tout sélectionner',
      onPressed: onAll,
    ),
  ],
);

class MmBarAction {
  const MmBarAction(this.id, this.icon, this.label, this.onTap, {this.color = MmColors.ink});

  final String id;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;
}

/// Actions sur la sélection : quatre au plus sur la barre, les autres dans « Plus ».
class MmSelectionBar extends StatelessWidget {
  const MmSelectionBar({super.key, required this.actions, this.busy = false});

  final List<MmBarAction> actions;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final direct = actions.length <= 5 ? actions : actions.take(4).toList();
    final more = actions.skip(direct.length).toList();
    return DecoratedBox(
      key: const ValueKey('selection-bar'),
      decoration: const BoxDecoration(
        color: MmColors.tile,
        border: Border(top: BorderSide(color: MmColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final a in direct) _button(a),
              if (more.isNotEmpty) _button(MmBarAction('more', Icons.more_horiz, 'Plus', () => _more(context, more))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _button(MmBarAction a) => Expanded(
    child: InkWell(
      key: ValueKey('selection-${a.id}'),
      borderRadius: BorderRadius.circular(10),
      onTap: busy ? null : a.onTap,
      child: Opacity(
        opacity: busy ? 0.4 : 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 58),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(a.icon, color: a.color, size: 23),
              const SizedBox(height: 4),
              Text(
                a.label,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: a.color),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  void _more(BuildContext context, List<MmBarAction> list) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    backgroundColor: MmColors.tile,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final a in list)
            ListTile(
              key: ValueKey('selection-${a.id}'),
              leading: Icon(a.icon, color: a.color),
              title: Text(a.label),
              onTap: () {
                Navigator.pop(sheet);
                a.onTap();
              },
            ),
        ],
      ),
    ),
  );
}

/// Rond coché ou vide, devant une ligne pendant la sélection.
class MmPick extends StatelessWidget {
  const MmPick({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) => Icon(
    on ? Icons.check_circle : Icons.radio_button_unchecked,
    size: 26,
    color: on ? MmColors.primary : MmColors.inkMuted,
  );
}
