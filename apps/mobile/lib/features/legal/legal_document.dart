import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Texte juridique (lot 9.3) généré depuis docs/legal/*.md par scripts/generate-legal.mjs.
class LegalDocument {
  const LegalDocument({required this.id, required this.title, required this.version, required this.blocks});

  factory LegalDocument.fromJson(Map<String, dynamic> j) => LegalDocument(
    id: j['id'] as String,
    title: j['title'] as String,
    version: j['version'] as String,
    blocks: [for (final b in (j['blocks'] as List).cast<Map<String, dynamic>>()) LegalBlock.fromJson(b)],
  );

  final String id;
  final String title;
  final String version;
  final List<LegalBlock> blocks;
}

class LegalItem {
  const LegalItem(this.text, [this.children = const []]);

  final String text;
  final List<String> children;
}

class LegalBlock {
  const LegalBlock({
    required this.type,
    this.text,
    this.items = const [],
    this.header = const [],
    this.rows = const [],
  });

  factory LegalBlock.fromJson(Map<String, dynamic> j) => LegalBlock(
    type: j['type'] as String,
    text: j['text'] as String?,
    items: [
      for (final i in (j['items'] as List? ?? const []).cast<Map<String, dynamic>>())
        LegalItem(i['text'] as String, (i['children'] as List? ?? const []).cast<String>()),
    ],
    header: (j['header'] as List? ?? const []).cast<String>(),
    rows: [for (final r in (j['rows'] as List? ?? const [])) (r as List).cast<String>()],
  );

  /// h2, p, ul, ol, table.
  final String type;
  final String? text;
  final List<LegalItem> items;
  final List<String> header;
  final List<List<String>> rows;
}

/// Identifiants des textes publiés (un fichier `assets/legal/<id>.json` chacun).
abstract final class LegalIds {
  static const terms = 'cgu';
  static const privacy = 'confidentialite';
  static const deletion = 'suppression-compte';
  static const all = [terms, privacy, deletion];
}

typedef LegalLoader = Future<String> Function(String id);

final legalLoaderProvider = Provider<LegalLoader>(
  (ref) =>
      (id) => rootBundle.loadString('assets/legal/$id.json'),
);

final legalDocumentProvider = FutureProvider.family<LegalDocument, String>((ref, id) async {
  final raw = await ref.watch(legalLoaderProvider)(id);
  return LegalDocument.fromJson(jsonDecode(raw) as Map<String, dynamic>);
});

/// Découpe « **gras** » en segments (texte, gras ?).
List<(String, bool)> legalSpans(String text) {
  final out = <(String, bool)>[];
  final parts = text.split('**');
  for (var i = 0; i < parts.length; i++) {
    if (parts[i].isNotEmpty) out.add((parts[i], i.isOdd));
  }
  return out;
}

/// Date de version au format jj/mm/aaaa.
String legalVersionDate(String version) {
  final p = version.split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : version;
}
