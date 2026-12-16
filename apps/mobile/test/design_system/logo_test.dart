import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:monmood/design_system/components/mm_logo.dart';

void main() {
  test('le logo de l\'application est le fichier officiel, sans retouche', () {
    final official = File('../../docs/brand/logo-officiel.png').readAsBytesSync();
    final asset = File(MmLogo.assetPath).readAsBytesSync();
    expect(asset, orderedEquals(official));
  });

  test('le logo des reçus est la version fond blanc fournie, sans retouche (D67)', () {
    final original = File('../../docs/brand/logo-fond-blanc.png').readAsBytesSync();
    expect(File('assets/brand/logo-fond-blanc.png').readAsBytesSync(), original);
    expect(File('../admin_web/src/assets/brand/logo-fond-blanc.png').readAsBytesSync(), original);
  });

  testWidgets('logo affiché avec son nom pour les lecteurs d\'écran', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: MmLogo())),
      ),
    );
    expect(find.byType(Image), findsOneWidget);
    expect(find.bySemanticsLabel('MON MOOD.'), findsOneWidget);
  });
}
