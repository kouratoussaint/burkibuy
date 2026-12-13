/// Numéros de téléphone au format international E.164 (ex. +22670000000).
library;

class DialCode {
  const DialCode(this.code, this.country, {this.localDigits});

  /// Indicatif sans « + » (ex. 226).
  final String code;
  final String country;

  /// Nombre exact de chiffres du numéro national, quand il est fixe.
  final int? localDigits;

  String get label => '+$code';
}

/// Burkina Faso par défaut (maquette validée), puis pays voisins et diaspora fréquente.
const dialCodes = <DialCode>[
  DialCode('226', 'Burkina Faso', localDigits: 8),
  DialCode('225', 'Côte d\'Ivoire', localDigits: 10),
  DialCode('223', 'Mali', localDigits: 8),
  DialCode('227', 'Niger', localDigits: 8),
  DialCode('228', 'Togo', localDigits: 8),
  DialCode('229', 'Bénin'),
  DialCode('233', 'Ghana'),
  DialCode('221', 'Sénégal', localDigits: 9),
  DialCode('33', 'France', localDigits: 9),
];

const defaultDialCode = '226';

String digitsOnly(String input) => input.replaceAll(RegExp(r'\D'), '');

/// Message d'erreur, ou null si le numéro national est valide pour l'indicatif.
String? validateLocalNumber(String input, DialCode dial, {bool required = true}) {
  final digits = digitsOnly(input);
  if (digits.isEmpty) return required ? 'Saisissez votre numéro.' : null;
  if (dial.localDigits != null && digits.length != dial.localDigits) {
    return 'Saisissez les ${dial.localDigits} chiffres de votre numéro.';
  }
  if (digits.length < 6 || digits.length > 12) return 'Numéro non valide.';
  return null;
}

String toE164(DialCode dial, String local) => '+${dial.code}${digitsOnly(local)}';

/// Sépare un numéro E.164 en indicatif connu + numéro national (sinon indicatif par défaut).
(DialCode, String) splitE164(String? e164) {
  final fallback = dialCodes.first;
  if (e164 == null || !e164.startsWith('+')) return (fallback, '');
  final rest = e164.substring(1);
  final sorted = [...dialCodes]..sort((a, b) => b.code.length.compareTo(a.code.length));
  for (final d in sorted) {
    if (rest.startsWith(d.code)) return (d, formatLocal(rest.substring(d.code.length)));
  }
  return (fallback, formatLocal(rest));
}

/// Affiche le numéro par paires : 70 00 00 00.
String formatLocal(String digits) {
  final d = digitsOnly(digits);
  final buf = StringBuffer();
  for (var i = 0; i < d.length; i++) {
    if (i > 0 && i.isEven) buf.write(' ');
    buf.write(d[i]);
  }
  return buf.toString();
}
