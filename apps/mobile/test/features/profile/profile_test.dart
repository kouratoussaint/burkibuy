import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:burkibuy/core/supabase/providers.dart';
import 'package:burkibuy/design_system/components/mm_tile.dart';
import 'package:burkibuy/design_system/theme.dart';
import 'package:burkibuy/design_system/tokens.g.dart';
import 'package:burkibuy/features/profile/data/profile_repository.dart';
import 'package:burkibuy/features/profile/domain/phone.dart';
import 'package:burkibuy/features/profile/presentation/address_form_page.dart';
import 'package:burkibuy/features/profile/presentation/addresses_page.dart';
import 'package:burkibuy/features/profile/presentation/complete_profile_page.dart';
import 'package:burkibuy/features/profile/presentation/profile_providers.dart';
import 'package:burkibuy/features/profile/presentation/widgets/profile_fields.dart';

class _MockRepo extends Mock implements ProfileRepository {}

const _maison = Address(
  id: 'a1',
  label: 'Maison',
  city: 'Ouagadougou',
  district: 'Tampouy',
  sector: '21',
  landmark: 'Près du marché, portail bleu',
  isDefault: true,
);
const _bureau = Address(
  id: 'a2',
  label: 'Bureau',
  city: 'Bobo-Dioulasso',
  district: 'Koko',
  sector: '4',
  phone: '+22676000000',
);

