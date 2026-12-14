import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;

import '../../../../design_system/components/mm_button.dart';
import '../../../../design_system/tokens.g.dart';
import '../../domain/editor_fonts.dart';
import '../../domain/editor_palette.dart';
import 'design_editor_controller.dart';
import 'element_painting.dart';

/// Panneaux de l'éditeur (feuilles du bas) : texte, formes, couleur, calques.

Future<T?> _sheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: MmColors.tile,
  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: child,
  ),
);

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s3),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: MmSpace.s4, bottom: MmSpace.s2),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );
}

/// Pastilles de couleur ; [allowNone] ajoute « Aucune » (forme sans remplissage ou sans contour).
class ColorSwatches extends StatelessWidget {
  const ColorSwatches({super.key, required this.value, required this.onChanged, this.allowNone = false});

  final String? value;
  final ValueChanged<String?> onChanged;
  final bool allowNone;

  @override
  Widget build(BuildContext context) {
    Widget swatch({required String? hex, required String label}) {
      final selected = hex?.toUpperCase() == value?.toUpperCase();
      return Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => onChanged(hex),
          child: Container(
            width: 44,
            height: 44,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: selected ? MmColors.primary : Colors.transparent, width: 2.5),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: hex == null ? MmColors.tile : colorFromHex(hex),
                border: Border.all(color: MmColors.border),
              ),
              child: hex == null ? const Icon(Icons.block, size: 20, color: MmColors.disabled) : null,
            ),
          ),
        ),
      );
    }

    return Wrap(
      spacing: MmSpace.s1,
      runSpacing: MmSpace.s1,
      children: [
        if (allowNone) swatch(hex: null, label: 'Aucune'),
        for (final c in editorPalette) swatch(hex: c.hex, label: c.name),
      ],
    );
  }
}

String _cm(double mm) => '${(mm / 10).toStringAsFixed(1).replaceAll('.', ',')} cm';

// --- Texte ---------------------------------------------------------------------------------

/// Ajout ou modification d'un texte : contenu, police (M13), graisse disponible, taille,
/// alignement, couleur, interligne (Lot 07 §4). Renvoie l'élément ou null si annulé.
Future<engine.TextElement?> showTextSheet(
  BuildContext context, {
  required engine.TextElement initial,
  required double maxSizeMm,
  required bool isNew,
}) => _sheet(context, _TextSheet(initial: initial, maxSizeMm: maxSizeMm, isNew: isNew));

class _TextSheet extends StatefulWidget {
  const _TextSheet({required this.initial, required this.maxSizeMm, required this.isNew});
  final engine.TextElement initial;
  final double maxSizeMm;
  final bool isNew;

