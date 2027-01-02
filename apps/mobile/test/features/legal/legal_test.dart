import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:burkibuy/core/config/env.dart';
import 'package:burkibuy/features/legal/legal_document.dart';
import 'package:burkibuy/features/legal/legal_page.dart';

LegalDocument _load(String id) =>
    LegalDocument.fromJson(jsonDecode(File('assets/legal/$id.json').readAsStringSync()) as Map<String, dynamic>);

void main() {
  test('les textes sont publiés, à la version acceptée à l’inscription', () {
    for (final id in LegalIds.all) {
      final doc = _load(id);
      expect(doc.id, id);
      expect(doc.blocks, isNotEmpty);
    }
    // Repli de l'APK : la version la plus récente des textes à accepter (textes du 25/12/2026, B26).
    expect(_load(LegalIds.terms).version, Env.termsVersion);
    // Confidentialité : le sexe facultatif et les visites d'un lien (B103) ne redemandent pas d'accord.
    expect(_load(LegalIds.privacy).version, '2027-01-02.1');
  });

  test('coordonnées et cadre légal présents', () {
    final all = [for (final id in LegalIds.all) File('assets/legal/$id.json').readAsStringSync()].join();
    expect(all, contains('contact@burkibuy.com'));
    expect(all, contains('+226 65 25 82 01'));
    expect(RegExp('fasosoft', caseSensitive: false).allMatches(all).length, 1, reason: 'développeur seulement (B26)');
    expect(all, contains('037-2026/ALP'));
    expect(all, contains('ARCOD'));
  });

  test('gras et dates', () {
    expect(legalSpans('a **b** c'), [('a ', false), ('b', true), (' c', false)]);
    expect(legalVersionDate('2026-12-16'), '16/12/2026');
    expect(legalVersionDate('2026-12-17.2'), '17/12/2026 (2)');
  });

  test('lecture du texte en base : même résultat que la copie de l’APK', () {
    Object? shape(LegalBlock b) => switch (b.type) {
      'h2' || 'p' => {'type': b.type, 'text': b.text},
      'table' => {'type': b.type, 'header': b.header, 'rows': b.rows},
      _ => {
        'type': b.type,
        'items': [
          for (final i in b.items) {'text': i.text, if (i.children.isNotEmpty) 'children': i.children},
        ],
      },
    };
    for (final id in LegalIds.all) {
      final md = File('../../docs/legal/$id.md').readAsStringSync();
      final body = md.replaceFirst(RegExp(r'^---\n[\s\S]*?\n---\n'), '');
      final raw = jsonDecode(File('assets/legal/$id.json').readAsStringSync()) as Map<String, dynamic>;
      expect([for (final b in parseLegal(body)) shape(b)], raw['blocks'], reason: id);
    }
  });

  testWidgets('texte publié depuis la console : lu en base avant la copie de l’APK', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          legalRemoteProvider.overrideWithValue(
            (id) async => {
              'id': id,
              'title': 'Politique de confidentialité',
              'version': '2026-12-17.2',
              'body': '## Nouveau\n\nTexte **publié**.',
            },
          ),
        ],
        child: const MaterialApp(home: LegalPage(id: LegalIds.privacy)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Version du 17/12/2026 (2)'), findsOneWidget);
    expect(find.text('Nouveau'), findsOneWidget);
  });

  testWidgets('lecture d’un texte : titre, version, sections, listes et tableau', (tester) async {
    tester.view.physicalSize = const Size(1080, 20000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          legalRemoteProvider.overrideWithValue((id) async => null),
          legalLoaderProvider.overrideWithValue((id) async => File('assets/legal/$id.json').readAsStringSync()),
        ],
        child: const MaterialApp(home: LegalPage(id: LegalIds.privacy)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Politique de confidentialité'), findsWidgets);
    expect(find.text('Version du 02/01/2027 (1)'), findsOneWidget);
    expect(find.text('7. Vos droits'), findsOneWidget);
    expect(find.textContaining('Exécution du contrat'), findsWidgets);
  });
}
