import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:burkibuy/design_system/components/mm_banner.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/design_system/theme.dart';

void main() {
  Future<BuildContext> pumpHost(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 780));
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: MmTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    return ctx;
  }

  testWidgets('Règle UI-04 : le toast s\'affiche en haut de l\'écran', (tester) async {
    final ctx = await pumpHost(tester);
    MmToast.show(ctx, 'Profil enregistré', kind: MmBannerKind.success);
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.text('Profil enregistré'));
    expect(rect.top, lessThan(780 / 4));
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  testWidgets('disparaît seul après la durée prévue', (tester) async {
    final ctx = await pumpHost(tester);
    MmToast.show(ctx, 'Appuyez encore pour quitter', duration: const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Appuyez encore pour quitter'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Appuyez encore pour quitter'), findsNothing);
  });

  testWidgets('un seul toast à la fois ; fermeture par appui', (tester) async {
    final ctx = await pumpHost(tester);
    MmToast.show(ctx, 'Premier');
    MmToast.show(ctx, 'Second', kind: MmBannerKind.error);
    await tester.pumpAndSettle();
    expect(find.text('Premier'), findsNothing);
    await tester.tap(find.text('Second'));
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsNothing);
  });

  testWidgets('le toast qui remplace garde sa fermeture automatique', (tester) async {
    final ctx = await pumpHost(tester);
    MmToast.show(ctx, 'Premier');
    await tester.pump();
    MmToast.show(ctx, 'Second');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Second'), findsNothing);
  });
}
