import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../design_system/tokens.g.dart';

/// Vue 3D d'un article (ADR-004 : model_viewer_plus, composant web `<model-viewer>` dans la
/// WebView du téléphone). Le modèle est un fichier GLB embarqué ; [texture] (PNG) est posée sur
/// le matériau « impression » dès que le modèle est chargé, puis à chaque changement.
class Model3dView extends StatefulWidget {
  const Model3dView({super.key, required this.src, required this.texture, required this.onError});

  /// Fichier GLB : chemin d'asset (modèle provisoire) ou URL https (modèle de l'atelier).
  final String src;

  /// Texture de la création (null : en cours de préparation).
  final Uint8List? texture;
  final ValueChanged<Object> onError;

  @override
  State<Model3dView> createState() => _Model3dViewState();
}

// Messages vers Flutter par le canal « BurkiBuy ». La texture n'est montrée qu'une fois posée,
// pour ne jamais afficher l'article sans la création.
const _script = r'''
(function () {
  const mv = document.getElementById('mm3d');
  const post = (o) => BurkiBuy.postMessage(JSON.stringify(o));
  const afterFrames = (n, cb) => (n <= 0 ? cb() : requestAnimationFrame(() => afterFrames(n - 1, cb)));
  mv.addEventListener('load', () => post({ type: 'ready' }));
  mv.addEventListener('error', () => post({ type: 'error', message: 'chargement du modèle' }));
  let current = null;
  window.mmTexture = async function (id, url) {
    try {
      const texture = await mv.createTexture(url);
      for (const m of mv.model.materials) {
        if (m.name === 'impression') m.pbrMetallicRoughness.baseColorTexture.setTexture(texture);
      }
      if (current && current.source && current.source.texture && current.source.texture.dispose) {
        current.source.texture.dispose();
      }
      current = texture;
      afterFrames(2, () => post({ type: 'texture', id }));
    } catch (e) {
      post({ type: 'error', message: String(e) });
    }
  };
})();
''';

class _Model3dViewState extends State<Model3dView> {
  WebViewController? _web;
  bool _loaded = false;
  bool _textured = false;
  int _sent = 0;
  Timer? _timeout;

  @override
  void initState() {
    super.initState();
    // Modèle ou texture qui n'arrive pas : on revient à l'aperçu 2D.
    // (60 s : le fichier de l'atelier se télécharge, parfois sur réseau mobile lent.)
    _timeout = Timer(const Duration(seconds: 60), () {
      if (!_textured) widget.onError(TimeoutException('Aperçu 3D trop long à charger'));
    });
  }

  @override
  void didUpdateWidget(Model3dView old) {
    super.didUpdateWidget(old);
    if (old.texture != widget.texture) unawaited(_push());
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  void _onMessage(JavaScriptMessage message) {
    final data = jsonDecode(message.message) as Map<String, dynamic>;
    switch (data['type']) {
      case 'ready':
        _loaded = true;
        unawaited(_push());
      case 'texture':
        if (data['id'] == _sent && mounted) {
          _timeout?.cancel();
          setState(() => _textured = true);
        }
      case 'error':
        _timeout?.cancel();
        widget.onError(StateError('Aperçu 3D : ${data['message']}'));
    }
  }

  Future<void> _push() async {
    final png = widget.texture;
    final web = _web;
    if (!_loaded || png == null || web == null) return;
    final id = ++_sent;
    await web.runJavaScript('mmTexture($id, "data:image/png;base64,${base64Encode(png)}")');
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ModelViewer(
          id: 'mm3d',
          src: widget.src,
          backgroundColor: MmColors.tile,
          cameraControls: true,
          disablePan: true,
          disableZoom: false,
          autoRotate: false,
          shadowIntensity: 0.6,
          loading: Loading.eager,
          interactionPrompt: InteractionPrompt.none,
          relatedJs: _script,
          javascriptChannels: {JavascriptChannel('BurkiBuy', onMessageReceived: _onMessage)},
          onWebViewCreated: (controller) => _web = controller,
        ),
        if (!_textured)
          const ColoredBox(
            color: MmColors.tile,
            child: Center(child: CircularProgressIndicator(color: MmColors.primary)),
          ),
      ],
    );
  }
}
