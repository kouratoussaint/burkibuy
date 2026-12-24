import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:burkibuy/design_system/components/mm_rich_text.dart';

void main() {
  group('Texte enrichi (lot F3)', () {
    test('blocs : paragraphe, intertitre, puces, numéros', () {
      final b = parseRichBlocks(
        'Coton peigné\n180 g\n\n### Entretien\n- Lavage à 30 °C\n- Pas de sèche-linge\n1. Un\n2. Deux',
      );
      expect(b.map((x) => x.kind), [
        RichBlockKind.paragraph,
        RichBlockKind.heading,
        RichBlockKind.bullet,
        RichBlockKind.bullet,
        RichBlockKind.numbered,
        RichBlockKind.numbered,
      ]);
      expect(b.first.text, 'Coton peigné\n180 g');
      expect(b.last.number, 2);
    });

    test('mise en forme dans la ligne, liens https seulement', () {
      final r = parseRichInline(
        'Coton **180 g/m²**, coupe *unisexe*, ++neuf++ [guide](https://x.bf/g) [mal](http://x.bf)',
      );
      expect(r.where((x) => x.bold).single.text, '180 g/m²');
      expect(r.where((x) => x.italic).single.text, 'unisexe');
      expect(r.where((x) => x.underline && x.link == null).single.text, 'neuf');
      expect(r.where((x) => x.link != null).single.link, 'https://x.bf/g');
      expect(r.any((x) => x.text == 'mal' && x.link == null), isTrue, reason: 'http refusé');
    });

    test('gras et italique imbriqués ; astérisques isolés intacts', () {
      final r = parseRichInline('**très *beau* ici**');
      expect(r.any((x) => x.bold && x.italic && x.text == 'beau'), isTrue);
      expect(parseRichInline('2 * 3 = 6').map((x) => x.text).join(), '2 * 3 = 6');
    });

    test('texte sans mise en forme', () {
      expect(richTextPlain('**Gras** et *italique*\n- point'), 'Gras et italique\n• point');
    });

    testWidgets('affichage : puces et gras', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: MmRichText('Coton **180 g**\n- Lavage'))));
      expect(find.text('•'), findsOneWidget);
      expect(find.textContaining('Coton 180 g', findRichText: true), findsOneWidget);
    });

    testWidgets('barre : gras sur la sélection', (tester) async {
      final c = TextEditingController(text: 'Coton peigné');
      c.selection = const TextSelection(baseOffset: 6, extentOffset: 12);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MmRichTextField(controller: c, label: 'Description'),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('rt-bold')));
      expect(c.text, 'Coton **peigné**');
      await tester.tap(find.byKey(const ValueKey('rt-preview')));
      await tester.pump();
      expect(find.textContaining('Coton peigné', findRichText: true), findsOneWidget);
    });
  });
}
