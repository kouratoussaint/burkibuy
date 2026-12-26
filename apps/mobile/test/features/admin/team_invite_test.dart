import 'package:burkibuy/design_system/components/mm_toast.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/features/admin/data/admin_users_repository.dart';
import 'package:burkibuy/features/admin/presentation/admin_users_page.dart';
import 'package:burkibuy/features/admin/presentation/team_invite_pages.dart';
import 'package:burkibuy/features/orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements AdminUsersRepository {}

/// admin_roles vu par un gérant : il a les droits du livreur, pas ceux du caissier.
Map<String, dynamic> _roles({bool admin = false}) => {
  'can_edit': false,
  'is_admin': admin,
  'invitation_days': 7,
  'permissions': [
    {'code': 'deliveries.manage', 'description': '', 'mine': true},
    {'code': 'payments.record', 'description': '', 'mine': admin},
    {'code': 'users.manage', 'description': '', 'mine': true},
  ],
  'roles': [
    {
      'code': 'super_admin',
      'name': 'Administrateur',
      'description': 'Tout',
      'active': true,
      'locked': true,
      'permissions': ['deliveries.manage', 'payments.record', 'users.manage'],
    },
    {
      'code': 'caissier',
      'name': 'Caissier(ère)',
      'description': 'Encaissements',
      'active': true,
      'locked': false,
      'permissions': ['payments.record', 'deliveries.manage'],
    },
    {
      'code': 'livraison',
      'name': 'Livreur',
      'description': 'Ses livraisons',
      'active': true,
      'locked': false,
      'permissions': ['deliveries.manage'],
    },
    {'code': 'designer', 'name': 'Designer', 'active': false, 'locked': false, 'permissions': const <String>[]},
  ],
};

SentInvitation _invitation({
  String id = 'i1',
  String email = 'issouf@exemple.bf',
  List<String> roles = const ['livraison'],
  bool expired = false,
}) => SentInvitation.fromJson({
  'id': id,
  'email': email,
  'roles': roles,
  'created_at': '2026-12-26T09:12:00Z',
  'expires_at': '2027-01-02T09:12:00Z',
  'expired': expired,
  'invited_by': 'Kaboré Awa',
  'message': 'Bonjour, BurkiBuy vous invite.',
  'email_status': 'pending',
});

