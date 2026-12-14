import 'dart:async';
import 'dart:math' as math;

import '../engines/engine.dart';
import 'design_texture.dart';
import 'results_store.dart';
import 'system_probe.dart';

/// Réglages communs aux deux moteurs, pour des mesures dans les mêmes conditions.
class ProtocolSettings {
  const ProtocolSettings({
    this.textureWidth = 2048,
    this.flipThermion = false,
    this.rotation = const Duration(seconds: 15),
    this.syncTrials = 10,
    this.soakDuration = const Duration(minutes: 30),
  });

  final int textureWidth;
  final bool flipThermion;
  final Duration rotation;
  final int syncTrials;
  final Duration soakDuration;

  DesignTexture textureFor(EngineKind kind) =>
      DesignTexture(width: textureWidth, flipVertical: kind == EngineKind.thermion && flipThermion);
}

/// Délai 2D → 3D : production de l'image du dessin, puis application jusqu'à l'affichage.
class SyncTiming {
  const SyncTiming(this.produceMs, this.applyMs);

  final double produceMs;
  final double applyMs;

  double get totalMs => produceMs + applyMs;
}

Future<SyncTiming> syncOnce(EngineController engine, DesignTexture texture, int trial) async {
  final produce = Stopwatch()..start();
  final bytes = engine.wantsPng ? await texture.png(trial) : await texture.rgba(trial);
  produce.stop();
  final apply = Stopwatch()..start();
  await engine.applyTexture(bytes, texture.width, texture.height);
  apply.stop();
  return SyncTiming(produce.elapsedMicroseconds / 1000, apply.elapsedMicroseconds / 1000);
}

Map<String, Object?> syncSummary(List<SyncTiming> timings) {
  final totals = timings.map((s) => s.totalMs).toList();
  return {
    'essais': timings.length,
    'median_total_ms': round1(median(totals)),
    'max_total_ms': round1(totals.fold(0, math.max)),
    'median_production_image_ms': round1(median(timings.map((s) => s.produceMs).toList())),
    'median_application_ms': round1(median(timings.map((s) => s.applyMs).toList())),
    // Le premier essai inclut souvent des initialisations : on le garde à part.
    'premier_essai_ms': timings.isEmpty ? null : round1(timings.first.totalMs),
  };
}

/// Mesure complète (≈ 1 minute) : chargement, rotation, 10 synchronisations, mémoire.
class FullRun {
  FullRun(this.kind, this.settings, this.before);

  final EngineKind kind;
  final ProtocolSettings settings;
  final MemorySnapshot before;
  final Stopwatch load = Stopwatch()..start();

  /// Nombre de passages en arrière-plan pendant la mesure (0 attendu).
  int backgrounded = 0;

  Future<Map<String, Object?>> run(EngineController engine, void Function(String) status) async {
    load.stop();
    final afterLoad = MemorySnapshot.take();
    await Future<void>.delayed(const Duration(seconds: 1));

    status('Rotation ${settings.rotation.inSeconds} s…');
    final fps = await engine.measureRotation(settings.rotation);

    final texture = settings.textureFor(kind);
    final timings = <SyncTiming>[];
    for (var i = 1; i <= settings.syncTrials; i++) {
      status('Synchronisation 2D → 3D $i/${settings.syncTrials}…');
      timings.add(await syncOnce(engine, texture, i));
    }
    final after = MemorySnapshot.take();

    return {
      'type': 'mesure_complete',
      'moteur': kind.id,
      'date': DateTime.now().toIso8601String(),
      'statut': 'terminee',
      'texture': '${texture.width}x${texture.height}',
      'chargement_ms': load.elapsedMilliseconds,
      'rotation': fps.toJson(),
      'synchronisation_2d_3d': syncSummary(timings),
      'memoire': {
        'avant': before.toJson(),
        'apres_chargement': afterLoad.toJson(),
        'apres_mesures': after.toJson(),
        'hausse_rss_mo': round1(after.rssMb - before.rssMb),
        'baisse_memoire_appareil_mo': before.availableMb == null || after.availableMb == null
            ? null
            : round1(before.availableMb! - after.availableMb!),
      },
      'passages_arriere_plan': backgrounded,
      'details_moteur': engine.details,
    };
  }

