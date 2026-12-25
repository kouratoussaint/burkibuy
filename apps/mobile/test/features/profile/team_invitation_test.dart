import 'package:burkibuy/features/admin/data/admin_users_repository.dart' show AdminFailure;
import 'package:burkibuy/features/profile/team_invitation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

import 'package:burkibuy/design_system/components/mm_toast.dart';

class _Repo extends Mock implements TeamInvitationRepository {}

void main() {
  late _Repo repo;
  var accepted = 0;
  setUp(() {
    accepted = 0;
    repo = _Repo();
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [teamInvitationRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: Scaffold(body: TeamInvitationCard(onAccepted: () => accepted++)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sans invitation : rien', (tester) async {
    when(repo.mine).thenAnswer((_) async => null);
    await pump(tester);
    expect(find.byKey(const ValueKey('team-invitation')), findsNothing);
  });

  testWidgets('accepter : rôle reçu, la carte disparaît, les droits sont relus', (tester) async {
    TeamInvitation? invitation = (id: 'i1', roles: ['Modérateur']);
    when(repo.mine).thenAnswer((_) async => invitation);
    when(() => repo.answer('i1', accept: true)).thenAnswer((_) async => invitation = null);
    await pump(tester);
    expect(find.text('Votre rôle : Modérateur'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('invitation-accept')));
    await tester.pumpAndSettle();
    verify(() => repo.answer('i1', accept: true)).called(1);
    expect(accepted, 1);
    expect(find.byKey(const ValueKey('team-invitation')), findsNothing);
  });

  testWidgets('refuser ; erreur du serveur montrée', (tester) async {
    when(repo.mine).thenAnswer((_) async => (id: 'i1', roles: ['Livreur', 'Vendeur(se)']));
    when(() => repo.answer('i1', accept: false)).thenThrow(const AdminFailure('Invitation introuvable ou expirée.'));
    await pump(tester);
    expect(find.text('Vos rôles : Livreur, Vendeur(se)'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('invitation-refuse')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Invitation introuvable ou expirée.'), findsOneWidget);
    expect(accepted, 0);
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });
}
