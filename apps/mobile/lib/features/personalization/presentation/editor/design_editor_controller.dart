import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:mm_design_engine/mm_design_engine.dart';

import '../../data/zones_repository.dart';
import '../../domain/image_import_rules.dart';
import 'element_painting.dart';

/// Zone telle que l'éditeur la présente (libellé, éléments autorisés).
class EditorZone {
  const EditorZone({required this.zone});

  final PersonalizationZone zone;

  String get id => zone.id!;
  String get label => zone.face == SupportFace.other ? zone.name : '${zone.face.label} · ${zone.name}';
  bool allows(ElementType type) => zone.allowedElementTypes.contains(type.name);

  /// Zone d'un document déjà enregistré : libellé et éléments autorisés de la zone
  /// actuelle si elle existe encore, sinon d'après l'instantané (ADR-003).
  factory EditorZone.forSnapshot(ZoneDesign snapshot, String productId, Iterable<PersonalizationZone> current) {
    final found = current.where((z) => z.id == snapshot.zoneId).firstOrNull;
    return EditorZone(
      zone:
          found ??
          PersonalizationZone(
            id: snapshot.zoneId,
            productId: productId,
            code: snapshot.zoneCode,
            name: snapshot.zoneCode,
            face: SupportFace.other,
            widthMm: snapshot.widthMm,
            heightMm: snapshot.heightMm,
            safeMarginMm: snapshot.safeMarginMm,
            status: ZoneStatus.active,
          ),
    );
  }

  /// Instantané embarqué dans le document (ADR-003).
  ZoneDesign snapshot() => ZoneDesign(
    zoneId: id,
    zoneCode: zone.code,
    widthMm: zone.widthMm,
    heightMm: zone.heightMm,
    safeMarginMm: zone.safeMarginMm,
  );
}

/// Mode du geste en cours sur le canevas.
enum GestureMode { move, resize, rotate, pinch }

/// État de l'éditeur 2D (Lot 07 §4) : document, zone affichée, élément sélectionné,
/// repères d'aimantation et avertissements. Toutes les modifications passent par
/// le moteur [DesignEditor] (annuler/rétablir, un pas par geste).
///
/// Les opérations refusées par le moteur lèvent [EditRefused] : l'écran affiche le motif.
class DesignEditorController extends ChangeNotifier {
  DesignEditorController({
    required String productId,
    required String variantId,
    required List<EditorZone> zones,
    IdGenerator? newId,
  }) : assert(zones.isNotEmpty),
       zones = List.unmodifiable(zones),
       _zoneId = zones.first.id,
       editor = DesignEditor(
         CreationDocument(productId: productId, variantId: variantId, zones: [for (final z in zones) z.snapshot()]),
         newId: newId,
       );

  /// Reprise d'une création enregistrée : les dimensions viennent de l'instantané du
  /// document, pas de la zone actuelle (une zone modifiée depuis ne déforme rien).
  DesignEditorController.fromDocument(CreationDocument document, {required List<EditorZone> zones, IdGenerator? newId})
    : assert(zones.length == document.zones.length),
      zones = List.unmodifiable(zones),
      _zoneId = document.zones.first.zoneId,
      editor = DesignEditor(document, newId: newId);

  final List<EditorZone> zones;
  final DesignEditor editor;
  String _zoneId;
  String? _selectedId;
  Set<Guide> _guides = const {};

  // Imports : dimensions des originaux (netteté) et copies allégées décodées (affichage).
  final Map<String, AssetSize> _assetSizes = {};
  final Map<String, ui.Image> _images = {};

  // Geste en cours.
  GestureMode? _mode;
  DesignElement? _start;

  String get zoneId => _zoneId;
  EditorZone get currentZone => zones.firstWhere((z) => z.id == _zoneId);
  ZoneDesign get zone => editor.document.zone(_zoneId)!;
  ZoneFrame get frame => zone.frame;
  Set<Guide> get guides => _guides;
  bool get hasChanges => editor.canUndo;
  bool get gestureActive => _mode != null;

