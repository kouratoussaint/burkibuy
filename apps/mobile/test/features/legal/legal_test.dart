import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:monmood/core/config/env.dart';
import 'package:monmood/features/legal/legal_document.dart';
import 'package:monmood/features/legal/legal_page.dart';

LegalDocument _load(String id) =>
    LegalDocument.fromJson(jsonDecode(File('assets/legal/$id.json').readAsStringSync()) as Map<String, dynamic>);

void main() {
  test('les trois textes sont publiés, à la version acceptée à l’inscription', () {
    for (final id in LegalIds.all) {
      final doc = _load(id);
      expect(doc.id, id);
      expect(doc.blocks, isNotEmpty);
    }
    expect(_load(LegalIds.terms).version, Env.termsVersion);
    expect(_load(LegalIds.privacy).version, Env.termsVersion);
  });

  test('coordonnées et cadre légal présents', () {
    final all = [for (final id in LegalIds.all) File('assets/legal/$id.json').readAsStringSync()].join();
    expect(all, contains('contact@fasosoft.com'));
    expect(all, contains('+226 67 40 20 44'));
    expect(all, contains('037-2026/ALP'));
    expect(all, contains('ARCOD'));
  });

  test('gras et dates', () {
    expect(legalSpans('a **b** c'), [('a ', false), ('b', true), (' c', false)]);
    expect(legalVersionDate('2026-12-16'), '16/12/2026');
  });

  testWidgets('lecture d’un texte : titre, version, sections, listes et tableau', (tester) async {
    tester.view.physicalSize = const Size(1080, 20000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          legalLoaderProvider.overrideWithValue((id) async => File('assets/legal/$id.json').readAsStringSync()),
        ],
        child: const MaterialApp(home: LegalPage(id: LegalIds.privacy)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Politique de confidentialité'), findsWidgets);
    expect(find.text('Version du 16/12/2026'), findsOneWidget);
    expect(find.text('7. Vos droits'), findsOneWidget);
    expect(find.textContaining('Exécution du contrat'), findsWidgets);
  });
}
