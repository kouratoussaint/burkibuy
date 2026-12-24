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
    expect(find.text('12 destinataires · 0 annonce sur 2 ces 7 derniers jours.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('ann-title')), 'Nouvelle collection');
    await tester.enterText(find.byKey(const ValueKey('ann-message')), 'Les T-shirts sont arrivés !');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ann-send')));
    await tester.pumpAndSettle();
    verify(
      () => repo.send(
        title: 'Nouvelle collection',
        message: 'Les T-shirts sont arrivés !',
        audience: 'all',
        productId: null,
      ),
    ).called(1);
  });
}
