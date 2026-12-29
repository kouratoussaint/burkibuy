/// Dates et heures affichées (correction du 19/12/2026, format validé : « 19/12/2026 à 13:20 »), à l'heure du
/// téléphone (Burkina Faso : UTC+0).
String _two(int v) => v.toString().padLeft(2, '0');

/// « 19/12/2026 »
String mmDate(DateTime d) {
  final l = d.toLocal();
  return '${_two(l.day)}/${_two(l.month)}/${l.year}';
}

/// « 13:20 »
String mmTime(DateTime d) {
  final l = d.toLocal();
  return '${_two(l.hour)}:${_two(l.minute)}';
}

/// « 19/12/2026 à 13:20 »
String mmDateTime(DateTime d) => '${mmDate(d)} à ${mmTime(d)}';

/// « 29/12 · 16:29 », avec l'année si ce n'est pas la même : listes serrées (lot C5).
String mmDateTimeShort(DateTime d, {DateTime? now}) {
  final l = d.toLocal();
  final year = l.year == (now ?? DateTime.now()).year ? '' : '/${l.year}';
  return '${_two(l.day)}/${_two(l.month)}$year · ${mmTime(d)}';
}

const _monthNames = [
  'Janvier',
  'Février',
  'Mars',
  'Avril',
  'Mai',
  'Juin',
  'Juillet',
  'Août',
  'Septembre',
  'Octobre',
  'Novembre',
  'Décembre',
];

/// « Décembre 2026 »
String mmMonth(DateTime d) => '${_monthNames[d.month - 1]} ${d.year}';
