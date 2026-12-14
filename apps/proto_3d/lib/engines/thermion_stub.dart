import 'package:material_ui/material_ui.dart';

import 'engine.dart';

/// Thermion n'est pas inclus dans cette version (APK 32 bits).
const thermionAvailable = false;

class ThermionEngineView extends StatelessWidget {
  const ThermionEngineView({super.key, required this.onReady, required this.onError});

  final ValueChanged<EngineController> onReady;
  final ValueChanged<Object> onError;

  @override
  Widget build(BuildContext context) => const Center(child: Text('Thermion absent de la version 32 bits.'));
}
