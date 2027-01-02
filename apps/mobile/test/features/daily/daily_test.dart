import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/admin/data/rules_repository.dart';
import 'package:burkibuy/features/daily/admin_daily_page.dart';
import 'package:burkibuy/features/daily/daily.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Rules extends Mock implements RulesRepository {}

class _Daily extends Mock implements DailyRepository {}

void main() {
  test('lien du rendez-vous : écran et envoi séparés', () {
    expect(splitDailyRoute('/offre-du-jour?rdv=s1'), (route: '/offre-du-jour', sendId: 's1'));
    expect(splitDailyRoute('/admin/avis?vue=questions&rdv=s2'), (route: '/admin/avis?vue=questions', sendId: 's2'));
    expect(splitDailyRoute('/commandes/1?a=b'), (route: '/commandes/1?a=b', sendId: null));
  });

  test('réglage illisible : valeurs de départ', () {
    expect(DailyPlan.fromJson(null).time, '18:30');
    expect(
      DailyPlan.fromJson({
        'on': true,
        'week': ['deal'],
      }).week,
      hasLength(7),
    );
  });

  Future<void> pump(WidgetTester tester, Widget page, _Rules rules, _Daily daily) async {
    tester.view
      ..physicalSize = const Size(390, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          rulesRepositoryProvider.overrideWithValue(rules),
          dailyRepositoryProvider.overrideWithValue(daily),
          myPermissionsProvider.overrideWith((ref) async => {'settings.manage'}),
        ],
        child: MaterialApp(home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('console : changer le sujet du dimanche, essai, enregistrer', (tester) async {
    final rules = _Rules(), daily = _Daily();
    when(rules.settings).thenAnswer((_) async => {'daily.rdv': const DailyPlan().toJson()});
    when(() => rules.save(any())).thenAnswer((_) async {});
    when(daily.test).thenAnswer((_) async => 'L’offre du jour : 2 000 F de moins');
    await pump(tester, const AdminDailyPage(), rules, daily);
    expect(find.text('18:30'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('daily-day-6')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('topic-new')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('daily-test')));
    await tester.pumpAndSettle();
    verify(daily.test).called(1);
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    final saved = verify(() => rules.save(captureAny())).captured.single as Map<String, dynamic>;
    expect((saved['daily.rdv'] as Map)['week'], ['deal', 'new', 'favorites', 'deal', 'shop', 'deal', 'new']);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('résultats : parts ouvertes', (tester) async {
    final daily = _Daily();
    when(() => daily.results(any())).thenAnswer(
      (_) async => const DailyResults(
        sent: 200,
        people: 50,
        opened: 50,
        orders: 4,
        sales: 32000,
        topics: [(topic: 'deal', sent: 100, opened: 40, orders: 3)],
      ),
    );
    await pump(tester, const AdminDailyResultsPage(), _Rules(), daily);
    expect(find.text('25 %'), findsOneWidget);
    expect(find.text('40 % ouvertes, 3 commandes'), findsOneWidget);
  });
}
