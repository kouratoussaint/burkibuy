import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../tokens.g.dart';

/// Texte enrichi (lot F3, maquette TX-W-Editeur) : Markdown restreint, identique à la console Web.
///   **gras**  *italique*  ++souligné++  [texte](https://…)
///   ### intertitre     - puce     1. liste numérotée
/// Rien d'autre n'est interprété (pas de HTML, pas de couleurs) ; un lien n'est actif qu'en https.
/// Un texte saisi avant le lot F3 s'affiche tel quel.

enum RichBlockKind { paragraph, heading, bullet, numbered }

class RichBlock {
  const RichBlock(this.kind, this.text, {this.number});
  final RichBlockKind kind;
  final String text;
  final int? number;
}

class RichRun {
  const RichRun(this.text, {this.bold = false, this.italic = false, this.underline = false, this.link});
  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final String? link;
}

final _bullet = RegExp(r'^\s*[-•*]\s+(.*)$');
final _numbered = RegExp(r'^\s*(\d{1,3})[.)]\s+(.*)$');
final _heading = RegExp(r'^\s*#{1,3}\s+(.*)$');

/// Découpe en blocs : intertitres, puces, numéros ; les lignes qui se suivent forment un paragraphe.
List<RichBlock> parseRichBlocks(String source) {
  final blocks = <RichBlock>[];
  final para = <String>[];
  void flush() {
    if (para.isNotEmpty) blocks.add(RichBlock(RichBlockKind.paragraph, para.join('\n')));
    para.clear();
  }

  for (final line in source.replaceAll('\r\n', '\n').split('\n')) {
    if (line.trim().isEmpty) {
      flush();
    } else if (_heading.firstMatch(line) case final m?) {
      flush();
      blocks.add(RichBlock(RichBlockKind.heading, m.group(1)!.trim()));
    } else if (_bullet.firstMatch(line) case final m?) {
      flush();
      blocks.add(RichBlock(RichBlockKind.bullet, m.group(1)!.trim()));
    } else if (_numbered.firstMatch(line) case final m?) {
      flush();
      blocks.add(RichBlock(RichBlockKind.numbered, m.group(2)!.trim(), number: int.parse(m.group(1)!)));
    } else {
      para.add(line.trimRight());
    }
  }
  flush();
  return blocks;
}

final _inline = RegExp(
  r'\*\*(.+?)\*\*|\+\+(.+?)\+\+|\[([^\]\n]+)\]\(([^)\s]+)\)|(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])|(?<![\w_])_(?!\s)(.+?)(?<!\s)_(?![\w_])',
);

/// Mise en forme dans une ligne ; les marques peuvent s'imbriquer (gras et italique…).
List<RichRun> parseRichInline(String text, {bool bold = false, bool italic = false, bool underline = false}) {
  final runs = <RichRun>[];
  var at = 0;
  for (final m in _inline.allMatches(text)) {
    if (m.start > at) {
      runs.add(RichRun(text.substring(at, m.start), bold: bold, italic: italic, underline: underline));
    }
    if (m.group(1) != null) {
      runs.addAll(parseRichInline(m.group(1)!, bold: true, italic: italic, underline: underline));
    } else if (m.group(2) != null) {
      runs.addAll(parseRichInline(m.group(2)!, bold: bold, italic: italic, underline: true));
    } else if (m.group(3) != null) {
      final url = m.group(4)!;
      final safe = url.startsWith('https://') ? url : null;
      runs.add(RichRun(m.group(3)!, bold: bold, italic: italic, underline: safe != null || underline, link: safe));
    } else {
      runs.addAll(parseRichInline(m.group(5) ?? m.group(6)!, bold: bold, italic: true, underline: underline));
    }
    at = m.end;
  }
  if (at < text.length) runs.add(RichRun(text.substring(at), bold: bold, italic: italic, underline: underline));
  return runs;
}

