import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:burkibuy/features/personalization/domain/editor_fonts.dart';

/// La liste des polices est partagée avec le rendu TypeScript (ADR-009) : les deux rendus
/// doivent proposer exactement les mêmes familles, graisses et fichiers.
void main() {
  test('editor_fonts.dart = packages/creation_schema/fonts.json', () {
    final json = jsonDecode(File('../../packages/creation_schema/fonts.json').readAsStringSync()) as Map;
    final shared = (json['fonts'] as List).cast<Map<String, dynamic>>();
    expect(editorFonts.map((f) => f.family), shared.map((f) => f['family']));
    for (final (i, f) in editorFonts.indexed) {
      expect(f.style, shared[i]['style'], reason: f.family);
      expect(f.weights, (shared[i]['weights'] as List).cast<int>(), reason: f.family);
      expect(f.variable, shared[i]['variable'], reason: f.family);
      final files = f.variable
          ? [shared[i]['file'] as String]
          : (shared[i]['files'] as Map).values.cast<String>().toList();
      for (final file in files) {
        expect(File('assets/fonts/$file').existsSync(), isTrue, reason: file);
      }
    }
  });
}
