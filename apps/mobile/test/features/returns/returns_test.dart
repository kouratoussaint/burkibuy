import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_widgets.dart' show catalogImageLoaderProvider;
import 'package:burkibuy/features/returns/return_pages.dart';
import 'package:burkibuy/features/returns/return_widgets.dart';
import 'package:burkibuy/features/returns/returns.dart';
import 'package:burkibuy/features/returns/seller_returns_pages.dart';
import 'package:burkibuy/features/returns/team_returns_pages.dart';

class _Repo extends Mock implements ReturnsRepository {}

ReturnInfo info(String stage, [Map<String, dynamic> more = const {}]) => ReturnInfo.fromJson({
  'id': 'r1',
  'order_id': 'o1',
  'order_item_id': 'i1',
  'order_number': 'BB-000214',
  'stage': stage,
  'reason': 'size',
  'wish': 'refund',
  'created_at': '2026-12-24T03:10:00Z',
  'refund_fcfa': 18000,
  'refund_by': 'team',
  'client_pays': true,
  'shop': {'id': 's1', 'name': 'Awa Mode', 'city': 'Bobo-Dioulasso', 'is_platform': false},
  'item': {'name': 'Robe longue', 'options': 'Taille M, Vert', 'total_fcfa': 18000, 'thumb': null, 'quantity': 1},
  'customer': 'Traoré Moussa',
  'thread': [
    {'author': 'client', 'body': 'Trop serrée', 'photo': 'o1/a.jpg', 'at': '2026-12-24T03:10:00Z'},
  ],
  ...more,
});

