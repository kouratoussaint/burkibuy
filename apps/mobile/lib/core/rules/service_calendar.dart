/// Heures de livraison de BurkiBuy (lot 5) : les délais annoncés ne comptent que ces heures, jours fériés exclus.
/// Même calcul que `private.service_deadline`. Sans heures : le délai compte toutes les heures.
class ServiceCalendar {
  const ServiceCalendar({this.days = const {}, this.off = const {}});

  factory ServiceCalendar.fromJson(Object? hours, Object? holidays) => ServiceCalendar(
    days: {
      if (hours is Map)
        for (final e in hours.entries)
          if (e.value case final List<dynamic> h when h.length == 2)
            int.parse('${e.key}'): (_minutes(h[0]), _minutes(h[1])),
    },
    off: {
      if (holidays is List)
        for (final h in holidays)
          if (h is Map && h['date'] is String) h['date'] as String,
    },
  );

  /// Heures lues au démarrage, communes à tout l'affichage (cartes, fiche, panier). Le serveur garde la main.
  static ServiceCalendar current = const ServiceCalendar();

  /// Lundi = 1 : minutes depuis minuit, début et fin.
  final Map<int, (int, int)> days;
  final Set<String> off;

  static int _minutes(Object? t) {
    final p = '$t'.split(':');
    return int.parse(p[0]) * 60 + int.parse(p[1]);
  }

  static String _key(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  DateTime arrival(DateTime from, int hours) {
    final plain = from.add(Duration(hours: hours));
    if (days.isEmpty) return plain;
    var left = Duration(hours: hours);
    for (var i = 0; i <= 90; i++) {
      final day = DateTime(from.year, from.month, from.day + i);
      final slot = days[day.weekday];
      if (slot == null || off.contains(_key(day))) continue;
      final opens = day.add(Duration(minutes: slot.$1));
      final start = opens.isBefore(from) ? from : opens;
      final stop = day.add(Duration(minutes: slot.$2));
      if (!stop.isAfter(start)) continue;
      final open = stop.difference(start);
      if (open >= left) return start.add(left);
      left -= open;
    }
    return plain;
  }
}