  @override
  State<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends State<_TextSheet> {
  late final _text = TextEditingController(text: widget.initial.text);
  late engine.TextElement _e = widget.initial;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _set(engine.TextElement Function(engine.TextElement) change) => setState(() => _e = change(_e));

  @override
  Widget build(BuildContext context) {
    final font = editorFont(_e.fontFamily);
    final maxSize = widget.maxSizeMm < _e.fontSizeMm ? _e.fontSizeMm : widget.maxSizeMm;
    final valid = _text.text.trim().isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SheetTitle(widget.isNew ? 'Ajouter un texte' : 'Modifier le texte'),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, MmSpace.s2, MmSizes.pageGutter, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('text-content'),
                  controller: _text,
                  autofocus: widget.isNew,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 200,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Votre texte', hintText: 'Ex. : Burkina Faso'),
                ),
                const _Label('Police'),
                SizedBox(
                  height: 52,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: editorFonts.length,
                    separatorBuilder: (_, _) => const SizedBox(width: MmSpace.s2),
                    itemBuilder: (_, i) {
                      final f = editorFonts[i];
                      final selected = f.family == font.family;
                      return Tooltip(
                        message: f.style,
                        child: ChoiceChip(
                          selected: selected,
                          showCheckmark: false,
                          selectedColor: MmColors.iconTint,
                          side: BorderSide(color: selected ? MmColors.primary : MmColors.border),
                          label: Text(
                            f.family,
                            style: TextStyle(
                              fontFamily: f.family,
                              fontSize: 16,
                              fontVariations: f.variations(400),
                              color: MmColors.ink,
                            ),
                          ),
                          onSelected: (_) =>
                              _set((e) => e.copyWith(fontFamily: f.family, fontWeight: f.closestWeight(e.fontWeight))),
                        ),
                      );
                    },
                  ),
                ),
                Text(font.style, style: Theme.of(context).textTheme.bodySmall),
                if (font.weights.length > 1) ...[
                  const _Label('Graisse'),
                  Wrap(
                    spacing: MmSpace.s2,
                    children: [
                      for (final w in font.weights)
                        ChoiceChip(
                          label: Text(weightLabels[w] ?? '$w'),
                          selected: font.closestWeight(_e.fontWeight) == w,
                          onSelected: (_) => _set((e) => e.copyWith(fontWeight: w)),
                        ),
                    ],
                  ),
                ],
                const _Label('Taille'),
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        key: const Key('text-size'),
                        min: 3,
                        max: maxSize,
                        value: _e.fontSizeMm.clamp(3, maxSize).toDouble(),
                        label: _cm(_e.fontSizeMm),
                        onChanged: (v) => _set((e) => e.copyWith(fontSizeMm: v.roundToDouble())),
                      ),
                    ),
                    SizedBox(width: 64, child: Text(_cm(_e.fontSizeMm), textAlign: TextAlign.end)),
                  ],
                ),
                const _Label('Alignement'),
                SegmentedButton<engine.TextAlign>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: engine.TextAlign.left,
                      icon: Icon(Icons.format_align_left),
                      tooltip: 'À gauche',
                    ),
                    ButtonSegment(
                      value: engine.TextAlign.center,
                      icon: Icon(Icons.format_align_center),
                      tooltip: 'Centré',
                    ),
                    ButtonSegment(
                      value: engine.TextAlign.right,
                      icon: Icon(Icons.format_align_right),
                      tooltip: 'À droite',
                    ),
                  ],
                  selected: {_e.align},
                  onSelectionChanged: (s) => _set((e) => e.copyWith(align: s.first)),
                ),
                const _Label('Couleur'),
                ColorSwatches(
                  value: _e.color,
                  onChanged: (c) => _set((e) => e.copyWith(color: c)),
                ),
                const _Label('Interligne'),
                Slider(
                  min: 0.8,
                  max: 2,
                  divisions: 12,
                  value: _e.lineHeight.clamp(0.8, 2).toDouble(),
                  label: _e.lineHeight.toStringAsFixed(1).replaceAll('.', ','),
                  onChanged: (v) => _set((e) => e.copyWith(lineHeight: (v * 10).roundToDouble() / 10)),
                ),
                const SizedBox(height: MmSpace.s4),
              ],
            ),
          ),
        ),
        _SheetActions(
          primary: widget.isNew ? 'Ajouter' : 'Appliquer',
          onPrimary: valid ? () => Navigator.pop(context, _e.copyWith(text: _text.text.trimRight())) : null,
        ),
      ],
    );
  }
}

class _SheetActions extends StatelessWidget {
  const _SheetActions({required this.primary, required this.onPrimary});
  final String primary;
  final VoidCallback? onPrimary;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, MmSpace.s2, MmSizes.pageGutter, MmSpace.s3),
      child: Row(
        children: [
          Expanded(
            child: MmButton(
              label: 'Annuler',
              variant: MmButtonVariant.secondary,
              onPressed: () => Navigator.pop(context),
            ),
          ),
          const SizedBox(width: MmSpace.s3),
          Expanded(
            child: MmButton(label: primary, onPressed: onPrimary),
          ),
        ],
      ),
    ),
  );
}

// --- Formes ----------------------------------------------------------------------------------

