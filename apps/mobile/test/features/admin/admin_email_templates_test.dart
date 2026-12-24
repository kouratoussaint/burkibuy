import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/admin/data/admin_email_repository.dart';
import 'package:burkibuy/features/admin/presentation/admin_email_templates_page.dart';

class _Repo extends Mock implements EmailTemplateRepository {}

const _tags = [
  {'tag': 'client.prenom', 'family': 'client', 'label': 'Prénom'},
  {'tag': 'commande.numero', 'family': 'commande', 'label': 'Numéro'},
  {'tag': 'commande.articles', 'family': 'commande', 'label': 'Tableau des articles'},
  {'tag': 'boutique.nom', 'family': 'boutique', 'label': 'Nom'},
];

EmailTemplates _data({bool modified = false}) => EmailTemplates.fromJson({
  'footer': '{{boutique.nom}}',
  'templates': [
    {
      'event': 'order.new',
      'label': 'Nouvelle commande d’un client',
      'group': 'Commandes',
      'subject': '{{boutique.nom}} · Commande {{commande.numero}}',
      'body': 'Bonjour ',
      'show_button': true,
      'modified': modified,
      'tags': _tags,
    },
  ],
});

void main() {
  tearDown(MmToast.hide);

  test('surlignage : les balises sont colorées, le reste non', () {
    final c = TagHighlightController(text: 'A {{client.nom}} B');
    final span = c.buildTextSpan(context: _FakeContext(), withComposing: false);
    final parts = span.children!.cast<TextSpan>();
    expect(parts.map((p) => p.text), ['A ', '{{client.nom}}', ' B']);
    expect(parts[1].style?.backgroundColor, isNotNull);
    c.selection = const TextSelection.collapsed(offset: 2);
    c.insert('{{x.y}}');
    expect(c.text, 'A {{x.y}}{{client.nom}} B');
  });

  testWidgets('modèle : insérer une information, aperçu avec articles, enregistrer', (tester) async {
    final repo = _Repo();
    when(repo.list).thenAnswer((_) async => _data(modified: true));
    when(() => repo.preview(any(), any(), any())).thenAnswer(
      (_) async => EmailPreview.fromJson({
        'subject': 'BurkiBuy · Commande \uE000MM-000131\uE001',
        'body': 'Bonjour \uE000Awa\uE001\n\n[[articles]]',
        'footer': 'BurkiBuy',
        'articles': [
          {'article': 'T-shirt Burkina Fière', 'variante': 'Noir · M', 'quantite': 2, 'prix': '8 000 FCFA'},
        ],
        'values': {'client.prenom': 'Awa', 'commande.numero': 'MM-000131', 'boutique.nom': 'BurkiBuy'},
      }),
    );
    when(() => repo.save(any(), any(), any(), any())).thenAnswer((_) async {});
    tester.view.physicalSize = const Size(1080, 5000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [emailTemplateRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: AdminEmailTemplatePage(event: 'order.new')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('avec la commande MM-000131'), findsOneWidget);
    expect(find.text('Commande MM-000131'), findsOneWidget);
    expect(find.text('T-shirt Burkina Fière'), findsOneWidget);
    expect(find.text('Ouvrir dans la console'), findsOneWidget);
    expect(find.byKey(const ValueKey('tpl-reset')), findsOneWidget);

    await tester.tap(find.byType(TextField).at(1));
    await tester.pump();
    final field = tester.widget<TextField>(find.byType(TextField).at(1));
    field.controller!.selection = const TextSelection.collapsed(offset: 8);
    await tester.tap(find.byKey(const ValueKey('tag-client.prenom')));
    await tester.pump();
    expect(field.controller!.text, 'Bonjour {{client.prenom}}');
    await tester.tap(find.byKey(const ValueKey('tpl-button')));
    await tester.tap(find.byKey(const ValueKey('tpl-save')));
    await tester.pumpAndSettle();
    verify(
      () =>
          repo.save('order.new', '{{boutique.nom}} · Commande {{commande.numero}}', 'Bonjour {{client.prenom}}', false),
    ).called(1);
  });

  testWidgets('liste : modifié ou par défaut, pied de page', (tester) async {
    final repo = _Repo();
    when(repo.list).thenAnswer((_) async => _data());
    when(() => repo.saveFooter(any())).thenAnswer((_) async {});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [emailTemplateRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(home: AdminEmailTemplatesPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Par défaut'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('tpl-footer')), 'Pied');
    await tester.tap(find.text('Enregistrer le pied de page'));
    await tester.pumpAndSettle();
    verify(() => repo.saveFooter('Pied')).called(1);
  });
}

class _FakeContext extends Fake implements BuildContext {}