void main() {
  setUpAll(() => registerFallbackValue(const Address(label: 'x', city: 'x')));

  group('Téléphone', () {
    final bf = dialCodes.first;
    test('+226 par défaut', () => expect(bf.code, defaultDialCode));
    test('8 chiffres exigés au Burkina Faso', () {
      expect(validateLocalNumber('70 00 00', bf), isNotNull);
      expect(validateLocalNumber('70 00 00 00', bf), isNull);
    });
    test('facultatif : vide accepté', () => expect(validateLocalNumber('', bf, required: false), isNull));
    test('format E.164 et retour', () {
      expect(toE164(bf, '70 00 00 00'), '+22670000000');
      final (dial, local) = splitE164('+22376000000');
      expect(dial.country, 'Mali');
      expect(local, '76 00 00 00');
    });
    test('résumé d\'adresse lisible', () => expect(_maison.summary, 'Ouagadougou · Tampouy · Secteur 21'));
  });

  group('Règle UI-01 : tuile blanche', () {
    testWidgets('fond blanc et champs #F9FAFB dans la tuile', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: MmTheme.light(),
          home: const Scaffold(
            body: MmTile(title: 'Vos informations', children: [TextField()]),
          ),
        ),
      );
      final box = tester.widget<Container>(
        find.descendant(of: find.byType(MmTile), matching: find.byType(Container)).first,
      );
      expect((box.decoration! as BoxDecoration).color, MmColors.tile);
      final ctx = tester.element(find.byType(TextField));
      expect(Theme.of(ctx).inputDecorationTheme.fillColor, MmColors.fieldOnTile);
      expect(find.text('Vos informations'), findsOneWidget);
    });
  });

  group('Écrans', () {
    late _MockRepo repo;
    setUp(() {
      repo = _MockRepo();
      when(() => repo.cities()).thenAnswer((_) async => const []);
      when(() => repo.avatarUrl(any())).thenAnswer((_) async => null);
    });

    Future<void> pump(WidgetTester tester, Widget page) async {
      await tester.binding.setSurfaceSize(const Size(360, 1400));
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => page),
          GoRoute(
            path: AddressFormPage.route,
            builder: (_, s) => AddressFormPage(address: s.extra as Address?),
          ),
          GoRoute(
            path: '/accueil',
            builder: (_, _) => const Scaffold(body: Text('Accueil')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [profileRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp.router(theme: MmTheme.light(), routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Mes adresses : adresse par défaut mise en avant', (tester) async {
      when(() => repo.listAddresses()).thenAnswer((_) async => [_maison, _bureau]);
      await pump(tester, const AddressesPage());
      expect(find.text('Par défaut'), findsOneWidget);
      expect(find.text('Définir par défaut'), findsOneWidget);
      expect(find.text('Contact sur place : +226 76 00 00 00'), findsOneWidget);
      final tiles = tester.widgetList<MmTile>(find.byType(MmTile)).toList();
      expect(tiles.where((t) => t.highlighted), hasLength(1));
    });

    testWidgets('Mes adresses : suppression confirmée avant envoi', (tester) async {
      when(() => repo.listAddresses()).thenAnswer((_) async => [_maison, _bureau]);
      when(() => repo.deleteAddress(any())).thenAnswer((_) async {});
      await pump(tester, const AddressesPage());
      await tester.tap(find.text('Supprimer').last);
      await tester.pumpAndSettle();
      expect(find.text('Supprimer l\'adresse « Bureau » ?'), findsOneWidget);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      verifyNever(() => repo.deleteAddress(any()));
      await tester.tap(find.text('Supprimer').last);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Supprimer')));
      await tester.pumpAndSettle();
      verify(() => repo.deleteAddress('a2')).called(1);
    });

    testWidgets('Compléter mon profil : champs obligatoires et « Plus tard »', (tester) async {
      when(() => repo.fetchProfile()).thenAnswer((_) async => const Profile());
      when(() => repo.listAddresses()).thenAnswer((_) async => const []);
      await pump(tester, const CompleteProfilePage());
      expect(find.text('+226'), findsOneWidget);
      expect(find.text('Adresse de livraison'), findsOneWidget);
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(find.text('Indiquez votre nom.'), findsOneWidget);
      expect(find.text('Indiquez votre prénom.'), findsNothing, reason: 'prénom facultatif');
      verifyNever(
        () => repo.updateProfile(
          firstName: any(named: 'firstName'),
          lastName: any(named: 'lastName'),
          whatsapp: any(named: 'whatsapp'),
        ),
      );
      await tester.tap(find.text('Plus tard'));
      await tester.pumpAndSettle();
      expect(find.text('Accueil'), findsOneWidget);
    });

    testWidgets('Compléter mon profil : enregistre profil et première adresse', (tester) async {
      when(() => repo.fetchProfile()).thenAnswer((_) async => const Profile());
      when(() => repo.listAddresses()).thenAnswer((_) async => const []);
      when(
        () => repo.updateProfile(
          firstName: any(named: 'firstName'),
          lastName: any(named: 'lastName'),
          whatsapp: any(named: 'whatsapp'),
        ),
      ).thenAnswer((_) async {});
      when(() => repo.saveAddress(any(), makeDefault: any(named: 'makeDefault'))).thenAnswer((_) async => 'a1');
      await pump(tester, const CompleteProfilePage());
      final fields = find.byType(TextFormField);
      // Nom puis prénom (D68).
      await tester.enterText(fields.at(0), 'Ouédraogo');
      await tester.enterText(fields.at(1), 'Awa');
      await tester.enterText(fields.at(2), '70 00 00 00');
      await tester.enterText(fields.at(3), 'Ouagadougou');
      await tester.enterText(fields.at(4), 'Tampouy');
      await tester.enterText(fields.at(6), 'Près du marché');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      verify(() => repo.updateProfile(lastName: 'Ouédraogo', firstName: 'Awa', whatsapp: '+22670000000')).called(1);
      final saved = verify(() => repo.saveAddress(captureAny(), makeDefault: true)).captured.single as Address;
      expect(saved.city, 'Ouagadougou');
      expect(saved.landmark, 'Près du marché');
    });

    testWidgets('Ville : liste configurée puis « Autre localité » en saisie libre', (tester) async {
      when(() => repo.cities()).thenAnswer((_) async => const ['Ouagadougou', 'Bobo-Dioulasso']);
      when(() => repo.fetchProfile()).thenAnswer((_) async => const Profile());
      when(() => repo.listAddresses()).thenAnswer((_) async => const []);
      await pump(tester, const CompleteProfilePage());
      expect(find.text('Choisir une ville'), findsOneWidget);
      expect(find.text('Localité'), findsNothing);
      await tester.tap(find.text('Choisir une ville'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(CityField.other).last);
      await tester.pumpAndSettle();
      expect(find.text('Localité'), findsOneWidget);
    });
  });

  testWidgets('changement de compte (invité puis vrai compte) : le formulaire attend le vrai profil (D70)', (
    tester,
  ) async {
    final repo = _ProfileRepoSwitch();
    final real = Completer<Profile>();
    repo.next = Future.value(const Profile(id: 'invite'));
    await tester.binding.setSurfaceSize(const Size(360, 1400));
    final container = ProviderContainer(
      overrides: [
        profileRepositoryProvider.overrideWithValue(repo),
        currentUserIdProvider.overrideWith((ref) => ref.watch(_uid)),
      ],
    );
    addTearDown(container.dispose);
    // Profil de l'invité déjà en mémoire, puis connexion au vrai compte pendant que la page s'ouvre.
    await container.read(profileProvider.future);
    final keep = container.listen(profileProvider, (_, _) {});
    addTearDown(keep.close);
    repo.next = real.future;
    container.read(_uid.notifier).set('vrai');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: MmTheme.light(), home: const CompleteProfilePage()),
      ),
    );
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsWidgets, reason: 'pas de formulaire vide pré-rempli');
    real.complete(const Profile(id: 'vrai', lastName: 'Ouédraogo', firstName: 'Awa', whatsapp: '+22670000000'));
    await tester.pumpAndSettle();
    expect(find.text('Ouédraogo'), findsOneWidget);
    expect(find.text('Awa'), findsOneWidget);
  });
}

class _Uid extends Notifier<String?> {
  @override
  String? build() => 'invite';
  void set(String? v) => state = v;
}

final _uid = NotifierProvider<_Uid, String?>(_Uid.new);

class _ProfileRepoSwitch extends Fake implements ProfileRepository {
  late Future<Profile> next;
  @override
  Future<Profile> fetchProfile() => next;
  @override
  Future<List<Address>> listAddresses() async => const [];
  @override
  Future<List<String>> cities() async => const [];
  @override
  Future<String?> avatarUrl(String? path) async => null;
}