/// Outil « Éléments » : choix d'une forme à ajouter.
Future<engine.ShapeKind?> showShapePicker(BuildContext context) => _sheet(
  context,
  Builder(
    builder: (context) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Ajouter une forme', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: MmSpace.s3),
            Row(
              children: [
                for (final kind in engine.ShapeKind.values) ...[
                  if (kind != engine.ShapeKind.values.first) const SizedBox(width: MmSpace.s3),
                  Expanded(
                    child: _ShapeTile(kind: kind, onTap: () => Navigator.pop(context, kind)),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    ),
  ),
);

class _ShapeTile extends StatelessWidget {
  const _ShapeTile({required this.kind, required this.onTap});
  final engine.ShapeKind kind;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = elementLabel(
      engine.ShapeElement(id: 'x', box: const engine.Box(x: 0, y: 0, w: 1, h: 1), shape: kind),
    );
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(MmRadius.tile),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(MmSpace.s3),
          decoration: BoxDecoration(
            color: MmColors.fieldOnTile,
            borderRadius: BorderRadius.circular(MmRadius.tile),
            border: Border.all(color: MmColors.border),
          ),
          child: Column(
            children: [
              SizedBox(height: 48, width: 64, child: CustomPaint(painter: _ShapeIcon(kind))),
              const SizedBox(height: MmSpace.s2),
              Text(label, style: Theme.of(context).textTheme.labelMedium, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShapeIcon extends CustomPainter {
  _ShapeIcon(this.kind);
  final engine.ShapeKind kind;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.height;
    final w = kind == engine.ShapeKind.rectangle ? side * 1.3 : side;
    final rect = Rect.fromCenter(center: size.center(Offset.zero), width: w, height: side);
    canvas.drawPath(shapePath(kind, rect), Paint()..color = MmColors.primary);
  }

  @override
  bool shouldRepaint(_ShapeIcon old) => old.kind != kind;
}

/// Modification d'une forme : type, remplissage, contour et épaisseur.
Future<engine.ShapeElement?> showShapeSheet(BuildContext context, engine.ShapeElement initial) =>
    _sheet(context, _ShapeSheet(initial: initial));

class _ShapeSheet extends StatefulWidget {
  const _ShapeSheet({required this.initial});
  final engine.ShapeElement initial;

  @override
  State<_ShapeSheet> createState() => _ShapeSheetState();
}

class _ShapeSheetState extends State<_ShapeSheet> {
  late engine.ShapeElement _e = widget.initial;

  @override
  Widget build(BuildContext context) {
    final valid = _e.fill != null || (_e.stroke != null && _e.strokeWidthMm > 0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SheetTitle('Modifier la forme'),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: MmSizes.pageGutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: MmSpace.s2,
                  children: [
                    for (final k in engine.ShapeKind.values)
                      ChoiceChip(
                        label: Text(
                          elementLabel(
                            engine.ShapeElement(id: 'x', box: const engine.Box(x: 0, y: 0, w: 1, h: 1), shape: k),
                          ),
                        ),
                        selected: _e.shape == k,
                        onSelected: (_) => setState(() => _e = _e.copyWith(shape: k)),
                      ),
                  ],
                ),
                const _Label('Remplissage'),
                ColorSwatches(
                  value: _e.fill,
                  allowNone: true,
                  onChanged: (c) => setState(() => _e = _e.copyWith(fill: () => c)),
                ),
                const _Label('Contour'),
                ColorSwatches(
                  value: _e.stroke,
                  allowNone: true,
                  onChanged: (c) => setState(
                    () =>
                        _e = _e.copyWith(stroke: () => c, strokeWidthMm: c != null && _e.strokeWidthMm == 0 ? 2 : null),
                  ),
                ),
                if (_e.stroke != null) ...[
                  const _Label('Épaisseur du contour'),
                  Slider(
                    min: 0.5,
                    max: 20,
                    divisions: 39,
                    value: _e.strokeWidthMm.clamp(0.5, 20).toDouble(),
                    label: '${_e.strokeWidthMm.toStringAsFixed(1).replaceAll('.', ',')} mm',
                    onChanged: (v) => setState(() => _e = _e.copyWith(strokeWidthMm: (v * 2).roundToDouble() / 2)),
                  ),
                ],
                if (!valid)
                  Padding(
                    padding: const EdgeInsets.only(top: MmSpace.s2),
                    child: Text(
                      'Choisissez au moins un remplissage ou un contour.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: MmColors.error),
                    ),
                  ),
                const SizedBox(height: MmSpace.s4),
              ],
            ),
          ),
        ),
        _SheetActions(primary: 'Appliquer', onPrimary: valid ? () => Navigator.pop(context, _e) : null),
      ],
    );
  }
}