  DesignElement? get selected {
    final id = _selectedId;
    return id == null ? null : zone.elements.where((e) => e.id == id).firstOrNull;
  }

  /// Avertissements de la zone affichée (hors zone, débordement, marge de sécurité).
  /// Le seuil de netteté des images attend la valeur de l'atelier (aucune valeur inventée).
  List<ZoneIssue> get issues => checkZone(zone, assets: _assetSizes);

  ui.Image? imageOf(String assetId) => _images[assetId];

  /// Nombre d'images de la création, toutes zones confondues (M14 : 10 au maximum).
  int get imageCount => editor.document.zones.fold(0, (n, z) => n + z.elements.whereType<ImageElement>().length);

  /// Vérifie avant l'import qu'une image de plus est permise dans la zone affichée.
  void checkCanAddImage() {
    _ensureAllowed(ElementType.image);
    if (imageCount >= ImportRules.maxImagesPerCreation) {
      throw const EditRefused('10 images au maximum par création.');
    }
  }

  /// Ajoute une image importée (M14) : centrée, 60 % de la zone sûre, proportions de l'original.
  void addImage({required String assetId, required int widthPx, required int heightPx, ui.Image? preview}) {
    checkCanAddImage();
    _assetSizes[assetId] = (widthPx: widthPx, heightPx: heightPx);
    if (preview != null) _putImage(assetId, preview);
    final box = frame.fitAspect(widthPx / heightPx, fill: 0.6);
    _selectedId = editor.add(_zoneId, ImageElement(id: '', box: box, assetId: assetId));
    _changed();
  }

  /// Import déjà présent dans le document (reprise) : dimensions de l'original et copie
  /// allégée décodée si elle est disponible.
  void registerAsset(String assetId, AssetSize size, {ui.Image? preview}) {
    _assetSizes[assetId] = size;
    if (preview != null) _putImage(assetId, preview);
    _changed();
  }

  void _putImage(String assetId, ui.Image image) {
    final old = _images[assetId];
    if (old != null && !identical(old, image)) old.dispose();
    _images[assetId] = image;
  }

  /// Recadrage de l'image sélectionnée : la largeur et le centre sont gardés, la hauteur
  /// suit les proportions de la partie gardée (aucune déformation, Lot 07 §4).
  void setCrop(CropRect crop) {
    final id = _requireSelected();
    final e = selected;
    if (e is! ImageElement) throw const EditRefused('Sélectionnez une image.');
    final size = _assetSizes[e.assetId];
    if (size == null) throw const EditRefused('Image pas encore chargée.');
    final aspect = (crop.w * size.widthPx) / (crop.h * size.heightPx);
    final widthMm = frame.sizeMm(e.box).width;
    editor.update(
      _zoneId,
      id,
      (x) => (x as ImageElement)
          .copyWith(crop: crop)
          .copyWithBase(box: x.box.copyWith(h: frame.fromMmY(widthMm / aspect))),
    );
    _changed();
  }

  AssetSize? assetSize(String assetId) => _assetSizes[assetId];

  @override
  void dispose() {
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
    super.dispose();
  }

  ZoneIssue? issueOf(String elementId) {
    final list = issues.where((i) => i.elementId == elementId).toList();
    if (list.isEmpty) return null;
    return list.firstWhere((i) => i.severity == IssueSeverity.error, orElse: () => list.first);
  }

  void _changed() => notifyListeners();

  void selectZone(String id) {
    if (id == _zoneId) return;
    _zoneId = id;
    _selectedId = null;
    _changed();
  }

  void select(String? elementId) {
    if (_selectedId == elementId) return;
    _selectedId = elementId;
    _changed();
  }

  // --- Ajouts -----------------------------------------------------------------------
  void _ensureAllowed(ElementType type) {
    if (!currentZone.allows(type)) {
      throw EditRefused('Cette zone n\'accepte pas ${_typeLabel[type]}.');
    }
  }

  static const _typeLabel = {
    ElementType.text: 'de texte',
    ElementType.image: 'd\'image',
    ElementType.shape: 'de forme',
  };

