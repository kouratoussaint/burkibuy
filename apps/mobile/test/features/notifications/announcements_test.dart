import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/features/notifications/data/announcements_repository.dart';
import 'package:burkibuy/features/notifications/presentation/announcements_tile.dart';

class _Repo extends Mock implements AnnouncementsRepository {}

void main() {
  late _Repo repo;
  setUp(() {
    repo = _Repo();
    when(() => repo.preview(any(), any())).thenAnswer((_) async => (recipients: 12, weeklyMax: 2, sentThisWeek: 0));
    when(repo.list).thenAnswer((_) async => const <AnnouncementItem>[]);
    when(
      () => repo.send(
        title: any(named: 'title'),
        message: any(named: 'message'),
        audience: any(named: 'audience'),
        productId: any(named: 'productId'),
        target: any(named: 'target'),
        at: any(named: 'at'),
      ),
    ).thenAnswer((_) async => 12);
  });
  tearDown(MmToast.hide);

  testWidgets('annonce (C5) : destinataires, envoi à tous', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [announcementsRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: AnnouncementsTile())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('12 personnes peuvent la recevoir. 0 annonce sur 2 ces 7 derniers jours.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('ann-title')), 'Nouvelle collection');
    await tester.enterText(find.byKey(const ValueKey('ann-message')), 'Les T-shirts sont arrivés !');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('ann-send')));
    await tester.tap(find.byKey(const ValueKey('ann-send')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ann-confirm')));
    await tester.pumpAndSettle();
    verify(
      () => repo.send(
        title: 'Nouvelle collection',
        message: 'Les T-shirts sont arrivés !',
        audience: 'all',
        productId: null,
        target: 'home',
        at: null,
      ),
    ).called(1);
  });

  testWidgets('modèle Promo, annonces envoyées et programmées (lot 3)', (tester) async {
    final at = DateTime(2026, 12, 31, 9);
    when(repo.list).thenAnswer(
      (_) async => [
        (id: 'a1', title: 'Fêtes', audience: 'all', product: null, scheduled: true, received: 0, read: 0, sentAt: at),
        (
          id: 'a2',
          title: 'Promo',
          audience: 'loyal',
          product: null,
          scheduled: false,
          received: 8,
          read: 3,
          sentAt: at,
        ),
      ],
    );
    when(() => repo.cancel('a1')).thenAnswer((_) async {});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [announcementsRepositoryProvider.overrideWithValue(repo)],
        child: const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: AnnouncementsTile())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Promo'));
    await tester.pumpAndSettle();
    expect(find.text('La page Promo'), findsOneWidget);
    expect(find.text('Programmée'), findsOneWidget);
    expect(find.textContaining('3 lues sur 8'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('ann-cancel-a1')));
    await tester.tap(find.byKey(const ValueKey('ann-cancel-a1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ann-confirm')));
    await tester.pumpAndSettle();
    verify(() => repo.cancel('a1')).called(1);
  });
}
