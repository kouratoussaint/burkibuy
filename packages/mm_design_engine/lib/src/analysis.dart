import 'document.dart';
import 'geometry.dart';

enum IssueSeverity { warning, error }

enum IssueKind {
  /// Élément entièrement hors de la zone : il ne serait pas imprimé.
  outsideZone,

  /// Élément qui déborde de la zone : la partie hors zone serait coupée.
  overflowsZone,

  /// Élément dans la zone mais hors de la marge de sécurité.
  outsideSafeArea,

  /// Résolution effective d'une image sous le seuil fourni par l'atelier.
  lowResolution,
}

/// Avertissement de zone (Lot 07 §4 : ne pas dépasser les contraintes sans avertissement).
class ZoneIssue {
  const ZoneIssue({
    required this.zoneId,
    required this.elementId,
    required this.kind,
    required this.severity,
    required this.message,
  });

  final String zoneId;
  final String elementId;
  final IssueKind kind;
  final IssueSeverity severity;
  final String message;

  @override
  String toString() => '[$severity] $elementId : $message';
}

/// Dimensions en pixels d'une image source (table assets), pour la résolution effective.
typedef AssetSize = ({int widthPx, int heightPx});

/// Résolution effective (points par pouce) d'une image à sa taille d'impression :
/// pixels du recadrage / pouces imprimés, sur l'axe le moins favorable.
double effectiveDpi(ImageElement image, ZoneFrame frame, AssetSize asset) {
  final size = frame.sizeMm(image.box);
  final pxW = asset.widthPx * image.crop.w, pxH = asset.heightPx * image.crop.h;
  final dpiW = pxW / (size.width / 25.4), dpiH = pxH / (size.height / 25.4);
  return dpiW < dpiH ? dpiW : dpiH;
}

/// Contrôle des éléments visibles d'une zone.
///
/// [minDpi] : seuil de résolution fourni par l'atelier selon la machine réelle ; null =
/// aucun contrôle (Lot 07 §9 : ne pas inventer de DPI universel). [assets] : tailles
/// des images sources, nécessaires à ce contrôle.
List<ZoneIssue> checkZone(ZoneDesign zone, {double? minDpi, Map<String, AssetSize> assets = const {}}) {
  final frame = zone.frame;
  final issues = <ZoneIssue>[];
  for (final e in zone.elements.where((e) => e.visible)) {
    final b = frame.boundsOfMm(e.box);
    void add(IssueKind kind, IssueSeverity sev, String msg) =>
        issues.add(ZoneIssue(zoneId: zone.zoneId, elementId: e.id, kind: kind, severity: sev, message: msg));
    if (!b.overlaps(frame.boundsMm)) {
      add(IssueKind.outsideZone, IssueSeverity.error, 'L\'élément est en dehors de la zone imprimable.');
    } else if (!b.within(frame.boundsMm)) {
      add(
        IssueKind.overflowsZone,
        IssueSeverity.error,
        'L\'élément dépasse de la zone imprimable : la partie qui dépasse sera coupée.',
      );
    } else if (zone.safeMarginMm > 0 && !b.within(frame.safeAreaMm)) {
      add(
        IssueKind.outsideSafeArea,
        IssueSeverity.warning,
        'L\'élément est très près du bord : il risque d\'être rogné.',
      );
    }
    if (e is ImageElement && minDpi != null) {
      final asset = assets[e.assetId];
      if (asset != null) {
        final dpi = effectiveDpi(e, frame, asset);
        if (dpi < minDpi) {
          add(
            IssueKind.lowResolution,
            IssueSeverity.warning,
            'Image peu nette à cette taille (${dpi.round()} ppp pour ${minDpi.round()} recommandés) : réduisez-la ou utilisez une image plus grande.',
          );
        }
      }
    }
  }
  return issues;
}

/// Métriques d'une zone, utiles au contrôle et au devis. Le serveur les recalcule
/// lui-même (ADR-003) : ces valeurs servent à l'affichage dans l'éditeur.
class ZoneMetrics {
  const ZoneMetrics({
    required this.zoneId,
    required this.elementCount,
    required this.countsByType,
    required this.colors,
    this.bboxMm,
  });

  final String zoneId;
  final int elementCount;
  final Map<ElementType, int> countsByType;

  /// Couleurs explicites (textes et formes) ; les couleurs des images ne sont pas comptées.
  final Set<String> colors;

  /// Rectangle englobant du design dans la zone (rogné à la zone), null si vide.
  final Rect? bboxMm;

  double get bboxAreaMm2 => bboxMm == null ? 0 : bboxMm!.width * bboxMm!.height;
}

ZoneMetrics zoneMetrics(ZoneDesign zone) {
  final frame = zone.frame;
  final visible = zone.elements.where((e) => e.visible).toList();
  Rect? bbox;
  final colors = <String>{};
  final counts = {for (final t in ElementType.values) t: 0};
  for (final e in visible) {
    counts[e.type] = counts[e.type]! + 1;
    final b = frame.boundsOfMm(e.box);
    if (b.overlaps(frame.boundsMm)) {
      final clipped = Rect(
        b.left.clamp(0, frame.widthMm),
        b.top.clamp(0, frame.heightMm),
        b.right.clamp(0, frame.widthMm),
        b.bottom.clamp(0, frame.heightMm),
      );
      bbox = bbox == null ? clipped : bbox.union(clipped);
    }
    switch (e) {
      case TextElement(:final color):
        colors.add(color);
      case ShapeElement(:final fill, :final stroke, :final strokeWidthMm):
        if (fill != null) colors.add(fill);
        if (stroke != null && strokeWidthMm > 0) colors.add(stroke);
      case ImageElement():
        break;
    }
  }
  return ZoneMetrics(
    zoneId: zone.zoneId,
    elementCount: visible.length,
    countsByType: counts,
    colors: colors,
    bboxMm: bbox,
  );
}