  /// Taille de texte proposée à l'ajout : 12 % de la largeur sûre, entre 8 et 60 mm.
  double get defaultFontSizeMm => (frame.safeAreaMm.width * 0.12).clamp(8, 60).toDouble();

  /// Ajoute un texte centré, dimensionné d'après son contenu, et le sélectionne.
  void addText(TextElement text) {
    _ensureAllowed(ElementType.text);
    final placed = fitTextBox(text.copyWithBase(box: const Box(x: 0.5, y: 0.5, w: 0.1, h: 0.1)), frame);
    _selectedId = editor.add(_zoneId, _fitInside(placed));
    _changed();
  }

  /// Ajoute une forme centrée (40 % de la zone sûre) et la sélectionne.
  void addShape(ShapeKind kind) {
    _ensureAllowed(ElementType.shape);
    final box = frame.fitAspect(kind == ShapeKind.rectangle ? 1.5 : 1, fill: 0.4);
    _selectedId = editor.add(_zoneId, ShapeElement(id: '', box: box, shape: kind, fill: '#FF7A00'));
    _changed();
  }

  /// Réduit un élément trop grand pour la zone sûre (ex. long texte) : il entre en entier.
  DesignElement _fitInside(DesignElement e) {
    final b = frame.boundsOfMm(e.box), safe = frame.safeAreaMm;
    final factor = math.min(1.0, math.min(safe.width / b.width, safe.height / b.height));
    return factor < 1 ? scaleElement(e, factor) : e;
  }

  // --- Modifications de l'élément sélectionné -----------------------------------------
  String _requireSelected() {
    final id = _selectedId;
    if (id == null || selected == null) throw const EditRefused('Sélectionnez d\'abord un élément.');
    return id;
  }

  /// Remplace le texte sélectionné (contenu, police, taille…) ; sa boîte suit le contenu.
  void updateText(TextElement Function(TextElement) change) {
    final id = _requireSelected();
    editor.update(_zoneId, id, (e) => fitTextBox(change(e as TextElement), frame));
    _changed();
  }

  void updateShape(ShapeElement Function(ShapeElement) change) {
    final id = _requireSelected();
    editor.update(_zoneId, id, (e) => change(e as ShapeElement));
    _changed();
  }

  /// Outil « Couleur » : couleur d'un texte ou remplissage d'une forme.
  void setColor(String hex) {
    switch (selected) {
      case TextElement():
        updateText((t) => t.copyWith(color: hex));
      case ShapeElement():
        updateShape((s) => s.copyWith(fill: () => hex));
      case ImageElement():
        throw const EditRefused('La couleur d\'une image ne se modifie pas.');
      case null:
        throw const EditRefused('Sélectionnez un texte ou une forme pour changer sa couleur.');
    }
  }

  void duplicate() {
    _selectedId = editor.duplicate(_zoneId, _requireSelected());
    _changed();
  }

  void delete() {
    editor.delete(_zoneId, _requireSelected());
    _selectedId = null;
    _changed();
  }

  void center() {
    final id = _requireSelected();
    _checkEditable(selected!);
    editor.center(_zoneId, id);
    _changed();
  }

  void _checkEditable(DesignElement e) {
    if (!e.editable) throw const EditRefused('Cet élément fait partie du modèle et ne peut pas être modifié.');
    if (e.locked) throw const EditRefused('Cet élément est verrouillé.');
  }

  // --- Calques -------------------------------------------------------------------------
  void bringForward([String? id]) => _layer(() => editor.bringForward(_zoneId, id ?? _requireSelected()));
  void sendBackward([String? id]) => _layer(() => editor.sendBackward(_zoneId, id ?? _requireSelected()));
  void toggleVisible(String id) => _layer(() => editor.toggleVisible(_zoneId, id));
  void toggleLock([String? id]) => _layer(() => editor.toggleLock(_zoneId, id ?? _requireSelected()));

  /// Conception d'un modèle : fige l'élément sélectionné (le client ne pourra ni le modifier,
  /// ni le déplacer, ni le supprimer) ou le rend modifiable.
  void setEditable(bool editable) => _layer(() => editor.setEditable(_zoneId, _requireSelected(), editable));

