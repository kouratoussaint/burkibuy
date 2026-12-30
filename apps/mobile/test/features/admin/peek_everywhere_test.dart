import 'package:burkibuy/features/admin/presentation/peek.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Aperçu à l'appui sur un nom, partout (B88) : sous la ligne, une zone à la fois ; feuille du bas sans ligne.
void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    ProviderScope(
      overrides: [
        peekProvider.overrideWith(
          (ref, key) async => switch (key.type) {
            PeekType.product => {
              'id': key.id,
              'name': 'Savon noir',
              'shop': 'Karité du Nord',
              'price_fcfa': 2500,
              'rating': 4.5,
              'reviews': 2,
              'in_stock': true,
              'slug': 'savon',
            },
            PeekType.shop => {'id': key.id, 'name': 'Karité du Nord', 'products': 12, 'verified': true, 'reviews': 0},
            _ => null,
          },
        ),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );

  testWidgets('un appui ouvre la carte sous la ligne, un second la ferme, une seule à la fois', (tester) async {
    await pump(
      tester,
      const PeekScope(
        child: Column(
          children: [
            PeekName('Savon', type: PeekType.product, id: 'p1', side: PeekSide.client),
            PeekName('Karité', type: PeekType.shop, id: 's1', side: PeekSide.client),
          ],
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('peek-product-p1')));
    await tester.pumpAndSettle();
    expect(find.text('Savon noir'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('peek-shop-s1')));
    await tester.pumpAndSettle();
    expect(find.text('Savon noir'), findsNothing);
    expect(find.text('Karité du Nord'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('peek-shop-s1')));
    await tester.pumpAndSettle();
    expect(find.text('Karité du Nord'), findsNothing);
  });

  testWidgets('sans ligne : feuille du bas ; sans identifiant : simple texte', (tester) async {
    await pump(
      tester,
      const Column(
        children: [
          PeekName('Savon', type: PeekType.product, id: 'p1', side: PeekSide.client),
          PeekName('Article supprimé', type: PeekType.product, id: null),
        ],
      ),
    );
    await tester.tap(find.text('Article supprimé'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    await tester.tap(find.byKey(const ValueKey('peek-product-p1')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Savon noir'), findsOneWidget);
  });
}
