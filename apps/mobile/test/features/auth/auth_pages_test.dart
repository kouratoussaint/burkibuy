import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/router/app_router.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/core/rules/app_guide.dart';
import 'package:burkibuy/features/auth/data/auth_repository.dart';
import 'package:burkibuy/features/auth/presentation/reset_password_page.dart';
import 'package:burkibuy/features/auth/presentation/sign_in_page.dart';
import 'package:burkibuy/features/auth/presentation/splash_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:burkibuy/features/auth/presentation/sign_up_page.dart';
import 'package:burkibuy/features/auth/presentation/verify_email_page.dart';

class _MockAuth extends Mock implements AuthRepository {}

/// Monte une page avec un routeur minimal qui enregistre les navigations.
Future<List<String>> _pump(
  WidgetTester tester,
  Widget page,
  AuthRepository repo, {
  AppGuide guide = const AppGuide(),
}) async {
  final visited = <String>[];
  final router = GoRouter(
    initialLocation: '/test',
    routes: [
      GoRoute(path: '/test', builder: (_, _) => page),
      for (final path in [
        Routes.home,
        Routes.signIn,
        Routes.signUp,
        Routes.verifyEmail,
        Routes.forgotPassword,
        Routes.onboarding,
      ])
        GoRoute(
          path: path,
          builder: (_, state) {
            visited.add(state.uri.toString());
            return const Scaffold(body: Text('destination'));
          },
        ),
    ],
  );
  await tester.binding.setSurfaceSize(const Size(400, 1400));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [authRepositoryProvider.overrideWithValue(repo), appGuideProvider.overrideWith((ref) async => guide)],
      child: MaterialApp.router(theme: MmTheme.light(), routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return visited;
}

void main() {
  late _MockAuth repo;
  setUp(() => repo = _MockAuth());

  group('Sans compte', () {
    testWidgets('sans session : le splash ouvre la boutique sans créer de session', (tester) async {
      SharedPreferences.setMockInitialValues({GuideMemory.legacyKey: true});
      when(() => repo.currentSession).thenReturn(null);
      final visited = await _pump(tester, const SplashPage(minDuration: Duration.zero), repo);
      verifyNever(repo.signInAsGuest);
      expect(visited, [Routes.home]);
    });

    testWidgets('première ouverture : présentation, sans session', (tester) async {
      SharedPreferences.setMockInitialValues({});
      when(() => repo.currentSession).thenReturn(null);
      final visited = await _pump(tester, const SplashPage(minDuration: Duration.zero), repo);
      verifyNever(repo.signInAsGuest);
      expect(visited, [Routes.onboarding]);
    });

    testWidgets('guide déjà vu : remontré quand la console le demande, jamais s’il est coupé', (tester) async {
      when(() => repo.currentSession).thenReturn(null);
      Future<List<String>> open(AppGuide g) async {
        SharedPreferences.setMockInitialValues({GuideMemory.legacyKey: true});
        await tester.pumpWidget(const SizedBox());
        return _pump(tester, const SplashPage(minDuration: Duration.zero), repo, guide: g);
      }

      expect(await open(const AppGuide(version: 2)), [Routes.onboarding]);
      expect(await open(const AppGuide(version: 2, on: false)), [Routes.home]);
      // Seulement les bulles : tout de suite l'accueil.
      const off = GuidePart(on: false, items: []);
      expect(await open(const AppGuide(version: 2, order: off, protection: off)), [Routes.home]);
      expect(GuideMemory.seen(await SharedPreferences.getInstance()), 2);
    });

    testWidgets('connexion depuis une session invitée : « Continuer sans compte »', (tester) async {
      await tester.pumpWidget(const SizedBox());
      final visited = <String>[];
      final router = GoRouter(
        initialLocation: '/test',
        routes: [
          GoRoute(path: '/test', builder: (_, _) => const SignInPage()),
          GoRoute(
            path: Routes.home,
            builder: (_, s) {
              visited.add(s.uri.toString());
              return const Scaffold(body: Text('boutique'));
            },
          ),
        ],
      );
      await tester.binding.setSurfaceSize(const Size(400, 1400));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(repo), isGuestProvider.overrideWithValue(true)],
          child: MaterialApp.router(theme: MmTheme.light(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('continue-as-guest')));
      await tester.pumpAndSettle();
      expect(visited, [Routes.home]);
    });
  });

  group('Connexion', () {
    testWidgets('affiche les erreurs de saisie sans appeler le serveur', (tester) async {
      await _pump(tester, const SignInPage(), repo);
      await tester.tap(find.text('Se connecter').last);
      await tester.pumpAndSettle();
      expect(find.text('Saisissez votre adresse e-mail.'), findsOneWidget);
      expect(find.text('Saisissez votre mot de passe.'), findsOneWidget);
      verifyNever(
        () => repo.signIn(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      );
    });

    testWidgets('affiche « E-mail ou mot de passe incorrect. » en cas d\'échec', (tester) async {
      when(
        () => repo.signIn(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenThrow(const AuthFailure('E-mail ou mot de passe incorrect.'));
      await _pump(tester, const SignInPage(), repo);
      await tester.enterText(find.byType(TextFormField).at(0), 'client@burkibuy.bf');
      await tester.enterText(find.byType(TextFormField).at(1), 'Mauvais1');
      await tester.tap(find.text('Se connecter').last);
      await tester.pumpAndSettle();
      expect(find.text('E-mail ou mot de passe incorrect.'), findsOneWidget);
    });

    testWidgets('redirige vers la vérification si l\'e-mail n\'est pas confirmé', (tester) async {
      when(
        () => repo.signIn(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenThrow(const AuthFailure('x', emailNotConfirmed: true));
      final visited = await _pump(tester, const SignInPage(), repo);
      await tester.enterText(find.byType(TextFormField).at(0), 'client@burkibuy.bf');
      await tester.enterText(find.byType(TextFormField).at(1), 'Abcdefg1');
      await tester.tap(find.text('Se connecter').last);
      await tester.pumpAndSettle();
      expect(visited.single, '${Routes.verifyEmail}?email=client%40burkibuy.bf');
    });

    testWidgets('ouvre l\'accueil après une connexion réussie', (tester) async {
      when(
        () => repo.signIn(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenAnswer((_) async {});
      final visited = await _pump(tester, const SignInPage(), repo);
      await tester.enterText(find.byType(TextFormField).at(0), 'client@burkibuy.bf');
      await tester.enterText(find.byType(TextFormField).at(1), 'Abcdefg1');
      await tester.tap(find.text('Se connecter').last);
      await tester.pumpAndSettle();
      expect(visited, [Routes.home]);
    });
  });

  group('Inscription', () {
    testWidgets('exige l\'acceptation des CGU', (tester) async {
      await _pump(tester, const SignUpPage(), repo);
      await tester.enterText(find.byType(TextFormField).at(0), 'client@burkibuy.bf');
      await tester.enterText(find.byType(TextFormField).at(1), 'Abcdefg1');
      await tester.enterText(find.byType(TextFormField).at(2), 'Abcdefg1');
      await tester.tap(find.text('S\'inscrire'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Acceptez les Conditions'), findsOneWidget);
      verifyNever(
        () => repo.signUp(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      );
    });

    testWidgets('refuse un mot de passe qui ne respecte pas les règles', (tester) async {
      await _pump(tester, const SignUpPage(), repo);
      await tester.enterText(find.byType(TextFormField).at(0), 'client@burkibuy.bf');
      await tester.enterText(find.byType(TextFormField).at(1), 'abcdefgh');
      await tester.enterText(find.byType(TextFormField).at(2), 'abcdefgh');
      await tester.tap(find.byType(Checkbox));
      await tester.tap(find.text('S\'inscrire'));
      await tester.pumpAndSettle();
      expect(find.text('Le mot de passe ne respecte pas toutes les règles.'), findsOneWidget);
      // Le mot de passe refusé « tombe » : les deux champs sont vidés (D109).
      final fields = tester.widgetList<TextFormField>(find.byType(TextFormField)).toList();
      expect(fields[1].controller!.text, isEmpty);
      expect(fields[2].controller!.text, isEmpty);
      verifyNever(
        () => repo.signUp(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      );
    });

    testWidgets('crée le compte puis ouvre la vérification d\'e-mail', (tester) async {
      when(
        () => repo.signUp(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenAnswer((_) async {});
      final visited = await _pump(tester, const SignUpPage(), repo);
      await tester.enterText(find.byType(TextFormField).at(0), 'client@burkibuy.bf');
      await tester.enterText(find.byType(TextFormField).at(1), 'Abcdefg1');
      await tester.enterText(find.byType(TextFormField).at(2), 'Abcdefg1');
      await tester.tap(find.byType(Checkbox));
      await tester.tap(find.text('S\'inscrire'));
      await tester.pumpAndSettle();
      verify(() => repo.signUp(email: 'client@burkibuy.bf', password: 'Abcdefg1')).called(1);
      expect(visited.single, '${Routes.verifyEmail}?email=client%40burkibuy.bf');
    });
  });

  group('Vérification de l\'e-mail', () {
    testWidgets('bloque le renvoi pendant le compte à rebours puis l\'autorise', (tester) async {
      when(() => repo.resendVerification(any())).thenAnswer((_) async {});
      await _pump(tester, const VerifyEmailPage(email: 'client@burkibuy.bf', cooldown: Duration(seconds: 2)), repo);
      expect(find.text('Renvoyer le lien (2 s)'), findsOneWidget);
      await tester.tap(find.text('Renvoyer le lien (2 s)'));
      verifyNever(() => repo.resendVerification(any()));
      await tester.pump(const Duration(seconds: 3));
      await tester.tap(find.text('Renvoyer le lien'));
      await tester.pump();
      verify(() => repo.resendVerification('client@burkibuy.bf')).called(1);
      await tester.pump(const Duration(seconds: 3));
    });
  });

  testWidgets('nouveau mot de passe, session de plus de 24 h : code reçu par e-mail (lot S1, F3)', (tester) async {
    var withCode = 0;
    when(() => repo.updatePassword(any(), code: any(named: 'code'))).thenAnswer((inv) async {
      final code = inv.namedArguments[#code] as String?;
      if (code == null) {
        throw const AuthFailure('Pour votre sécurité, saisissez le code envoyé.', reauthRequired: true);
      }
      withCode++;
      if (code != '123456') throw const AuthFailure('Code incorrect ou expiré.', reauthRequired: true);
    });
    when(repo.sendReauthCode).thenAnswer((_) async {});
    final visited = await _pump(tester, const ResetPasswordPage(), repo);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Soleil2026!');
    await tester.enterText(fields.at(1), 'Soleil2026!');
    await tester.tap(find.text('Enregistrer'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    verify(repo.sendReauthCode).called(1);
    expect(find.text('Code de vérification'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('reauth-code')), '000000');
    await tester.tap(find.byKey(const ValueKey('reauth-confirm')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Code incorrect ou expiré.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('reauth-code')), '123456');
    await tester.tap(find.byKey(const ValueKey('reauth-confirm')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(withCode, 2);
    expect(visited, [Routes.home]);
  });
}
