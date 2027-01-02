import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/questions/questions.dart';
import 'package:burkibuy/features/questions/questions_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements QuestionsRepository {}

ProductQuestion _q(String id, {String? answer, bool hidden = false}) => ProductQuestion(
  id: id,
  question: 'La taille $id est disponible ?',
  author: 'Awa S.',
  at: DateTime(2027, 1, 2, 10, 5),
  answer: answer,
  answerBy: answer == null ? null : 'Awa Mode',
  productId: 'p1',
  product: 'Robe en Faso Dan Fani',
  hidden: hidden,
);

void main() {
  late _Repo repo;
  setUp(() => repo = _Repo());

  Future<void> pump(WidgetTester tester, Widget page, {bool guest = false}) async {
    tester.view
      ..physicalSize = const Size(390, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          questionsRepositoryProvider.overrideWithValue(repo),
          isGuestProvider.overrideWithValue(guest),
          currentUserIdProvider.overrideWithValue('u1'),
        ],
        child: MaterialApp(home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  const section = Scaffold(
    body: SingleChildScrollView(child: ProductQuestionsSection(productId: 'p1', mine: false)),
  );

  testWidgets('article : réponse visible, question envoyée', (tester) async {
    when(() => repo.forProduct('p1')).thenAnswer(
      (_) async => ProductQuestions(enabled: true, count: 1, items: [_q('42', answer: 'Oui, il en reste trois.')]),
    );
    when(() => repo.ask(any(), any())).thenAnswer((_) async {});
    await pump(tester, section);
    expect(find.text('Oui, il en reste trois.'), findsOneWidget);
    expect(find.text('Awa Mode'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('question-ask')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('question-text')), 'Livrez-vous à Koudougou ?');
    await tester.pump();
    await tester.tap(find.text('Envoyer'));
    await tester.pumpAndSettle();
    verify(() => repo.ask('p1', 'Livrez-vous à Koudougou ?')).called(1);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('article : rien si les questions sont coupées ; compte demandé à un visiteur', (tester) async {
    when(() => repo.forProduct('p1')).thenAnswer((_) async => const ProductQuestions());
    await pump(tester, section);
    expect(find.byKey(const ValueKey('question-ask')), findsNothing);
  });

  testWidgets('visiteur : compte demandé', (tester) async {
    when(() => repo.forProduct('p1')).thenAnswer((_) async => const ProductQuestions(enabled: true));
    await pump(tester, section, guest: true);
    await tester.tap(find.byKey(const ValueKey('question-ask')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Créez un compte pour poser votre question'), findsOneWidget);
  });

  testWidgets('vendeur : répondre et signaler', (tester) async {
    when(() => repo.inbox(team: false, filter: 'todo'))
        .thenAnswer((_) async => QuestionInbox(counts: const {'todo': 1, 'answered': 4}, items: [_q('40')]));
    when(() => repo.answer(any(), any())).thenAnswer((_) async {});
    when(() => repo.report(any())).thenAnswer((_) async {});
    await pump(tester, const ShopQuestionsPage());
    expect(find.text('À répondre 1'), findsOneWidget);
    expect(find.text('Signalées 0'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('answer-40')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('question-text')), 'Oui.');
    await tester.pump();
    await tester.tap(find.text('Publier la réponse'));
    await tester.pumpAndSettle();
    verify(() => repo.answer('40', 'Oui.')).called(1);
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.byKey(const ValueKey('report-40')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Signaler'));
    await tester.pumpAndSettle();
    verify(() => repo.report('40')).called(1);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('équipe : masquer avec un motif', (tester) async {
    when(() => repo.inbox(team: true, filter: 'todo')).thenAnswer((_) async => QuestionInbox(items: [_q('41')]));
    when(
      () => repo.setVisible(
        any(),
        visible: any(named: 'visible'),
        reason: any(named: 'reason'),
      ),
    ).thenAnswer((_) async {});
    await pump(tester, const Scaffold(body: QuestionsInbox(team: true)));
    await tester.tap(find.text('Masquer'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Propos déplacés');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'Masquer'));
    await tester.pumpAndSettle();
    verify(() => repo.setVisible('41', visible: false, reason: 'Propos déplacés')).called(1);
    await tester.pump(const Duration(seconds: 5));
  });
}