/// Texte sans mise en forme (notifications, exports, recherche).
String richTextPlain(String source) => parseRichBlocks(source)
    .map((b) {
      final t = parseRichInline(b.text).map((r) => r.text).join();
      return switch (b.kind) {
        RichBlockKind.bullet => '• $t',
        RichBlockKind.numbered => '${b.number}. $t',
        _ => t,
      };
    })
    .join('\n');

/// Affichage d'un texte enrichi.
class MmRichText extends StatefulWidget {
  const MmRichText(this.source, {super.key, this.style, this.maxLines, this.onLink});

  final String source;
  final TextStyle? style;

  /// Limite de lignes (aperçu) : le texte est alors affiché d'un bloc, sans listes.
  final int? maxLines;

  /// Ouverture d'un lien ; par défaut le navigateur du téléphone.
  final void Function(Uri uri)? onLink;

  @override
  State<MmRichText> createState() => _MmRichTextState();
}

class _MmRichTextState extends State<MmRichText> {
  final _recognizers = <TapGestureRecognizer>[];

  void _clear() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  List<InlineSpan> _spans(String text, TextStyle base) {
    final spans = <InlineSpan>[];
    for (final r in parseRichInline(text)) {
      TapGestureRecognizer? tap;
      if (r.link != null) {
        tap = TapGestureRecognizer()..onTap = () => _open(Uri.parse(r.link!));
        _recognizers.add(tap);
      }
      spans.add(
        TextSpan(
          text: r.text,
          recognizer: tap,
          style: TextStyle(
            fontWeight: r.bold ? FontWeight.w700 : null,
            fontStyle: r.italic ? FontStyle.italic : null,
            decoration: r.underline ? TextDecoration.underline : null,
            color: r.link != null ? MmColors.info : (r.bold ? MmColors.ink : null),
          ),
        ),
      );
    }
    return spans;
  }

  void _open(Uri uri) {
    if (widget.onLink != null) return widget.onLink!(uri);
    launchUrl(uri, mode: LaunchMode.externalApplication).ignore();
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final base = widget.style ?? DefaultTextStyle.of(context).style;
    final blocks = parseRichBlocks(widget.source);
    if (widget.maxLines != null) {
      return Text.rich(
        TextSpan(
          children: [
            for (final (i, b) in blocks.indexed) ...[if (i > 0) const TextSpan(text: ' '), ..._spans(b.text, base)],
          ],
        ),
        style: base,
        maxLines: widget.maxLines,
        overflow: TextOverflow.ellipsis,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        for (final b in blocks)
          switch (b.kind) {
            RichBlockKind.heading => Text.rich(
              TextSpan(children: _spans(b.text, base)),
              style: base.copyWith(
                fontWeight: FontWeight.w700,
                color: MmColors.ink,
                fontSize: (base.fontSize ?? 14) + 1,
              ),
            ),
            RichBlockKind.paragraph => Text.rich(TextSpan(children: _spans(b.text, base)), style: base),
            RichBlockKind.bullet || RichBlockKind.numbered => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 22, child: Text(b.kind == RichBlockKind.bullet ? '•' : '${b.number}.', style: base)),
                Expanded(
                  child: Text.rich(TextSpan(children: _spans(b.text, base)), style: base),
                ),
              ],
            ),
          },
      ],
    );
  }
}

/// Champ de saisie avec barre de mise en forme (gras, italique, souligné, liste, intertitre, lien) et aperçu.
class MmRichTextField extends StatefulWidget {
  const MmRichTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.maxLength,
    this.minLines = 4,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final int? maxLength;
  final int minLines;

  @override
  State<MmRichTextField> createState() => _MmRichTextFieldState();
}

class _MmRichTextFieldState extends State<MmRichTextField> {
  bool _preview = false;

