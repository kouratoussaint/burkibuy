import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:burkibuy/core/config/env.dart';
import 'package:burkibuy/features/auth/data/auth_repository.dart';
import 'package:burkibuy/features/auth/domain/auth_validators.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('Règles du mot de passe (D8)', () {
    test('refuse un mot de passe trop court', () => expect(isPasswordValid('Ab1'), isFalse));
    test('refuse sans majuscule', () => expect(isPasswordValid('abcdefg1'), isFalse));
    test('refuse sans minuscule', () => expect(isPasswordValid('ABCDEFG1'), isFalse));
    test('refuse sans chiffre', () => expect(isPasswordValid('Abcdefgh'), isFalse));
    test('accepte 8 caractères avec majuscule, minuscule et chiffre', () {
      expect(isPasswordValid('Abcdefg1'), isTrue);
    });
    test('n\'exige pas de caractère spécial', () => expect(isPasswordValid('BurkiBuy2026'), isTrue));
    test('affiche quatre règles, dans l\'ordre des maquettes', () {
      expect(passwordRules.map((r) => r.label), [
        'Au moins 8 caractères',
        'Une lettre majuscule (A–Z)',
        'Une lettre minuscule (a–z)',
        'Un chiffre (0–9)',
      ]);
    });
  });

  group('Validation des champs', () {
    test('e-mail vide', () => expect(validateEmail(''), 'Saisissez votre adresse e-mail.'));
    test('e-mail mal formé', () => expect(validateEmail('burkibuy@'), 'Adresse e-mail non valide.'));
    test('e-mail valide, espaces ignorés', () => expect(validateEmail(' client@burkibuy.bf '), isNull));
    test('confirmation différente', () {
      expect(confirmPasswordValidator(() => 'Abcdefg1')('Abcdefg2'), 'Les mots de passe ne correspondent pas.');
    });
  });

  group('Messages d\'erreur (planche 11)', () {
    AuthFailure map(String code) => mapAuthError(AuthException('x', code: code));

    test(
      'identifiants incorrects',
      () => expect(map('invalid_credentials').message, 'E-mail ou mot de passe incorrect.'),
    );
    test('lien expiré', () => expect(map('otp_expired').message, 'Le lien a expiré. Demandez un nouveau lien.'));
    test('e-mail non confirmé', () => expect(map('email_not_confirmed').emailNotConfirmed, isTrue));
    test('erreur inconnue : message générique sans détail technique', () {
      expect(map('unexpected_failure').message, 'Une erreur est survenue. Réessayez.');
    });
    test('réseau absent : message de connexion (et non l\'erreur générique)', () {
      const network = 'Connexion impossible. Vérifiez votre réseau et réessayez.';
      expect(mapAuthError(AuthRetryableFetchException(message: 'SocketException')).message, network);
      expect(mapAuthError(const AuthException('Failed host lookup')).message, network);
    });
  });

  group('Adresse du projet Supabase', () {
    test('chemin copié par erreur retiré', () {
      expect(projectOrigin('https://abc.supabase.co/rest/v1/'), 'https://abc.supabase.co');
      expect(projectOrigin(' https://abc.supabase.co/ '), 'https://abc.supabase.co');
      expect(projectOrigin('https://abc.supabase.co'), 'https://abc.supabase.co');
    });
  });

  group('Manifeste Android', () {
    test('permission Internet déclarée pour la version release', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('android.permission.INTERNET'));
    });
  });
}
