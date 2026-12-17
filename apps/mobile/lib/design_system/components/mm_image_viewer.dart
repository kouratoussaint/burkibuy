import 'package:material_ui/material_ui.dart';

/// Lecteur d'image interne (captures de paiement, justificatifs) : plein écran sombre, pincer pour zoomer, double
/// toucher pour agrandir ou revenir, rotation par quart de tour. L'image ne quitte jamais l'application.
Future<void> showMmImageViewer(BuildContext context, {required String url, required String title}) =>
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.black,
        transitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, _, _) => MmImageViewer(url: url, title: title),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
      ),
    );

class MmImageViewer extends StatefulWidget {
  const MmImageViewer({super.key, required this.url, required this.title});

  final String url;
  final String title;

  @override
  State<MmImageViewer> createState() => _MmImageViewerState();
}

class _MmImageViewerState extends State<MmImageViewer> with SingleTickerProviderStateMixin {
  final _t = TransformationController();
  late final _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  Animation<Matrix4>? _zoom;
  int _turns = 0;
  TapDownDetails? _tap;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      if (_zoom != null) _t.value = _zoom!.value;
    });
  }

  @override
  void dispose() {
    _anim.dispose();
    _t.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    final zoomed = _t.value.getMaxScaleOnAxis() > 1.05;
    final p = _tap?.localPosition ?? Offset.zero;
    final end = zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(-p.dx * 1.5, -p.dy * 1.5, 0, 1)
            ..scaleByDouble(2.5, 2.5, 1, 1));
    _zoom = Matrix4Tween(begin: _t.value, end: end).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    _anim.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text(widget.title, style: const TextStyle(fontSize: 16)),
      leading: IconButton(
        key: const ValueKey('viewer-close'),
        tooltip: 'Fermer',
        icon: const Icon(Icons.close),
        onPressed: () => Navigator.of(context).pop(),
      ),
      actions: [
        IconButton(
          key: const ValueKey('viewer-rotate'),
          tooltip: 'Tourner',
          icon: const Icon(Icons.rotate_right),
          onPressed: () => setState(() => _turns = (_turns + 1) % 4),
        ),
        IconButton(
          tooltip: 'Taille d’origine',
          icon: const Icon(Icons.fit_screen_outlined),
          onPressed: () => setState(() {
            _turns = 0;
            _t.value = Matrix4.identity();
          }),
        ),
      ],
    ),
    body: GestureDetector(
      onDoubleTapDown: (d) => _tap = d,
      onDoubleTap: _toggleZoom,
      child: InteractiveViewer(
        transformationController: _t,
        minScale: 1,
        maxScale: 6,
        child: Center(
          child: RotatedBox(
            quarterTurns: _turns,
            child: Image.network(
              widget.url,
              key: const ValueKey('viewer-image'),
              fit: BoxFit.contain,
              semanticLabel: widget.title,
              loadingBuilder: (_, child, p) =>
                  p == null ? child : const CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
              errorBuilder: (_, _, _) => const Text('Image indisponible.', style: TextStyle(color: Colors.white)),
            ),
          ),
        ),
      ),
    ),
  );
}