  /// Entoure la sélection (ou insère un exemple) avec les marques.
  void _wrap(String before, String after, String sample) {
    final c = widget.controller;
    final sel = c.selection.isValid ? c.selection : TextSelection.collapsed(offset: c.text.length);
    final picked = sel.textInside(c.text);
    final inner = picked.isEmpty ? sample : picked;
    final next = sel.textBefore(c.text) + before + inner + after + sel.textAfter(c.text);
    c.value = TextEditingValue(
      text: next,
      selection: TextSelection(
        baseOffset: sel.start + before.length,
        extentOffset: sel.start + before.length + inner.length,
      ),
    );
  }

  /// Ajoute un préfixe au début de la ligne courante.
  void _line(String prefix) {
    final c = widget.controller;
    final at = c.selection.isValid ? c.selection.start : c.text.length;
    final start = c.text.lastIndexOf('\n', at > 0 ? at - 1 : 0) + 1;
    final safeStart = at == 0 ? 0 : start;
    c.value = TextEditingValue(
      text: c.text.substring(0, safeStart) + prefix + c.text.substring(safeStart),
      selection: TextSelection.collapsed(offset: at + prefix.length),
    );
  }

  Future<void> _link() async {
    final url = TextEditingController(text: 'https://');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ajouter un lien'),
        content: TextField(
          controller: url,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: 'Adresse (https://…)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ajouter')),
        ],
      ),
    );
    final u = url.text.trim();
    url.dispose();
    if (ok == true && u.startsWith('https://') && !u.contains(' ')) _wrap('[', ']($u)', 'texte du lien');
  }

  @override
  Widget build(BuildContext context) {
    Widget tool(String tooltip, Widget icon, VoidCallback onTap, {Key? key}) =>
        IconButton(key: key, tooltip: tooltip, visualDensity: VisualDensity.compact, icon: icon, onPressed: onTap);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Text(widget.label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        Container(
          decoration: BoxDecoration(
            color: MmColors.fieldOnTile,
            borderRadius: BorderRadius.circular(MmRadius.md),
            border: Border.all(color: MmColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    tool(
                      'Gras',
                      const Icon(Icons.format_bold),
                      () => _wrap('**', '**', 'texte'),
                      key: const ValueKey('rt-bold'),
                    ),
                    tool('Italique', const Icon(Icons.format_italic), () => _wrap('*', '*', 'texte')),
                    tool('Souligné', const Icon(Icons.format_underlined), () => _wrap('++', '++', 'texte')),
                    tool('Liste à puces', const Icon(Icons.format_list_bulleted), () => _line('- ')),
                    tool('Liste numérotée', const Icon(Icons.format_list_numbered), () => _line('1. ')),
                    tool('Intertitre', const Icon(Icons.title), () => _line('### ')),
                    tool('Lien', const Icon(Icons.link), _link),
                    const SizedBox(width: 8),
                    TextButton(
                      key: const ValueKey('rt-preview'),
                      onPressed: () => setState(() => _preview = !_preview),
                      child: Text(_preview ? 'Modifier' : 'Aperçu'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(10),
                child: _preview
                    ? ConstrainedBox(
                        constraints: BoxConstraints(minHeight: widget.minLines * 20.0),
                        child: MmRichText(
                          widget.controller.text,
                          style: const TextStyle(fontSize: 14, height: 1.45, color: MmColors.inkMuted),
                        ),
                      )
                    : TextField(
                        controller: widget.controller,
                        minLines: widget.minLines,
                        maxLines: null,
                        maxLength: widget.maxLength,
                        inputFormatters: [
                          if (widget.maxLength != null) LengthLimitingTextInputFormatter(widget.maxLength),
                        ],
                        decoration: InputDecoration.collapsed(hintText: widget.hint),
                      ),
              ),
            ],
          ),
        ),
        const Text(
          '**gras**  *italique*  ++souligné++  - puce  ### intertitre  [lien](https://…)',
          style: TextStyle(fontSize: 11.5, color: MmColors.inkMuted),
        ),
      ],
    );
  }
}
