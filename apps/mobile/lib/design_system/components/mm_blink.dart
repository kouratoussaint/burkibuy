import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

/// Attire l'œil : pâlit puis revient, environ une fois par seconde, sans jamais disparaître (maquette L1-4, B98).
class MmBlink extends StatefulWidget {
  const MmBlink({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<MmBlink> createState() => _MmBlinkState();
}

class _MmBlinkState extends State<MmBlink> with SingleTickerProviderStateMixin {
  /// Une animation sans fin bloquerait les tests qui attendent la fin des mouvements.
  static final _inTests = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 550), value: 1);

  void _sync() {
    if (widget.enabled && !_inTests) {
      if (!_c.isAnimating) _c.repeat(reverse: true, min: .55, max: 1);
    } else {
      _c
        ..stop()
        ..value = 1;
    }
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(MmBlink old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled) _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _c, child: widget.child);
}
