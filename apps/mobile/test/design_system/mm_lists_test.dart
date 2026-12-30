import 'package:burkibuy/design_system/components/mm_lists.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('regroupe sans changer l\'ordre des lignes ; jour en toutes lettres', () {
    final g = mmGroupRows(['b1', 'a1', 'b2'], (r) => (id: r[0], label: r[0]));
    expect([for (final x in g) '${x.id}:${x.rows.join(',')}'], ['b:b1,b2', 'a:a1']);
    expect(mmDayGroup(DateTime(2026, 12, 30, 9)).label, 'Mercredi 30/12/2026');
  });

  testWidgets('groupes : deux ouverts, le troisième se déplie', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              MmGroupedList<String>(
                groups: mmGroupRows(['a', 'b', 'c'], (r) => (id: r, label: 'Boutique $r')),
                detail: (g) => '${g.rows.length} commande',
                row: (r) => Text('ligne $r'),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('ligne b'), findsOneWidget);
    expect(find.text('ligne c'), findsNothing);
    await tester.tap(find.text('Boutique c'));
    await tester.pumpAndSettle();
    expect(find.text('ligne c'), findsOneWidget);
    await tester.tap(find.text('Boutique a'));
    await tester.pumpAndSettle();
    expect(find.text('ligne a'), findsNothing);
  });

  testWidgets('organiser : un seul tri, plusieurs filtres, effacer garde le tri', (tester) async {
    MmOrganized? out;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => out = await showMmOrganize(
              context,
              sections: const [
                MmOrganizeSection('sort', 'Trier', [('recent', 'Plus récentes'), ('amount', 'Montant')]),
                MmOrganizeSection('city', 'Ville', [('O', 'Ouagadougou'), ('B', 'Bobo-Dioulasso')], multiple: true),
              ],
              value: const {
                'sort': {'recent'},
              },
              result: (v) => 'Voir ${v['city']?.length ?? 0}',
            ),
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ouvrir'));
    await tester.pumpAndSettle();
    for (final t in ['Montant', 'Ouagadougou', 'Bobo-Dioulasso']) {
      await tester.tap(find.text(t));
      await tester.pumpAndSettle();
    }
    expect(find.text('Voir 2'), findsOneWidget);
    await tester.tap(find.text('Effacer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ouagadougou'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('organize-apply')));
    await tester.pumpAndSettle();
    expect(out, {
      'sort': {'amount'},
      'city': {'O'},
    });
    expect(out!.keeps('city', 'B'), isFalse);
  });
}
