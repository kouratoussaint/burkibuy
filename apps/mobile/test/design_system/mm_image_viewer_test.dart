import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:burkibuy/design_system/components/mm_image_viewer.dart';

void main() {
  testWidgets('lecteur interne : titre, rotation, fermeture (la capture ne sort pas de l’application)', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showMmImageViewer(context, url: 'https://x.test/c.png', title: 'Capture de la transaction'),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    expect(find.text('Capture de la transaction'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('viewer-rotate')));
    await tester.pump();
    expect(tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, 1);
    await tester.tap(find.byKey(const ValueKey('viewer-close')));
    await tester.pumpAndSettle();
    expect(find.text('ouvrir'), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsNothing);
  });
}