// --- Couleur ---------------------------------------------------------------------------------

/// Outil « Couleur » : couleur du texte ou remplissage de la forme sélectionnée.
Future<String?> showColorSheet(BuildContext context, {required String title, required String? current}) => _sheet(
  context,
  Builder(
    builder: (context) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: MmSpace.s3),
            ColorSwatches(value: current, onChanged: (c) => Navigator.pop(context, c)),
          ],
        ),
      ),
    ),
  ),
);

// --- Calques ---------------------------------------------------------------------------------

/// Calques de la zone (le plus haut en premier) : sélection, ordre, visibilité, verrouillage.
/// Les changements s'appliquent tout de suite (et s'annulent avec « Annuler »).
Future<void> showLayersSheet(
  BuildContext context,
  DesignEditorController controller, {
  required ValueChanged<String> onRefused,
}) => _sheet<void>(
  context,
  ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final elements = controller.zone.elements.reversed.toList();
      final text = Theme.of(context).textTheme;
      void guard(void Function() op) {
        try {
          op();
        } on engine.EditRefused catch (e) {
          onRefused(e.message);
        }
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetTitle('Calques · ${controller.currentZone.label}'),
          if (elements.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s6),
              child: Text('Aucun élément pour l\'instant : ajoutez un texte ou une forme.', style: text.bodyMedium),
            )
          else
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(MmSizes.pageGutter, 0, MmSizes.pageGutter, MmSpace.s4),
                itemCount: elements.length,
                separatorBuilder: (_, _) => const SizedBox(height: MmSpace.s2),
                itemBuilder: (_, i) {
                  final e = elements[i];
                  final selected = e.id == controller.selected?.id;
                  final issue = controller.issueOf(e.id);
                  return Material(
                    color: MmColors.fieldOnTile,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(MmRadius.lg),
                      side: BorderSide(color: selected ? MmColors.primary : MmColors.border, width: selected ? 1.5 : 1),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(MmRadius.lg),
                      onTap: () => controller.select(e.id),
                      child: Padding(
                        padding: const EdgeInsets.only(left: MmSpace.s3),
                        child: Row(
                          children: [
                            Icon(
                              switch (e.type) {
                                engine.ElementType.text => Icons.title,
                                engine.ElementType.image => Icons.image_outlined,
                                engine.ElementType.shape => Icons.category_outlined,
                              },
                              size: 20,
                              color: e.visible ? MmColors.ink : MmColors.disabled,
                            ),
                            const SizedBox(width: MmSpace.s2),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    elementLabel(e),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: text.bodyMedium?.copyWith(
                                      color: e.visible ? MmColors.ink : MmColors.disabled,
                                    ),
                                  ),
                                  if (!e.editable)
                                    Text('Élément du modèle', style: text.bodySmall)
                                  else if (issue != null)
                                    Text(
                                      issue.severity == engine.IssueSeverity.error
                                          ? 'Dépasse de la zone'
                                          : 'Près du bord',
                                      style: text.bodySmall?.copyWith(
                                        color: issue.severity == engine.IssueSeverity.error
                                            ? MmColors.error
                                            : MmColors.warning,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Monter',
                              icon: const Icon(Icons.keyboard_arrow_up),
                              onPressed: i == 0 ? null : () => guard(() => controller.bringForward(e.id)),
                            ),
                            IconButton(
                              tooltip: 'Descendre',
                              icon: const Icon(Icons.keyboard_arrow_down),
                              onPressed: i == elements.length - 1
                                  ? null
                                  : () => guard(() => controller.sendBackward(e.id)),
                            ),
                            IconButton(
                              tooltip: e.visible ? 'Masquer' : 'Afficher',
                              icon: Icon(e.visible ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                              onPressed: () => guard(() => controller.toggleVisible(e.id)),
                            ),
                            IconButton(
                              tooltip: e.locked ? 'Déverrouiller' : 'Verrouiller',
                              icon: Icon(e.locked ? Icons.lock_outline : Icons.lock_open_outlined),
                              onPressed: () => guard(() => controller.toggleLock(e.id)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      );
    },
  ),
);
