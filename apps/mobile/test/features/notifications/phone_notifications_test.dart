import 'package:burkibuy/core/push/phone_notifications.dart';
import 'package:burkibuy/features/notifications/presentation/blocked_notice.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final calls = <MethodCall>[];
  var allowed = false;
  String? initial;

  setUp(() {
    calls.clear();
    allowed = false;
    initial = null;
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(
      PhoneNotifications.channel,
      (c) async {
        calls.add(c);
        return switch (c.method) {
          'allowed' || 'show' => allowed,
          'initialRoute' => initial,
          _ => null,
        };
      },
    );
  });

  Future<ProviderContainer> pump(WidgetTester tester) async {
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: scope,
        child: const MaterialApp(home: Scaffold(body: BlockedNotice(closable: true))),
      ),
    );
    await tester.pumpAndSettle();
    return scope;
  }

  const title = 'Notifications bloquées sur ce téléphone';

  testWidgets('rappel : après la demande seulement, réglage du téléphone, disparaît une fois autorisé', (tester) async {
    final scope = await pump(tester);
    final blocked = scope.read(notificationsBlockedProvider.notifier);
    await blocked.refresh();
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing, reason: 'l’autorisation n’a pas encore été demandée');
    await blocked.asked();
    await tester.pumpAndSettle();
    expect(find.text(title), findsOneWidget);
    await tester.tap(find.text('Autoriser'));
    expect(calls.last.method, 'openSettings');
    allowed = true;
    await blocked.refresh();
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
  });

  testWidgets('rappel fermé : il ne revient pas tout de suite', (tester) async {
    final scope = await pump(tester);
    await scope.read(notificationsBlockedProvider.notifier).asked();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Fermer'));
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
    scope.invalidate(blockedNoticeHiddenProvider);
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
  });

  test('application ouverte : vraie notification, et ouverture de sa page', () async {
    expect(await PhoneNotifications.show('Commande', 'Acceptée', '/commandes/1'), isFalse);
    allowed = true;
    expect(await PhoneNotifications.show('Commande', 'Acceptée', '/commandes/1'), isTrue);
    expect((calls.last.arguments as Map)['route'], '/commandes/1');
    initial = '/commandes/2';
    final opened = <String>[];
    await PhoneNotifications.onTap(opened.add);
    expect(opened, ['/commandes/2']);
  });
}