void main() {
  late _Repo repo;
  setUpAll(() => registerFallbackValue(info('shop')));
  setUp(() => repo = _Repo());
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, Widget page, {Set<String> perms = const {}}) async {
    tester.view.physicalSize = const Size(390, 1700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => page),
        GoRoute(
          path: SellerReturnPage.route,
          builder: (_, s) => SellerReturnPage(id: s.pathParameters['id']!),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          returnsRepositoryProvider.overrideWithValue(repo),
          currentUserIdProvider.overrideWithValue('u1'),
          myPermissionsProvider.overrideWith((_) async => perms),
          catalogImageLoaderProvider.overrideWithValue(
            (url, {required fit, required decodeWidth, required placeholder}) => placeholder,
          ),
        ],
        child: MaterialApp.router(theme: MmTheme.light(), routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('étapes et temps restant', () {
    final now = DateTime.utc(2026, 12, 25, 12);
    expect(returnTimeLeft(now.add(const Duration(hours: 5, minutes: 20)), now: now), '5 h 20');
    expect(returnTimeLeft(now.add(const Duration(hours: 41, minutes: 9)), now: now), '41 h');
    expect(returnTimeLeft(now.subtract(const Duration(minutes: 1)), now: now), '');
    expect(ReturnStage.parse('to_refund').active, isTrue);
    expect(ReturnStage.parse('rejected').finished, isTrue);
    expect(ReturnStage.parse('refused').finished, isFalse);
    expect(teamStatus(info('team', {'why': 'no_answer'}), 48).label, 'Sans réponse en 48 h');
    expect(shopStatus(info('to_refund')).label, 'BurkiBuy rembourse');
    expect(shopStatus(info('to_refund', {'refund_by': 'shop'})).label, 'À rembourser');
  });

  testWidgets('vendeur : liste, réponse obligatoire, refus', (tester) async {
    final due = DateTime.now().add(const Duration(hours: 5)).toUtc().toIso8601String();
    when(() => repo.shop()).thenAnswer(
      (_) async => ReturnList(
        items: [
          info('shop', {'due_at': due}),
          info('to_receive', {'id': 'r2'}),
        ],
        counts: const {'to_answer': 1, 'open': 1, 'done': 0},
      ),
    );
    when(() => repo.shopReturn('r1')).thenAnswer((_) async => info('shop', {'due_at': due}));
    when(
      () => repo.answer(
        'r1',
        accept: any(named: 'accept'),
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async {});
    await pump(tester, const SellerReturnsPage());
    expect(find.text('À répondre 1'), findsOneWidget);
    expect(find.textContaining('Sans réponse en 48 h'), findsOneWidget);
    expect(find.text('À recevoir'), findsOneWidget, reason: 'en cours, sous la liste');
    await tester.tap(find.byKey(const ValueKey('return-r1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Trop serrée'), findsOneWidget);
    expect(find.textContaining('à la charge du client'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('answer-send')));
    await tester.pump();
    verifyNever(
      () => repo.answer(
        any(),
        accept: any(named: 'accept'),
        note: any(named: 'note'),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('choice-no')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('answer-note')), 'Elle a été portée.');
    await tester.tap(find.byKey(const ValueKey('answer-send')));
    await tester.pumpAndSettle();
    verify(() => repo.answer('r1', accept: false, note: 'Elle a été portée.')).called(1);
  });

  testWidgets('vendeur : article reçu, hors stock ; puis argent rendu', (tester) async {
    var stage = 'to_receive';
    when(() => repo.shopReturn('r1'))
        .thenAnswer((_) async => info(stage, {'refund_by': 'shop', 'phone': '+22670000003'}));
    when(
      () => repo.step(
        'r1',
        any(),
        note: any(named: 'note'),
        restock: any(named: 'restock'),
      ),
    ).thenAnswer((_) async {
      stage = 'to_refund';
    });
    await pump(tester, const SellerReturnPage(id: 'r1'));
    expect(find.text('WhatsApp'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('return-next')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('restock')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('received-confirm')));
    await tester.pumpAndSettle();
    verify(() => repo.step('r1', 'received', restock: false)).called(1);
    await tester.tap(find.byKey(const ValueKey('return-next')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('finish-confirm')));
    await tester.pumpAndSettle();
    verify(() => repo.step('r1', 'refunded')).called(1);
  });

  testWidgets('client : conteste un refus, avec une explication', (tester) async {
    when(() => repo.mine()).thenAnswer(
      (_) async => [
        info('refused', {'note': 'Portée', 'contest_until': '2026-12-28T16:05:00Z'}),
      ],
    );
    when(() => repo.contest(any(), any())).thenAnswer((_) async {});
    await pump(tester, const ReturnPage(id: 'r1'));
    expect(find.text('Refusé'), findsOneWidget);
    expect(find.textContaining('28/12/2026'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('contest-send')));
    await tester.pump();
    verifyNever(() => repo.contest(any(), any()));
    await tester.enterText(find.byKey(const ValueKey('contest-note')), 'La tache était là');
    await tester.tap(find.byKey(const ValueKey('contest-send')));
    await tester.pumpAndSettle();
    verify(() => repo.contest(any(), 'La tache était là')).called(1);
  });

  testWidgets('équipe : trancher avec un motif ; sans droit, page fermée', (tester) async {
    when(() => repo.team(any())).thenAnswer(
      (_) async => ReturnList(
        items: [
          info('team', {'why': 'contest'}),
        ],
        counts: const {'to_decide': 1, 'at_shops': 0, 'to_finish': 0, 'done': 0},
      ),
    );
    when(
      () => repo.decide(
        any(),
        accept: any(named: 'accept'),
        note: any(named: 'note'),
      ),
    ).thenAnswer((_) async {});
    await pump(tester, const AdminReturnsPage());
    expect(find.textContaining('Gérer les commandes'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, const AdminReturnsPage(), perms: {'orders.manage'});
    expect(find.text('À trancher 1'), findsOneWidget);
    await tester.tap(find.text('Le client conteste'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('decide-send')));
    await tester.pump();
    verifyNever(
      () => repo.decide(
        any(),
        accept: any(named: 'accept'),
        note: any(named: 'note'),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('decide-note')), 'L’étiquette est là. Rendez-la à Belleville.');
    await tester.tap(find.byKey(const ValueKey('decide-send')));
    await tester.pumpAndSettle();
    verify(() => repo.decide('r1', accept: true, note: 'L’étiquette est là. Rendez-la à Belleville.')).called(1);
  });
}
