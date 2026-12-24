import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:burkibuy/features/profile/presentation/credits_page.dart';

void main() {
  testWidgets('Crédits : modèles 3D sous licence, polices, composants', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          modelCreditsProvider.overrideWith(
            (ref) async => [
              (
                product: 'Tee-Shirt gratitude',
                credit: {
                  'title': 'T Shirt',
                  'author': 'funlab117',
                  'license': 'CC-BY-4.0',
                  'source': 'https://sketchfab.com/x',
                },
              ),
            ],
          ),
        ],
        child: const MaterialApp(home: CreditsPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('« T Shirt » — funlab117 — licence CC-BY-4.0'), findsOneWidget);
    expect(find.textContaining('Article : Tee-Shirt gratitude · modifié par BurkiBuy.'), findsOneWidget);
    expect(find.textContaining('Open Font License'), findsOneWidget);
    expect(find.textContaining('Playfair Display'), findsOneWidget);
    expect(find.text('Licences des composants open source'), findsOneWidget);
  });
}
