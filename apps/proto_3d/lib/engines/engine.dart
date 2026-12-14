import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

/// Candidats mesurés (ADR-004, protocole 6.6).
enum EngineKind {
  modelViewer('model_viewer_plus', 'model_viewer_plus (WebView)'),
  thermion('thermion', 'Thermion (Filament natif)');

  const EngineKind(this.id, this.label);

  final String id;
  final String label;
}

/// Fluidité pendant une rotation automatique (90°/s).
class FpsSample {
  const FpsSample({required this.frames, required this.elapsedMs, required this.worstFrameMs, required this.method});

  final int frames;
  final double elapsedMs;
  final double worstFrameMs;

  /// Comment les images ont été comptées (les deux moteurs ne se mesurent pas de la même façon).
  final String method;

  double get fps => elapsedMs <= 0 ? 0 : frames * 1000 / elapsedMs;

  Map<String, Object?> toJson() => {
    'images_par_seconde': (fps * 10).roundToDouble() / 10,
    'images': frames,
    'duree_ms': elapsedMs.round(),
    'pire_image_ms': (worstFrameMs * 10).roundToDouble() / 10,
    'methode': method,
  };
}

/// Ce que le banc de mesure demande à chaque moteur, une fois le modèle affiché.
abstract class EngineController {
  EngineKind get kind;

  /// Format attendu par [applyTexture] : PNG (WebView) ou RGBA brut (Thermion).
  bool get wantsPng;

  /// Fait tourner le modèle pendant [duration] et compte les images affichées.
  Future<FpsSample> measureRotation(Duration duration);

  /// Applique la texture du dessin ; se termine quand elle est à l'écran
  /// (deux images dessinées après l'application).
  Future<void> applyTexture(Uint8List bytes, int width, int height);

  /// Informations propres au moteur (version WebView, etc.).
  Map<String, Object?> get details;
}

/// Vue 3D d'un moteur. [onReady] est appelé quand le modèle est visible (première image
/// dessinée après chargement) ; [onError] si le chargement échoue.
typedef EngineViewBuilder = Widget Function({
  required ValueChanged<EngineController> onReady,
  required ValueChanged<Object> onError,
});
