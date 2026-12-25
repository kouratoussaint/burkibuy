import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase/providers.dart';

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
  static const sellers = 'vendeurs';
  static const all = [terms, privacy, deletion, sellers];
}

typedef LegalLoader = Future<String> Function(String id);

final legalLoaderProvider = Provider<LegalLoader>(
  (ref) =>
      (id) => rootBundle.loadString('assets/legal/$id.json'),
);

/// Texte publié en base (P2-D) : `{id, title, version, body}` ou null s'il ne peut pas être lu.
typedef LegalRemote = Future<Map<String, dynamic>?> Function(String id);

final legalRemoteProvider = Provider<LegalRemote>(
  (ref) => (id) async {
    try {
      return await ref
          .read(supabaseClientProvider)
          .from('legal_documents')
          .select('id, title, version, body')
          .eq('id', id)
          .maybeSingle()
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
  },
);

/// Texte publié depuis la console (P2-D) ; repli sur la copie de l'APK hors connexion.
final legalDocumentProvider = FutureProvider.family<LegalDocument, String>((ref, id) async {
  final remote = await ref.watch(legalRemoteProvider)(id);
  if (remote != null) {
    return LegalDocument(
      id: remote['id'] as String,
      title: remote['title'] as String,
      version: remote['version'] as String,
      blocks: parseLegal(remote['body'] as String),
    );
  }
  final raw = await ref.watch(legalLoaderProvider)(id);
  return LegalDocument.fromJson(jsonDecode(raw) as Map<String, dynamic>);
});

/// Lecture du texte (même syntaxe que docs/legal et scripts/generate-legal.mjs) : « ## » intertitre, paragraphes,
/// listes « - » et « 1. » (sous-liste indentée), tableaux Markdown simples, **gras**.
List<LegalBlock> parseLegal(String body) {
  final blocks = <LegalBlock>[];
  final lines = body.replaceAll('\r\n', '\n').split('\n');
  var para = <String>[];
  void flush() {
    if (para.isNotEmpty) blocks.add(LegalBlock(type: 'p', text: para.join(' ')));
    para = [];
  }

  final itemRe = RegExp(r'^(\s*)(- |\d+\. )(.*)$');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.trim().isEmpty) {
      flush();
      continue;
    }
    if (line.startsWith('# ')) {
      flush();
      continue;
    }
    if (line.startsWith('## ')) {
      flush();
      blocks.add(LegalBlock(type: 'h2', text: line.substring(3).trim()));
      continue;
    }
    final m = itemRe.firstMatch(line);
    if (m != null) {
      flush();
      final ordered = RegExp(r'\d').hasMatch(m[2]!);
      final nested = m[1]!.isNotEmpty;
      final text = m[3]!.trim();
      final last = blocks.isEmpty ? null : blocks.last;
      final isList = last != null && (last.type == 'ul' || last.type == 'ol');
      if (nested && isList && last.items.isNotEmpty) {
        final parent = last.items.last;
        last.items[last.items.length - 1] = LegalItem(parent.text, [...parent.children, text]);
      } else if (last != null && last.type == (ordered ? 'ol' : 'ul') && lines[i - 1].trim().isNotEmpty) {
        last.items.add(LegalItem(text));
      } else {
        blocks.add(LegalBlock(type: ordered ? 'ol' : 'ul', items: [LegalItem(text)]));
      }
      continue;
    }
    if (line.startsWith('|')) {
      flush();
      final rows = <List<String>>[];
      while (i < lines.length && lines[i].startsWith('|')) {
        final cells = lines[i].split('|');
        final inner = [for (final c in cells.sublist(1, cells.length - 1)) c.trim()];
        if (!inner.every((c) => RegExp(r'^-+$').hasMatch(c))) rows.add(inner);
        i++;
      }
      i--;
      blocks.add(LegalBlock(type: 'table', header: rows.isEmpty ? const [] : rows.first, rows: rows.skip(1).toList()));
      continue;
    }
    para.add(line.trim());
  }
  flush();
  return blocks;
}

/// Découpe « **gras** » en segments (texte, gras ?).
List<(String, bool)> legalSpans(String text) {
  final out = <(String, bool)>[];
  final parts = text.split('**');
  for (var i = 0; i < parts.length; i++) {
    if (parts[i].isNotEmpty) out.add((parts[i], i.isOdd));
  }
  return out;
}

/// Date de version au format jj/mm/aaaa ; « 2026-12-17.2 » (deuxième version du jour) → « 17/12/2026 (2) ».
String legalVersionDate(String version) {
  final parts = version.split('.');
  final p = parts.first.split('-');
  final d = p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : parts.first;
  return parts.length > 1 ? '$d (${parts[1]})' : d;
}
