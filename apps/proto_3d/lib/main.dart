import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'engines/engine.dart';
import 'engines/thermion_entry.dart' show thermionAvailable;
import 'harness/protocol.dart';
import 'harness/results_store.dart';
import 'harness/system_probe.dart';
import 'pages/measure_page.dart';

/// MON MOOD. — prototype 3D (jalon 5, lot 5.1, protocole 6.6, ADR-004).
///
/// Outil de mesure interne : ce n'est pas l'interface de l'application MON MOOD. et le
/// tee-shirt affiché est un modèle de mesure généré (tool/generate_tshirt.py), pas le visuel
/// final. Il compare les candidats 3D dans les mêmes conditions sur les téléphones de référence.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final store = ResultsStore();
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    store.recordError(details.exception, details.stack);
    previous?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    store.recordError(error, stack);
    return false;
  };
  runApp(ProtoApp(store: store));
}

class ProtoApp extends StatelessWidget {
  const ProtoApp({super.key, required this.store, this.device});

  final ResultsStore store;
  final DeviceDescription? device;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MM Proto 3D',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF424242), useMaterial3: true),
      home: HomePage(store: store, device: device),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.store, this.device});

  final ResultsStore store;
  final DeviceDescription? device;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  DeviceDescription? _device;
  var _settings = const ProtocolSettings();

  double? get _refreshRate {
    final displays = PlatformDispatcher.instance.displays;
    return displays.isEmpty ? null : displays.first.refreshRate;
  }

  @override
  void initState() {
    super.initState();
    _device = widget.device;
    widget.store.addListener(_changed);
    unawaited(widget.store.load());
    if (_device == null) {
      unawaited(DeviceDescription.read().then((d) => mounted ? setState(() => _device = d) : null));
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  String? _unavailable(EngineKind kind) {
    if (kind != EngineKind.thermion) return null;
    if (!thermionAvailable) return 'Absent de cette version 32 bits.';
    if (_device != null && !_device!.isArm64) return 'Thermion exige un processus arm64 (ici : ${_device!.abi}).';
    return null;
  }

  Future<void> _open(EngineKind kind, {bool soak = false}) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MeasurePage(kind: kind, settings: _settings, store: widget.store, soak: soak),
    ),
  );

  Future<void> _copy() async {
    final device = _device;
    if (device == null) return;
    await Clipboard.setData(ClipboardData(text: widget.store.export(device, refreshRate: _refreshRate)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Résultats copiés : colle-les dans la discussion.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final device = _device;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('MON MOOD. — prototype 3D')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Outil de mesure interne (lot 5.1). Le tee-shirt est un modèle de mesure, pas le visuel final.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: device == null
                  ? const Text('Lecture de l’appareil…')
                  : Text(
                      '${device.model} · Android ${device.androidVersion} (SDK ${device.sdkInt})\n'
                      'Processus : ${device.abi} · ${device.cpuCount} cœurs · '
                      '${device.totalMemoryMb == null ? '?' : (device.totalMemoryMb! / 1024).toStringAsFixed(1)} Go · '
                      'écran ${_refreshRate?.round() ?? '?'} Hz',
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Text('Taille de texture', style: text.titleSmall),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1024, label: Text('1024 × 512')),
              ButtonSegment(value: 2048, label: Text('2048 × 1024')),
            ],
            selected: {_settings.textureWidth},
            onSelectionChanged: (s) => setState(
              () => _settings = ProtocolSettings(textureWidth: s.first, flipThermion: _settings.flipThermion),
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Retourner la texture Thermion'),
            subtitle: const Text('À activer seulement si « ESSAI » apparaît à l’envers sur Thermion.'),
            value: _settings.flipThermion,
            onChanged: (v) =>
                setState(() => _settings = ProtocolSettings(textureWidth: _settings.textureWidth, flipThermion: v)),
          ),
          const Divider(),
          for (final kind in EngineKind.values) _EngineTile(kind: kind, unavailable: _unavailable(kind), open: _open),
          const Divider(),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Résultats enregistrés : ${widget.store.runs.length}'),
            subtitle: const Text('Gardés sur le téléphone, même après fermeture.'),
          ),
          FilledButton.icon(
            onPressed: device == null || widget.store.runs.isEmpty ? null : _copy,
            icon: const Icon(Icons.copy),
            label: const Text('Copier les résultats'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: widget.store.runs.isEmpty ? null : widget.store.clear,
            child: const Text('Effacer les résultats'),
          ),
        ],
      ),
    );
  }
}

class _EngineTile extends StatelessWidget {
  const _EngineTile({required this.kind, required this.unavailable, required this.open});

  final EngineKind kind;
  final String? unavailable;
  final Future<void> Function(EngineKind kind, {bool soak}) open;

  @override
  Widget build(BuildContext context) {
    final enabled = unavailable == null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(kind.label, style: Theme.of(context).textTheme.titleMedium),
          if (unavailable != null) Text(unavailable!, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonal(
                onPressed: enabled ? () => open(kind) : null,
                child: const Text('Mesure complète (≈ 1 min)'),
              ),
              OutlinedButton(
                onPressed: enabled ? () => open(kind, soak: true) : null,
                child: const Text('Endurance 30 min'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