void main() {
  late _Repo repo;
  late List<SentInvitation> sent;
  final opened = <Uri>[];
  setUp(() {
    repo = _Repo();
    sent = [];
    opened.clear();
    when(repo.listRoles).thenAnswer(
      (_) async => const [
        AdminRole(code: 'livraison', name: 'Livreur'),
        AdminRole(code: 'caissier', name: 'Caissier(ère)'),
      ],
    );
    when(repo.teamOverview)
        .thenAnswer((_) async => (roles: <String, int>{}, staff: 1, clients: 1, guests: 0, suspended: 0));
    when(
      () => repo.listUsers(
        search: any(named: 'search'),
        staffOnly: any(named: 'staffOnly'),
        page: any(named: 'page'),
        filter: any(named: 'filter'),
      ),
    ).thenAnswer((_) async => const []);
    when(repo.teamRoles).thenAnswer((_) async => TeamRoles.fromJson(_roles()));
    when(repo.invitations).thenAnswer((_) async => sent);
    when(() => repo.invite(any(), any())).thenAnswer((i) async {
      sent = [
        _invitation(
          email: i.positionalArguments[0] as String,
          roles: List.of(i.positionalArguments[1] as List<String>),
        ),
      ];
    });
    when(() => repo.cancelInvitation(any())).thenAnswer((_) async => sent = []);
  });
  tearDown(MmToast.hide);

  Future<void> pump(WidgetTester tester, {Size size = const Size(390, 1100), double scale = 1}) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          adminUsersRepositoryProvider.overrideWithValue(repo),
          externalLinkLauncherProvider.overrideWithValue((uri) async {
            opened.add(uri);
            return true;
          }),
        ],
        child: MaterialApp.router(
          theme: MmTheme.light(),
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          routerConfig: GoRouter(
            initialLocation: '/admin/utilisateurs',
            routes: [
              GoRoute(path: '/admin/utilisateurs', builder: (_, _) => const AdminUsersPage()),
              GoRoute(
                path: TeamInvitePage.route,
                builder: (_, s) => TeamInvitePage(email: s.extra as String?),
              ),
              GoRoute(
                path: TeamInvitationPage.route,
                builder: (_, s) => TeamInvitationPage(id: s.pathParameters['id']!),
              ),
              GoRoute(
                path: TeamNotifyPage.route,
                builder: (_, s) => TeamNotifyPage(id: s.pathParameters['id']!),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('rôles : du plus simple au plus étendu, désactivés cachés, droits que l’on n’a pas verrouillés', () {
    final r = TeamRoles.fromJson(_roles());
    expect(
      [for (final x in r.roles) (x.code, x.grantable)],
      [('livraison', true), ('caissier', false), ('super_admin', false)],
    );
    expect(TeamRoles.fromJson(_roles(admin: true)).roles.every((x) => x.grantable), isTrue);
  });

  testWidgets('inviter : adresse et rôle demandés, puis message à envoyer ou copier', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') copied = (c.arguments as Map)['text'] as String;
      return null;
    });
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('team-invite')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('invite-send')));
    await tester.pumpAndSettle();
    expect(find.text('Indiquez une adresse e-mail complète.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), ' issouf@exemple.bf ');
    await tester.tap(find.byKey(const ValueKey('invite-send')));
    await tester.pumpAndSettle();
    expect(find.text('Choisissez au moins un rôle.'), findsOneWidget);
    verifyNever(() => repo.invite(any(), any()));
    // Rôle verrouillé : rien ne se coche.
    expect(find.text('Seul un administrateur peut donner ce rôle'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('role-super_admin')));
    await tester.tap(find.byKey(const ValueKey('role-livraison')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('invite-send')));
    await tester.pumpAndSettle();
    verify(() => repo.invite('issouf@exemple.bf', ['livraison'])).called(1);
    expect(find.text('Prévenez issouf@exemple.bf'), findsOneWidget);
    expect(find.text('Kaboré Awa'), findsOneWidget);
    expect(find.text('Un e-mail part aussi vers cette adresse.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('notify-whatsapp')));
    await tester.pumpAndSettle();
    expect(opened.single.host, 'wa.me');
    expect(opened.single.queryParameters['text'], 'Bonjour, BurkiBuy vous invite.');
    await tester.tap(find.byKey(const ValueKey('notify-copy')));
    await tester.pumpAndSettle();
    expect(copied, 'Bonjour, BurkiBuy vous invite.');
    await tester.tap(find.byKey(const ValueKey('notify-done')));
    await tester.pumpAndSettle();
    expect(find.text('En attente de réponse'), findsOneWidget);
    expect(find.text('Valable jusqu’au 02/01/2027\nE-mail en cours d’envoi'), findsOneWidget);
  });

  testWidgets('invitation expirée : renvoyée avec d’autres rôles', (tester) async {
    when(repo.teamRoles).thenAnswer((_) async => TeamRoles.fromJson(_roles(admin: true)));
    sent = [_invitation(expired: true)];
    await pump(tester);
    expect(find.text('Expirée'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('invitation-i1')));
    await tester.pumpAndSettle();
    expect(find.text('Renvoyer donne 7 jours de plus, avec les rôles cochés.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('role-caissier')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('invitation-resend')));
    await tester.pumpAndSettle();
    verify(() => repo.invite('issouf@exemple.bf', ['caissier', 'livraison'])).called(1);
    expect(find.text('Invitation envoyée'), findsOneWidget);
    expect(find.text('Livreur, Caissier(ère)'), findsNothing);
    expect(find.text('Caissier(ère), Livreur'), findsOneWidget);
  });

  testWidgets('annuler : confirmation, puis la ligne disparaît ; erreur du serveur montrée', (tester) async {
    sent = [_invitation()];
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('invitation-i1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('invitation-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Garder'));
    await tester.pumpAndSettle();
    verifyNever(() => repo.cancelInvitation(any()));
    when(() => repo.invite(any(), any())).thenThrow(const AdminFailure('Cette personne fait déjà partie de l’équipe.'));
    await tester.tap(find.byKey(const ValueKey('invitation-resend')));
    await tester.pumpAndSettle();
    expect(find.text('Cette personne fait déjà partie de l’équipe.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('invitation-cancel')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('invitation-cancel-confirm')));
    await tester.pumpAndSettle();
    verify(() => repo.cancelInvitation('i1')).called(1);
    expect(find.text('En attente de réponse'), findsNothing);
  });

  testWidgets('invitation déjà acceptée : écran clair, retour à l’équipe', (tester) async {
    sent = [_invitation()];
    await pump(tester);
    sent = [];
    final container = ProviderScope.containerOf(tester.element(find.byType(AdminUsersPage)));
    await tester.tap(find.byKey(const ValueKey('invitation-i1')));
    await tester.pumpAndSettle();
    container.invalidate(teamInvitationsProvider);
    await tester.pumpAndSettle();
    expect(find.text('Invitation introuvable'), findsOneWidget);
    await tester.tap(find.text('Retour à l’équipe'));
    await tester.pumpAndSettle();
    expect(find.byType(AdminUsersPage), findsOneWidget);
  });

  testWidgets('petit écran et grand texte : rien ne déborde', (tester) async {
    sent = [_invitation(email: 'une.adresse.vraiment.tres.longue@exemple-burkina.bf')];
    await pump(tester, size: const Size(320, 640), scale: 1.3);
    // La carte passe sous la barre du bas : on fait défiler la liste.
    await tester.drag(find.text('En attente de réponse'), const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('invitation-i1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('invitation-resend')));
    await tester.pumpAndSettle();
    expect(find.text('Votre message'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
