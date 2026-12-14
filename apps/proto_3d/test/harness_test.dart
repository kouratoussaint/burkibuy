import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:monmood_proto_3d/harness/design_texture.dart';
import 'package:monmood_proto_3d/harness/protocol.dart';
import 'package:monmood_proto_3d/harness/results_store.dart';
import 'package:monmood_proto_3d/harness/system_probe.dart';

void main() {
  test('médiane', () {
    expect(median([]), 0);
    expect(median([3, 1, 2]), 2);
    expect(median([4, 1, 3, 2]), 2.5);
  });

  test('bilan des synchronisations', () {
    final summary = syncSummary(const [SyncTiming(10, 40), SyncTiming(5, 15), SyncTiming(6, 20)]);
    expect(summary['essais'], 3);
    expect(summary['median_total_ms'], 26);
    expect(summary['max_total_ms'], 50);
    expect(summary['premier_essai_ms'], 50);
  });

  testWidgets('texture : PNG et RGBA aux bonnes dimensions', (tester) async {
    await tester.runAsync(() async {
      const texture = DesignTexture(width: 256);
      final rgba = await texture.rgba(1);
      expect(rgba.length, 256 * 128 * 4);
      final png = await texture.png(2);
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      expect((frame.image.width, frame.image.height), (256, 128));
      // Le motif change d'un essai à l'autre (synchronisation visible).
      expect(await texture.rgba(1), isNot(equals(await texture.rgba(3))));
      // Retournement : la première ligne devient la dernière.
      final flipped = await const DesignTexture(width: 256, flipVertical: true).rgba(1);
      const row = 256 * 4;
      expect(flipped.sublist(0, row), equals(rgba.sublist(rgba.length - row)));
    });
  });

  test('résultats gardés et endurance interrompue signalée', () async {
    final dir = await Directory.systemTemp.createTemp('proto3d');
    addTearDown(() => dir.delete(recursive: true));
    final store = ResultsStore(directory: dir);
    await store.load();
    await store.add({'type': 'mesure_complete', 'moteur': 'thermion', 'statut': 'terminee'});
    await store.writeSoakProgress({'type': 'endurance', 'moteur': 'model_viewer_plus', 'cycles': 12});

    final reopened = ResultsStore(directory: dir);
    await reopened.load();
    expect(reopened.runs, hasLength(2));
    expect(reopened.runs.last['statut'], 'interrompue');
    expect(reopened.runs.last['cycles'], 12);

    const device = DeviceDescription(
      model: 'Test',
      androidVersion: '12',
      sdkInt: 31,
      abi: 'android_arm',
      supportedAbis: ['armeabi-v7a'],
      cpuCount: 4,
      totalMemoryMb: 2048,
    );
    final export = jsonDecode(reopened.export(device, refreshRate: 60)) as Map<String, dynamic>;
    expect(export['appareil']['modele'], 'Test');
    expect(export['mesures'], hasLength(2));

    await reopened.clear();
    final cleared = ResultsStore(directory: dir);
    await cleared.load();
    expect(cleared.runs, isEmpty);
  });

  test('relevé mémoire lisible', () {
    final snapshot = MemorySnapshot.take();
    expect(snapshot.rssMb, greaterThan(0));
    expect(snapshot.toJson().keys, containsAll(['rss_mo', 'rss_max_mo', 'memoire_disponible_appareil_mo']));
  });

  test('session interrompue : étape et erreurs Dart jointes', () async {
    final dir = await Directory.systemTemp.createTemp('proto3d_err');
    addTearDown(() => dir.delete(recursive: true));
    final store = ResultsStore(directory: dir);
    await store.writeSoakProgress({
      'type': 'endurance',
      'moteur': 'thermion',
      'etape': 'synchronisation 2D → 3D, cycle 2',
    });
    store.recordError(StateError('texture'), StackTrace.current);

    final reopened = ResultsStore(directory: dir);
    await reopened.load();
    final run = reopened.runs.single;
    expect(run['statut'], 'interrompue');
    expect(run['etape'], 'synchronisation 2D → 3D, cycle 2');
    expect((run['erreurs_dart'] as List).single, contains('texture'));

    // Une session terminée normalement efface le journal.
    store.recordError(StateError('ancienne'), null);
    await store.endSoak();
    await store.writeSoakProgress({'type': 'endurance'});
    final again = ResultsStore(directory: dir);
    await again.load();
    expect(again.runs.last.containsKey('erreurs_dart'), isFalse);
  });
}
