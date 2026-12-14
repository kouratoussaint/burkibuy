import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;

import '../../../../design_system/tokens.g.dart';
import '../../domain/editor_fonts.dart';
import '../../domain/editor_palette.dart';

/// Rendu Flutter des éléments du document (ADR-003). Le rendu de production TypeScript
/// (lot 4.7) suivra les mêmes règles ; les tests de parité compareront les deux.

/// Marge intérieure d'un texte dans sa boîte, en fraction de la taille de police.
const textPaddingRatio = 0.08;

TextStyle elementTextStyle(engine.TextElement e, double fontSize) {
  final font = editorFont(e.fontFamily);
  return TextStyle(
    fontFamily: font.family,
    fontWeight: font.fontWeight(e.fontWeight),
    fontVariations: font.variations(e.fontWeight),
    fontSize: fontSize,
    height: e.lineHeight,
    color: colorFromHex(e.color),
  );
}

TextAlign _align(engine.TextAlign a) => switch (a) {
  engine.TextAlign.left => TextAlign.left,
  engine.TextAlign.center => TextAlign.center,
  engine.TextAlign.right => TextAlign.right,
};

TextPainter _layout(engine.TextElement e, double fontSize) {
  final painter = TextPainter(
    text: TextSpan(text: e.text, style: elementTextStyle(e, fontSize)),
    textAlign: _align(e.align),
    textDirection: TextDirection.ltr,
  )..layout();
  // Seconde mise en page à la largeur naturelle : l'alignement s'applique entre les lignes.
  return painter..layout(minWidth: painter.width, maxWidth: painter.width);
}

/// Taille naturelle (mm) d'un texte à sa taille de police, marge intérieure comprise :
/// sert à dimensionner sa boîte à l'ajout et après chaque modification.
({double width, double height}) measureTextMm(engine.TextElement e) {
  final p = _layout(e, e.fontSizeMm);
  final pad = e.fontSizeMm * textPaddingRatio * 2;
  final size = (width: p.width + pad, height: p.height + pad);
  p.dispose();
  return size;
}

/// Boîte d'un texte recalculée d'après son contenu (centre et rotation conservés).
engine.TextElement fitTextBox(engine.TextElement e, engine.ZoneFrame frame) {
  final s = measureTextMm(e);
  return e.copyWithBase(
    box: e.box.copyWith(w: math.max(s.width, 1) / frame.widthMm, h: math.max(s.height, 1) / frame.heightMm),
  );
}

/// Dessine [e] dans sa boîte, sur un canevas déjà ramené au repère de la zone
/// (origine en haut à gauche de la zone, [k] pixels par millimètre).
/// [imageOf] fournit la copie allégée décodée d'un import (null tant qu'elle n'est pas chargée).
void paintElement(
  Canvas canvas,
  engine.DesignElement e,
  engine.ZoneFrame frame,
  double k, {
  ui.Image? Function(String assetId)? imageOf,
}) {
  final c = Offset(frame.toMmX(e.box.x) * k, frame.toMmY(e.box.y) * k);
  final size = frame.sizeMm(e.box);
  final w = size.width * k, h = size.height * k;
  canvas
    ..save()
    ..translate(c.dx, c.dy)
    ..rotate(e.box.rotation * math.pi / 180);
  final rect = Rect.fromCenter(center: Offset.zero, width: w, height: h);
  switch (e) {
    case engine.TextElement():
      _paintText(canvas, e, rect, k);
    case engine.ShapeElement():
      _paintShape(canvas, e, rect, k);
    case engine.ImageElement():
      final image = imageOf?.call(e.assetId);
      if (image != null) {
        // Recadrage normalisé appliqué à la copie allégée ; transparence conservée.
        final c = e.crop;
        final src = Rect.fromLTWH(c.x * image.width, c.y * image.height, c.w * image.width, c.h * image.height);
        canvas.drawImageRect(image, src, rect, Paint()..filterQuality = FilterQuality.medium);
      } else {
        // Image pas encore chargée : emplacement neutre.
        canvas.drawRect(rect, Paint()..color = MmColors.border);
        final icon = TextPainter(
          text: TextSpan(
            text: String.fromCharCode(Icons.image_outlined.codePoint),
            style: TextStyle(
              fontFamily: Icons.image_outlined.fontFamily,
              package: Icons.image_outlined.fontPackage,
              fontSize: math.min(w, h) * 0.4,
              color: MmColors.disabled,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        icon.paint(canvas, Offset(-icon.width / 2, -icon.height / 2));
        icon.dispose();
      }
  }
  canvas.restore();
}

void _paintText(Canvas canvas, engine.TextElement e, Rect rect, double k) {
  // Taille maximale en mm, réduite pour tenir dans la boîte (ADR-003).
  var fontSize = e.fontSizeMm * k;
  var p = _layout(e, fontSize);
  final pad = fontSize * textPaddingRatio * 2;
  final ratio = math.min((rect.width - pad) / p.width, (rect.height - pad) / p.height);
  if (ratio < 1 && ratio > 0) {
    p.dispose();
    fontSize *= ratio;
    p = _layout(e, fontSize);
  }
  final dx = switch (e.align) {
    engine.TextAlign.left => rect.left + pad / 2,
    engine.TextAlign.center => -p.width / 2,
    engine.TextAlign.right => rect.right - pad / 2 - p.width,
  };
  p.paint(canvas, Offset(dx, -p.height / 2));
  p.dispose();
}

Path shapePath(engine.ShapeKind kind, Rect rect) => switch (kind) {
  engine.ShapeKind.rectangle => Path()..addRect(rect),
  engine.ShapeKind.ellipse => Path()..addOval(rect),
  engine.ShapeKind.triangle =>
    Path()
      ..moveTo(rect.center.dx, rect.top)
      ..lineTo(rect.right, rect.bottom)
      ..lineTo(rect.left, rect.bottom)
      ..close(),
};

void _paintShape(Canvas canvas, engine.ShapeElement e, Rect rect, double k) {
  final path = shapePath(e.shape, rect);
  if (e.fill != null) canvas.drawPath(path, Paint()..color = colorFromHex(e.fill!));
  if (e.stroke != null && e.strokeWidthMm > 0) {
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = e.strokeWidthMm * k
        ..strokeJoin = StrokeJoin.miter
        ..color = colorFromHex(e.stroke!),
    );
  }
}

/// Libellé d'un élément (liste des calques, lecteur d'écran).
String elementLabel(engine.DesignElement e) => switch (e) {
  engine.TextElement(:final text) => '« ${text.replaceAll('\n', ' ')} »',
  engine.ShapeElement(:final shape) => switch (shape) {
    engine.ShapeKind.rectangle => 'Rectangle',
    engine.ShapeKind.ellipse => 'Cercle / ellipse',
    engine.ShapeKind.triangle => 'Triangle',
  },
  engine.ImageElement() => 'Image',
};
