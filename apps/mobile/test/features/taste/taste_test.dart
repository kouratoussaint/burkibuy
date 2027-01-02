import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/features/admin/data/rules_repository.dart';
import 'package:burkibuy/features/catalog/data/shop_repository.dart';
import 'package:burkibuy/features/catalog/domain/shop_models.dart';
import 'package:burkibuy/features/catalog/presentation/shop/shop_providers.dart';
import 'package:burkibuy/features/taste/taste.dart';
import 'package:burkibuy/features/taste/taste_pages.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends Mock implements TasteRepository {}

class _Shop extends Mock implements ShopRepository {}

class _Rules extends Mock implements RulesRepository {}

ShopProduct _p(String id) => ShopProduct(id: id, slug: id, name: id);

void main() {
  late _Repo repo;
  late _Shop shop;
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'shop.feed.v1': ['u1', 'c', 'a'],
    });
    repo = _Repo();
    shop = _Shop();
    when(shop.recentlyViewed).thenAnswer((_) async => ['v1']);
    when(() => repo.feed(any())).thenAnswer((_) async => ['b', 'c']);
    when(
      () => repo.log(
        productId: any(named: 'productId'),
        categoryId: any(named: 'categoryId'),
      ),
    ).thenAnswer((_) async {});
  });

  ProviderContainer container({String? user = 'u1', bool guest = false}) {
    final c = ProviderContainer(
      overrides: [
        tasteRepositoryProvider.overrideWithValue(repo),
        shopRepositoryProvider.overrideWithValue(shop),
        currentUserIdProvider.overrideWithValue(user),
        isGuestProvider.overrideWithValue(guest),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  test('ordre du serveur d’abord, le reste ensuite ; articles disparus ignorés', () {
    final all = [_p('a'), _p('b'), _p('c'), _p('d')];
    expect(orderByFeed(all, ['c', 'x', 'a']).map((p) => p.id), ['c', 'a', 'b', 'd']);
    expect(orderByFeed(all, const []), same(all));
    expect(const ShopFilter().isPlain, isTrue);
    expect(const ShopFilter(sort: ShopSort.priceAsc).isPlain, isFalse);
    expect(const ShopFilter(brand: 'HP').isPlain, isFalse);
  });

  test('dernier ordre connu hors connexion ; jamais celui d’un autre compte', () async {
    when(() => repo.feed(any())).thenThrow(Exception('hors connexion'));
    final c = container();
    c.read(feedProvider);
    await settle();
    expect(c.read(feedProvider), ['c', 'a']);
    final other = container(user: 'u2');
    other.read(feedProvider);
    await settle();
    expect(other.read(feedProvider), isEmpty);
  });

  test('un geste change l’ordre au retour sur l’onglet, pas avant', () async {
    final c = container();
    c.read(feedProvider);
    await settle();
    expect(c.read(feedProvider), ['b', 'c']);
    verify(() => repo.feed(['v1'])).called(1);
    final n = c.read(feedProvider.notifier)..refreshIfNeeded();
    await settle();
    verifyNever(() => repo.feed(any()));
    n.log(productId: 'p1');
    await settle();
    verify(() => repo.log(productId: 'p1')).called(1);
    verifyNever(() => repo.feed(any()));
    n.refreshIfNeeded();
    await settle();
    verify(() => repo.feed(any())).called(1);
  });

  test('sans compte : rien n’est envoyé, les articles vus suffisent', () async {
    final c = container(user: null, guest: true);
    c.read(feedProvider);
    await settle();
    c.read(feedProvider.notifier)
      ..log(productId: 'p1')
      ..refreshIfNeeded();
    await settle();
    verifyNever(
      () => repo.log(
        productId: any(named: 'productId'),
        categoryId: any(named: 'categoryId'),
      ),
    );
    verify(() => repo.feed(['v1'])).called(2);
  });

  Future<void> pump(WidgetTester tester, Widget page, {_Rules? rules}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tasteRepositoryProvider.overrideWithValue(repo),
          shopRepositoryProvider.overrideWithValue(shop),
          currentUserIdProvider.overrideWithValue('u1'),
          isGuestProvider.overrideWithValue(false),
          if (rules != null) rulesRepositoryProvider.overrideWithValue(rules),
          myPermissionsProvider.overrideWith((ref) async => {'settings.manage'}),
        ],
        child: MaterialApp(home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('compte : goûts visibles, effacés, coupés', (tester) async {
    var t = (open: true, on: true, names: ['Ordinateurs', 'Robes']);
    when(repo.mine).thenAnswer((_) async => t);
    when(repo.clear).thenAnswer((_) async => t = (open: true, on: true, names: <String>[]));
    when(() => repo.turn(on: false)).thenAnswer((_) async => t = (open: true, on: false, names: <String>[]));
    await pump(tester, const Scaffold(body: TastePanel()));
    expect(find.text('En ce moment : Ordinateurs, Robes.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('taste-clear')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Rien pour le moment'), findsOneWidget);
    expect(find.byKey(const ValueKey('taste-clear')), findsNothing);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    verify(() => repo.turn(on: false)).called(1);
    expect(find.textContaining('Coupé'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('compte : rien quand BurkiBuy a coupé la fonction', (tester) async {
    when(repo.mine).thenAnswer((_) async => (open: false, on: true, names: <String>[]));
    await pump(tester, const Scaffold(body: TastePanel()));
    expect(find.byType(Switch), findsNothing);
  });

  testWidgets('console : le total doit faire dix, puis enregistré', (tester) async {
    final rules = _Rules();
    when(rules.settings).thenAnswer(
      (_) async => {
        'reco.taste': {'on': true, 'same': 5, 'near': 3, 'other': 2},
      },
    );
    when(() => rules.save(any())).thenAnswer((_) async {});
    await pump(tester, const AdminTastePage(), rules: rules);
    expect(find.text('Total : 10 articles'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('taste-same')), '6');
    await tester.pumpAndSettle();
    expect(find.text('Le total doit faire 10 articles (11 ici).'), findsOneWidget);
    await tester.tap(find.text('Enregistrer'));
    verifyNever(() => rules.save(any()));
    await tester.enterText(find.byKey(const ValueKey('taste-other')), '1');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    verify(
      () => rules.save({
        'reco.taste': {'on': true, 'same': 6, 'near': 3, 'other': 1},
      }),
    ).called(1);
    await tester.pump(const Duration(seconds: 6));
  });
}