  void _layer(void Function() op) {
    op();
    _changed();
  }

  // --- Annuler / rétablir --------------------------------------------------------------
  void undo() {
    if (editor.undo()) _afterHistory();
  }

  void redo() {
    if (editor.redo()) _afterHistory();
  }

  void _afterHistory() {
    if (selected == null) _selectedId = null;
    _changed();
  }

  // --- Gestes (aperçu à chaque image, une étape d'historique à la fin) ---------------------
  /// Démarre un geste sur l'élément sélectionné ; refusé s'il est figé ou verrouillé.
  void beginGesture(GestureMode mode) {
    final e = selected;
    if (e == null) return;
    _checkEditable(e);
    _mode = mode;
    _start = e;
  }

  /// Déplacement de [dxMm], [dyMm] depuis le début du geste, aimanté sur les repères.
  void dragBy(double dxMm, double dyMm) {
    final s = _start;
    if (s == null || _mode != GestureMode.move) return;
    final moved = s.box.copyWith(x: s.box.x + frame.fromMmX(dxMm), y: s.box.y + frame.fromMmY(dyMm));
    final snap = snapBox(moved, frame);
    _guides = snap.guides;
    _preview(s.copyWithBase(box: _clampCenter(snap.box)));
  }

  /// Mise à l'échelle de [factor] et rotation de [rotationDeg] depuis le début du geste.
  void transformBy({double factor = 1, double rotationDeg = 0}) {
    final s = _start;
    if (s == null || _mode == null || _mode == GestureMode.move) return;
    final f = _clampFactor(s, factor);
    var e = f == 1 ? s : scaleElement(s, f);
    if (rotationDeg != 0) {
      e = e.copyWithBase(box: e.box.copyWith(rotation: snapAngle(s.box.rotation + rotationDeg)));
    }
    _guides = const {};
    _preview(e);
  }

  void _preview(DesignElement next) {
    editor.previewElement(_zoneId, next);
    _changed();
  }

  void endGesture() {
    if (_mode == null) return;
    _mode = null;
    _start = null;
    _guides = const {};
    editor.commitGesture();
    _changed();
  }

  /// Taille comprise entre 5 mm (plus petit côté) et trois fois la zone (contrat JSON).
  double _clampFactor(DesignElement e, double factor) {
    final s = frame.sizeMm(e.box);
    final minF = 5 / math.min(s.width, s.height);
    final maxF = math.min(3 * frame.widthMm / s.width, 3 * frame.heightMm / s.height);
    return factor.clamp(math.min(minF, 1.0), math.max(maxF, 1.0)).toDouble();
  }

  /// Centre gardé dans [-0,5 ; 1,5] : un élément reste toujours atteignable au doigt.
  Box _clampCenter(Box b) => b.copyWith(x: b.x.clamp(-0.5, 1.5).toDouble(), y: b.y.clamp(-0.5, 1.5).toDouble());

  /// Élément visible le plus haut sous le point [mm] (repère de la zone), ou null.
  DesignElement? hitTest(Vec mm, {double toleranceMm = 0}) {
    for (final e in zone.elements.reversed) {
      if (!e.visible) continue;
      if (containsPoint(e.box, mm, toleranceMm: toleranceMm)) return e;
    }
    return null;
  }

  /// Vrai si [mm] est dans la boîte tournée (en mm), élargie de [toleranceMm].
  bool containsPoint(Box box, Vec mm, {double toleranceMm = 0}) {
    final c = Vec(frame.toMmX(box.x), frame.toMmY(box.y));
    final s = frame.sizeMm(box);
    final a = -box.rotation * math.pi / 180;
    final d = mm - c;
    final lx = d.x * math.cos(a) - d.y * math.sin(a);
    final ly = d.x * math.sin(a) + d.y * math.cos(a);
    return lx.abs() <= s.width / 2 + toleranceMm && ly.abs() <= s.height / 2 + toleranceMm;
  }
}
