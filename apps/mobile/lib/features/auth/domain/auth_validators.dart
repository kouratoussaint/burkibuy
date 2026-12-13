/// Règles de saisie de l'authentification (décision D8), sans dépendance Flutter.
library;

/// Une règle du mot de passe, affichée en liste de contrôle sous le champ.
class PasswordRule {
  const PasswordRule(this.label, this.test);

  final String label;
  final bool Function(String) test;
}

/// Décision D8 : 8 caractères minimum, une majuscule, une minuscule, un chiffre.
/// Ces règles sont aussi imposées côté serveur par Supabase Auth.
final passwordRules = <PasswordRule>[
  PasswordRule('Au moins 8 caractères', (p) => p.length >= 8),
  PasswordRule('Une lettre majuscule (A–Z)', (p) => p.contains(RegExp('[A-Z]'))),
  PasswordRule('Une lettre minuscule (a–z)', (p) => p.contains(RegExp('[a-z]'))),
  PasswordRule('Un chiffre (0–9)', (p) => p.contains(RegExp('[0-9]'))),
];

bool isPasswordValid(String password) => passwordRules.every((r) => r.test(password));

final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

String? validateEmail(String? value) {
  final v = value?.trim() ?? '';
  if (v.isEmpty) return 'Saisissez votre adresse e-mail.';
  if (!_emailPattern.hasMatch(v)) return 'Adresse e-mail non valide.';
  return null;
}

String? validatePassword(String? value) {
  final v = value ?? '';
  if (v.isEmpty) return 'Saisissez un mot de passe.';
  if (!isPasswordValid(v)) return 'Le mot de passe ne respecte pas toutes les règles.';
  return null;
}

String? validateLoginPassword(String? value) =>
    (value == null || value.isEmpty) ? 'Saisissez votre mot de passe.' : null;

String? Function(String?) confirmPasswordValidator(String Function() original) =>
    (value) => value == original() ? null : 'Les mots de passe ne correspondent pas.';
