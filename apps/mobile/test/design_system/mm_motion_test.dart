import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:burkibuy/design_system/components/mm_motion.dart';
import 'package:burkibuy/design_system/components/password_physics.dart';

void main() {
  testWidgets('MmSuccessBurst : la coche se dessine puis reste affichée', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: Center(child: MmSuccessBurst(size: 56))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MmSuccessBurst), findsOneWidget);
    expect(tester.getSize(find.byType(MmSuccessBurst)).width, greaterThanOrEqualTo(56));
  });

  testWidgets('MmLikeBurst et MmBounce : relancés à chaque changement, sans erreur', (tester) async {
    Widget build(int n) => MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            MmLikeBurst(trigger: n, child: const Icon(Icons.favorite)),
            MmBounce(value: n, child: Text('$n')),
          ],
        ),
      ),
    );
    await tester.pumpWidget(build(0));
    await tester.pumpWidget(build(1));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('MmOpenFrom : la place de la carte n\'est rendue qu\'une fois', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox(width: 100, height: 80);
          },
        ),
      ),
    );
    MmOpenFrom.capture(ctx);
    expect(MmOpenFrom.take(), isNotNull);
    expect(MmOpenFrom.take(), isNull);
  });

  testWidgets('PasswordPhysics : l\'échec vide le champ', (tester) async {
    final ctrl = TextEditingController(text: 'abc');
    final physics = PasswordPhysicsController();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PasswordPhysics(
              controller: ctrl,
              physics: physics,
              strength: (_) => 1,
              max: 5,
              child: TextField(controller: ctrl, obscureText: true),
            ),
          ),
        ),
      ),
    );
    var finished = false;
    unawaited(physics.fail().then((_) => finished = true));
    for (var i = 0; i < 1000 && !finished; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(finished, isTrue);
    expect(ctrl.text, isEmpty);
    ctrl.dispose();
  });
}
