import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:burkibuy_proto_3d/harness/results_store.dart';
import 'package:burkibuy_proto_3d/harness/system_probe.dart';
import 'package:burkibuy_proto_3d/main.dart';

// Exécuté sur la variante sans Thermion (voir tool/sans_thermion.sh).
void main() {
  testWidgets('accueil : deux candidats, Thermion signalé absent en 32 bits', (tester) async {
    final dir = Directory.systemTemp.createTempSync('proto3d_home');
    addTearDown(() => dir.deleteSync(recursive: true));
    const device = DeviceDescription(
      model: 'itel Test',
      androidVersion: '12',
      sdkInt: 31,
      abi: 'android_arm',
      supportedAbis: ['armeabi-v7a'],
      cpuCount: 4,
      totalMemoryMb: 2048,
    );
    final store = ResultsStore(directory: dir);
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProtoApp(store: store, device: device));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    expect(find.textContaining('itel Test'), findsOneWidget);
    expect(find.text('model_viewer_plus (WebView)'), findsOneWidget);
    expect(find.text('Thermion (Filament natif)'), findsOneWidget);
    expect(find.text('Absent de cette version 32 bits.'), findsOneWidget);
    final copy = tester.widget<ButtonStyleButton>(
      find.ancestor(of: find.text('Copier les résultats'), matching: find.byWidgetPredicate((w) => w is FilledButton)),
    );
    expect(copy.onPressed, isNull);

    await tester.runAsync(() => store.add({'type': 'mesure_complete', 'statut': 'terminee'}));
    await tester.pump();
    expect(find.text('Résultats enregistrés : 1'), findsOneWidget);
  });
}
