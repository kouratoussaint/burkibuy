import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../engines/engine.dart';
import '../engines/model_viewer_engine.dart';
import '../engines/thermion_entry.dart';
import '../harness/protocol.dart';
import '../harness/results_store.dart';
import '../harness/system_probe.dart';

/// Écran de mesure d'un moteur : la vue 3D occupe le haut, l'état du protocole le bas.
/// Le chronomètre de chargement démarre avant la création de la vue.
class MeasurePage extends StatefulWidget {
  const MeasurePage({super.key, required this.kind, required this.settings, required this.store, this.soak = false});

  final EngineKind kind;
  final ProtocolSettings settings;
  final ResultsStore store;
  final bool soak;

  @override
  State<MeasurePage> createState() => _MeasurePageState();
}

class _MeasurePageState extends State<MeasurePage> {
  /// Moteurs déjà lancés dans ce processus : le premier chargement (à froid) initialise la
  /// WebView ou Filament, les suivants (à chaud) non. Pour comparer, faire chaque mesure
  /// complète juste après avoir relancé l'application.
  static final Set<EngineKind> _started = {};
  late final bool _warm;
  // Créés dans initState, pas à la première utilisation : le chronomètre de chargement et le
  // relevé mémoire « avant » doivent partir à l'ouverture de l'écran (sinon chargement = 0 ms).
  late final FullRun _full;
  late final SoakRun _soakRun;
  late final AppLifecycleListener _lifecycle;
  String _status = 'Chargement du modèle…';
  Map<String, Object?>? _result;
  bool _running = true;

  @override
  void initState() {
    super.initState();
    _full = FullRun(widget.kind, widget.settings, MemorySnapshot.take());
    _soakRun = SoakRun(widget.kind, widget.settings, widget.store);
    _warm = !_started.add(widget.kind);
    unawaited(
      widget.store.writeSoakProgress({
        'type': widget.soak ? 'endurance' : 'mesure_complete',
        'moteur': widget.kind.id,
        'date': DateTime.now().toIso8601String(),
        'statut': 'en_cours',
        'etape': 'chargement du moteur',
        'chargement_a_chaud': _warm,
      }),
    );
    // Passage en arrière-plan (autre application, écran éteint) : signalé dans les résultats,
    // car les mesures de ce moment-là ne sont pas représentatives.
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _full.backgrounded++;
        _soakRun.backgrounded++;
        widget.store.setForeground(false);
      },
      onShow: () => widget.store.setForeground(true),
    );
    if (widget.soak) unawaited(WakelockPlus.enable());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _soakRun.cancelled = true; // l'endurance se termine proprement (statut « arretee »)
    if (!widget.soak && _running) {
      // Mesure complète quittée avant la fin : ce n'est pas un arrêt de l'application.
      _running = false;
      unawaited(widget.store.endSoak());
    }
    if (widget.soak) unawaited(WakelockPlus.disable());
    super.dispose();
  }

  void _setStatus(String status) {
    if (!widget.soak) unawaited(widget.store.updateProgress({'etape': status}));
    if (mounted) setState(() => _status = status);
  }

  Future<void> _onReady(EngineController engine) async {
    _full.load.stop(); // aussi en endurance (sinon le chargement valait toute la session)
    Map<String, Object?> result;
    if (widget.soak) {
      _setStatus('Modèle affiché en ${_full.load.elapsedMilliseconds} ms. Endurance…');
      result = await _soakRun.run(engine, _setStatus);
      result['chargement_ms'] = _full.load.elapsedMilliseconds;
    } else {
      try {
        result = await _full.run(engine, _setStatus);
      } on Object catch (error) {
        result = _full.failure(error);
      }
    }
    await _finish(result);
  }

  Future<void> _onError(Object error) async {
    if (!_running) return;
    await _finish(widget.soak ? {..._full.failure(error), 'type': 'endurance'} : _full.failure(error));
  }

  Future<void> _finish(Map<String, Object?> result) async {
    if (!_running) return;
    _running = false;
    result['chargement_a_chaud'] = _warm;
    await widget.store.endSoak();
    await widget.store.add(result);
    if (!mounted) return;
    setState(() {
      _result = result;
      _status = result['statut'] == 'echec' ? 'Échec' : 'Terminé — tu peux manipuler le modèle.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final view = switch (widget.kind) {
      EngineKind.modelViewer => ModelViewerEngineView(onReady: _onReady, onError: _onError),
      EngineKind.thermion => ThermionEngineView(onReady: _onReady, onError: _onError),
    };
    return Scaffold(
      appBar: AppBar(title: Text(widget.soak ? 'Endurance — ${widget.kind.label}' : widget.kind.label)),
      body: Column(
        children: [
          Expanded(flex: 3, child: view),
          Expanded(
            flex: 2,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    if (_running) ...[
                      const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 12),
                    ],
                    Expanded(child: Text(_status, style: Theme.of(context).textTheme.titleMedium)),
                  ],
                ),
                if (_running && widget.soak)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: OutlinedButton(
                      onPressed: () => _soakRun.cancelled = true,
                      child: const Text("Arrêter l'endurance (garde les relevés)"),
                    ),
                  ),
                if (_result case final result?) ...[
                  const SizedBox(height: 12),
                  SelectableText(
                    const JsonEncoder.withIndent('  ').convert(_summary(result)),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Map<String, Object?> _summary(Map<String, Object?> r) {
    if (r['type'] == 'endurance') {
      return {
        'statut': r['statut'],
        'duree_min': r['duree_reelle_min'],
        'cycles': r['cycles'],
        'erreurs': r['erreurs'],
        'passages_arriere_plan': r['passages_arriere_plan'],
        'medianes_hors_arriere_plan': r['medianes_hors_arriere_plan'],
        'bilan': r['bilan'],
      };
    }
    return {
      'statut': r['statut'],
      if (r['erreur'] != null) 'erreur': r['erreur'],
      'chargement_ms': r['chargement_ms'],
      'chargement_a_chaud': r['chargement_a_chaud'],
      'rotation': r['rotation'],
      'synchronisation_2d_3d': r['synchronisation_2d_3d'],
      'memoire': switch (r['memoire']) {
        final Map<String, Object?> m => {
          'apres_mesures': m['apres_mesures'],
          'hausse_rss_mo': m['hausse_rss_mo'],
          'baisse_memoire_appareil_mo': m['baisse_memoire_appareil_mo'],
        },
        _ => null,
      },
    };
  }
}
