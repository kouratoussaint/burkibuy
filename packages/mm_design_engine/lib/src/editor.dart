import 'dart:math' as math;

import 'document.dart';
import 'geometry.dart';

/// Raison d'un refus d'opération (affichée à l'utilisateur par l'éditeur).
class EditRefused implements Exception {
  const EditRefused(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Générateur d'identifiants d'éléments (remplaçable dans les tests).
typedef IdGenerator = String Function(ElementType type);

String _defaultId(ElementType type) {
  final r = math.Random.secure();
  final suffix = List.generate(8, (_) => r.nextInt(36).toRadixString(36)).join();
  return '${type.name}-$suffix';
}

/// Éditeur de document (Lot 07 §4) : opérations sur les éléments d'une zone,
/// calques, annuler/rétablir. Indépendant de l'interface (aucune dépendance Flutter).
///
/// Les gestes continus (glisser, pincer, tourner) passent par [preview] à chaque
/// image puis [commitGesture] à la fin : une seule étape dans l'historique.
class DesignEditor {
  DesignEditor(CreationDocument document, {this.historyLimit = 100, IdGenerator? newId})
    : _doc = document,
      _newId = newId ?? _defaultId;

  final int historyLimit;
  final IdGenerator _newId;
  CreationDocument _doc;
  final List<CreationDocument> _undo = [];
  final List<CreationDocument> _redo = [];
  CreationDocument? _gestureStart;
  int _revision = 0;

  CreationDocument get document => _doc;

  /// Augmente à chaque changement (sauvegarde automatique, rafraîchissement).
  int get revision => _revision;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  // --- Historique ---------------------------------------------------------------
  void _commit(CreationDocument next) {
    if (identical(next, _doc)) return;
    _undo.add(_gestureStart ?? _doc);
    if (_undo.length > historyLimit) _undo.removeAt(0);
    _redo.clear();
    _gestureStart = null;
    _doc = next;
    _revision++;
  }

  /// Applique un état intermédiaire de geste sans l'inscrire dans l'historique.
  void preview(CreationDocument Function(CreationDocument) change) {
    _gestureStart ??= _doc;
    _doc = change(_doc);
    _revision++;
  }

  /// Termine un geste : une seule étape d'historique depuis son début.
  void commitGesture() {
    final start = _gestureStart;
    if (start == null) return;
    final end = _doc;
    _doc = start;
    _gestureStart = start;
    _commit(end);
  }

  /// Annule un geste en cours (ex. appui long annulé).
  void cancelGesture() {
    if (_gestureStart == null) return;
    _doc = _gestureStart!;
    _gestureStart = null;
    _revision++;
  }

  bool undo() {
    if (_undo.isEmpty) return false;
    _redo.add(_doc);
    _doc = _undo.removeLast();
    _gestureStart = null;
    _revision++;
    return true;
  }

  bool redo() {
    if (_redo.isEmpty) return false;
    _undo.add(_doc);
    _doc = _redo.removeLast();
    _gestureStart = null;
    _revision++;
    return true;
  }

  // --- Accès ---------------------------------------------------------------------
  ZoneDesign _zone(String zoneId) {
    final z = _doc.zone(zoneId);
    if (z == null) throw const EditRefused('Zone introuvable.');
    return z;
  }

  DesignElement element(String zoneId, String elementId) {
    final e = _zone(zoneId).elements.where((e) => e.id == elementId).firstOrNull;
    if (e == null) throw const EditRefused('Élément introuvable.');
    return e;
  }

  CreationDocument _replace(String zoneId, List<DesignElement> elements) =>
      _doc.withZone(_zone(zoneId).withElements(elements));

  CreationDocument _mapElement(
    String zoneId,
    String elementId,
    DesignElement Function(DesignElement) change, {
    bool requireEditable = true,
  }) {
    final zone = _zone(zoneId);
    final i = zone.elements.indexWhere((e) => e.id == elementId);
    if (i < 0) throw const EditRefused('Élément introuvable.');
    final current = zone.elements[i];
    if (requireEditable && !current.editable) {
      throw const EditRefused('Cet élément fait partie du modèle et ne peut pas être modifié.');
    }
    if (requireEditable && current.locked) throw const EditRefused('Cet élément est verrouillé.');
    final list = [...zone.elements]..[i] = change(current);
    return _replace(zoneId, list);
  }

  // --- Opérations ----------------------------------------------------------------
  /// Ajoute un élément au-dessus des autres ; renvoie son identifiant.
  String add(String zoneId, DesignElement element) {
    final zone = _zone(zoneId);
    if (zone.elements.length >= 200) throw const EditRefused('200 éléments au maximum par zone.');
    final id = zone.elements.any((e) => e.id == element.id) || element.id.isEmpty ? _newId(element.type) : element.id;
    _commit(_replace(zoneId, [...zone.elements, element.copyWithBase(id: id)]));
    return id;
  }

  /// Remplace un élément (édition de texte, couleur, police…).
  void update(String zoneId, String elementId, DesignElement Function(DesignElement) change) =>
      _commit(_mapElement(zoneId, elementId, change));

  void setBox(String zoneId, String elementId, Box box) =>
      _commit(_mapElement(zoneId, elementId, (e) => e.copyWithBase(box: box)));

  /// Déplacement en millimètres (dx, dy).
  void moveMm(String zoneId, String elementId, double dxMm, double dyMm) {
    final f = _zone(zoneId).frame;
    _commit(
      _mapElement(
        zoneId,
        elementId,
        (e) => e.copyWithBase(
          box: e.box.copyWith(x: e.box.x + f.fromMmX(dxMm), y: e.box.y + f.fromMmY(dyMm)),
        ),
      ),
    );
  }

  /// Agrandit ou réduit en gardant les proportions physiques (même facteur sur les deux axes) ;
  /// la taille du texte et l'épaisseur du contour suivent (voir [scaleElement]).
  void scale(String zoneId, String elementId, double factor) {
    if (factor <= 0 || !factor.isFinite) throw const EditRefused('Facteur d\'échelle invalide.');
    _commit(_mapElement(zoneId, elementId, (e) => scaleElement(e, factor)));
  }

  /// État intermédiaire d'un geste sur un élément (glisser, pincer, tourner) : l'élément
  /// [next] remplace celui de même identifiant, sans entrée d'historique ; terminer par
  /// [commitGesture] ou [cancelGesture]. Refusé sur un élément figé ou verrouillé.
  void previewElement(String zoneId, DesignElement next) => preview((_) => _mapElement(zoneId, next.id, (_) => next));

  /// Rotation absolue (degrés), aimantée sur les multiples de 45° à [snap] degrés près.
  void rotate(String zoneId, String elementId, double degrees, {double snap = 3}) => _commit(
    _mapElement(
      zoneId,
      elementId,
      (e) => e.copyWithBase(
        box: e.box.copyWith(rotation: snapAngle(degrees, tolerance: snap)),
      ),
    ),
  );

  /// Centre l'élément dans la zone (horizontalement, verticalement ou les deux).
  void center(String zoneId, String elementId, {bool horizontally = true, bool vertically = true}) => _commit(
    _mapElement(
      zoneId,
      elementId,
      (e) => e.copyWithBase(
        box: e.box.copyWith(x: horizontally ? 0.5 : null, y: vertically ? 0.5 : null),
      ),
    ),
  );

  /// Duplique l'élément, décalé de [offsetMm], au-dessus de l'original ; renvoie le nouvel identifiant.
  String duplicate(String zoneId, String elementId, {double offsetMm = 5}) {
    final zone = _zone(zoneId);
    final source = element(zoneId, elementId);
    if (!source.editable) throw const EditRefused('Cet élément fait partie du modèle et ne peut pas être dupliqué.');
    final f = zone.frame;
    final id = _newId(source.type);
    final copy = source.copyWithBase(
      id: id,
      locked: false,
      box: source.box.copyWith(x: source.box.x + f.fromMmX(offsetMm), y: source.box.y + f.fromMmY(offsetMm)),
    );
    final i = zone.elements.indexWhere((e) => e.id == elementId);
    _commit(_replace(zoneId, [...zone.elements]..insert(i + 1, copy)));
    return id;
  }

  void delete(String zoneId, String elementId) {
    final e = element(zoneId, elementId);
    if (!e.editable) throw const EditRefused('Cet élément fait partie du modèle et ne peut pas être supprimé.');
    if (e.locked) throw const EditRefused('Déverrouillez l\'élément pour le supprimer.');
    _commit(_replace(zoneId, _zone(zoneId).elements.where((x) => x.id != elementId).toList()));
  }

  // --- Calques -------------------------------------------------------------------
  void _moveLayer(String zoneId, String elementId, int Function(int index, int last) target) {
    final list = [..._zone(zoneId).elements];
    final i = list.indexWhere((e) => e.id == elementId);
    if (i < 0) throw const EditRefused('Élément introuvable.');
    final j = target(i, list.length - 1).clamp(0, list.length - 1);
    if (i == j) return;
    final e = list.removeAt(i);
    list.insert(j, e);
    _commit(_replace(zoneId, list));
  }

  void bringForward(String zoneId, String elementId) => _moveLayer(zoneId, elementId, (i, _) => i + 1);
  void sendBackward(String zoneId, String elementId) => _moveLayer(zoneId, elementId, (i, _) => i - 1);
  void bringToFront(String zoneId, String elementId) => _moveLayer(zoneId, elementId, (_, last) => last);
  void sendToBack(String zoneId, String elementId) => _moveLayer(zoneId, elementId, (_, _) => 0);

  /// Visibilité : autorisée aussi sur un élément verrouillé (pas sur un élément figé du modèle).
  void toggleVisible(String zoneId, String elementId) {
    final e = element(zoneId, elementId);
    if (!e.editable) throw const EditRefused('Cet élément fait partie du modèle.');
    _commit(_mapElement(zoneId, elementId, (x) => x.copyWithBase(visible: !x.visible), requireEditable: false));
  }

  /// Conception d'un modèle (équipe, lot 4.6) : rend un élément modifiable par le client ou
  /// le fige. Un élément figé ne peut être ni modifié, ni déplacé, ni supprimé dans une
  /// création issue du modèle (Lot 07 §5) ; le serveur le vérifie aussi.
  void setEditable(String zoneId, String elementId, bool editable) => _commit(
    _mapElement(zoneId, elementId, (x) => x.copyWithBase(editable: editable, locked: false), requireEditable: false),
  );

  void toggleLock(String zoneId, String elementId) {
    final e = element(zoneId, elementId);
    if (!e.editable) throw const EditRefused('Cet élément fait partie du modèle.');
    _commit(_mapElement(zoneId, elementId, (x) => x.copyWithBase(locked: !x.locked), requireEditable: false));
  }
}

/// Élément agrandi ou réduit de [factor] autour de son centre : boîte, taille du texte
/// (le texte grandit avec sa boîte) et épaisseur du contour des formes.
DesignElement scaleElement(DesignElement e, double factor) {
  final box = e.box.copyWith(w: e.box.w * factor, h: e.box.h * factor);
  return switch (e) {
    TextElement() => e.copyWith(fontSizeMm: e.fontSizeMm * factor).copyWithBase(box: box),
    ShapeElement() => e.copyWith(strokeWidthMm: e.strokeWidthMm * factor).copyWithBase(box: box),
    ImageElement() => e.copyWithBase(box: box),
  };
}

/// Aimantation de l'angle sur 0, ±45, ±90, ±135, 180 à [tolerance] degrés près.
double snapAngle(double degrees, {double tolerance = 3}) {
  final a = normalizeAngle(degrees);
  final nearest = (a / 45).round() * 45.0;
  final snapped = (a - nearest).abs() <= tolerance ? nearest : a;
  return normalizeAngle(snapped);
}