  Map<String, Object?> failure(Object error) => {
    'type': 'mesure_complete',
    'moteur': kind.id,
    'date': DateTime.now().toIso8601String(),
    'statut': 'echec',
    'erreur': '$error',
    'temps_avant_echec_ms': load.elapsedMilliseconds,
  };
}

/// Endurance : cycles de 20 s de rotation + 1 synchronisation, relevé mémoire à chaque cycle,
/// jusqu'à [ProtocolSettings.soakDuration]. La progression est écrite à chaque cycle.
class SoakRun {
  SoakRun(this.kind, this.settings, this.store);

  final EngineKind kind;
  final ProtocolSettings settings;
  final ResultsStore store;
  bool cancelled = false;

  /// Nombre de passages en arrière-plan depuis le début de l'endurance.
  int backgrounded = 0;

  Future<Map<String, Object?>> run(EngineController engine, void Function(String) status) async {
    final start = DateTime.now();
    final watch = Stopwatch()..start();
    final texture = settings.textureFor(kind);
    final samples = <Map<String, Object?>>[];
    final first = MemorySnapshot.take();
    var trial = 0;
    var errors = 0;
    String? lastError;

    Map<String, Object?> snapshot(String state) => {
      'type': 'endurance',
      'moteur': kind.id,
      'date': start.toIso8601String(),
      'statut': state,
      'etape': 'endurance',
      'texture': '${texture.width}x${texture.height}',
      'duree_prevue_min': settings.soakDuration.inMinutes,
      'duree_reelle_min': round1(watch.elapsedMilliseconds / 60000),
      'cycles': samples.length,
      'erreurs': errors,
      'derniere_erreur': lastError,
      'passages_arriere_plan': backgrounded,
      'memoire_debut': first.toJson(),
      'releves': samples,
    };

    while (!cancelled && watch.elapsed < settings.soakDuration) {
      final minute = watch.elapsedMilliseconds / 60000;
      status('Endurance : ${minute.toStringAsFixed(1)} / ${settings.soakDuration.inMinutes} min');
      final backgroundedBefore = backgrounded;
      try {
        // L'étape en cours est écrite avant chaque opération : si l'application s'arrête,
        // le lancement suivant dit où (rotation ou synchronisation, et quel cycle).
        await store.writeSoakProgress({...snapshot('en_cours'), 'etape': 'rotation, cycle ${samples.length + 1}'});
        final fps = await engine.measureRotation(const Duration(seconds: 20));
        await store.writeSoakProgress({
          ...snapshot('en_cours'),
          'etape': 'synchronisation 2D → 3D, cycle ${samples.length + 1}',
        });
        final sync = await syncOnce(engine, texture, ++trial);
        final mem = MemorySnapshot.take();
        samples.add({
          'minute': round1(minute),
          'ips': round1(fps.fps),
          'pire_image_ms': round1(fps.worstFrameMs),
          'synchro_ms': round1(sync.totalMs),
          ...mem.toJson(),
          // Cycle faussé : l'application est passée en arrière-plan pendant la mesure.
          if (backgrounded != backgroundedBefore) 'arriere_plan': true,
        });
      } on Object catch (error) {
        errors++;
        lastError = '$error';
      }
      await store.writeSoakProgress({...snapshot('en_cours'), 'etape': 'entre deux cycles'});
    }
    await store.endSoak();

    final result = snapshot(cancelled ? 'arretee' : 'terminee');
    final clean = samples.where((s) => s['arriere_plan'] != true).toList();
    if (clean.isNotEmpty) {
      result['medianes_hors_arriere_plan'] = {
        'cycles': clean.length,
        'ips': round1(median(clean.map((s) => s['ips'] as double).toList())),
        'pire_image_ms': round1(median(clean.map((s) => s['pire_image_ms'] as double).toList())),
        'synchro_ms': round1(median(clean.map((s) => s['synchro_ms'] as double).toList())),
        'rss_mo': round1(median(clean.map((s) => s['rss_mo'] as double).toList())),
      };
    }
    if (samples.length >= 2) {
      final firstFps = samples.first['ips'] as double, lastFps = samples.last['ips'] as double;
      final firstRss = samples.first['rss_mo'] as double, lastRss = samples.last['rss_mo'] as double;
      result['bilan'] = {
        'ips_debut': firstFps,
        'ips_fin': lastFps,
        'rss_debut_mo': firstRss,
        'rss_fin_mo': lastRss,
        'derive_rss_mo': round1(lastRss - firstRss),
      };
    }
    return result;
  }
}
