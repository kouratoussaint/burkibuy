import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../supabase/providers.dart';

/// Couleurs du bandeau d'information, les mêmes que sur le Web.
const noticeColors = <String, ({String label, Color bg, Color ink})>{
  'yellow': (label: 'Jaune', bg: Color(0xFFFFE15A), ink: Color(0xFF111827)),
  'green': (label: 'Vert', bg: Color(0xFF14361A), ink: Color(0xFFFFFFFF)),
  'red': (label: 'Rouge', bg: Color(0xFF8F1D1D), ink: Color(0xFFFFFFFF)),
  'blue': (label: 'Bleu', bg: Color(0xFF1E3A8A), ink: Color(0xFFFFFFFF)),
  'peach': (label: 'Pêche', bg: Color(0xFFFDE9D9), ink: Color(0xFF7C2D12)),
  'white': (label: 'Blanc', bg: Color(0xFFFFFFFF), ink: Color(0xFF111827)),
};
const noticeLinks = <String, String>{
  'none': 'Rien',
  'promo': 'La page Promo',
  'newest': 'Les nouveautés',
  'shops': 'Les boutiques',
  'help': 'L’aide',
};

DateTime? _date(Object? v) => DateTime.tryParse(v is String ? v : '')?.toLocal();

/// Bandeau d'information (lot 5), réglé dans la console.
class AppNotice {
  const AppNotice({this.on = false, this.text = '', this.color = 'yellow', this.link = 'none', this.from, this.to});

  factory AppNotice.fromJson(Object? j) {
    if (j is! Map) return const AppNotice();
    return AppNotice(
      on: j['on'] == true,
      text: (j['text'] as String? ?? '').trim(),
      color: noticeColors.containsKey(j['color']) ? j['color'] as String : 'yellow',
      link: noticeLinks.containsKey(j['link']) ? j['link'] as String : 'none',
      from: _date(j['from']),
      to: _date(j['to']),
    );
  }

  final bool on;
  final String text;
  final String color;
  final String link;
  final DateTime? from;
  final DateTime? to;

  bool isLive(DateTime now) =>
      on && text.isNotEmpty && !(from?.isAfter(now) ?? false) && (to == null || to!.isAfter(now));

  Map<String, dynamic> toJson() => {
    'on': on,
    'text': text.trim(),
    'color': color,
    'link': link,
    'from': from?.toUtc().toIso8601String(),
    'to': to?.toUtc().toIso8601String(),
  };
}

/// Mode maintenance (lot 5) : les clients voient une page, l'équipe et les vendeurs gardent leurs écrans.
class Maintenance {
  const Maintenance({this.on = false, this.message = '', this.until});

  factory Maintenance.fromJson(Object? j) {
    if (j is! Map) return const Maintenance();
    return Maintenance(on: j['on'] == true, message: (j['message'] as String? ?? '').trim(), until: _date(j['until']));
  }

  final bool on;
  final String message;
  final DateTime? until;

  /// Message montré aux clients : la page porte déjà le titre « BurkiBuy s'améliore », il n'est pas répété.
  String get shown {
    final m = message.replaceFirst(RegExp(r"^BurkiBuy s['’]améliore\s*[.!:,]?\s*", caseSensitive: false), '');
    return m.isEmpty ? 'Nous revenons très vite.' : m;
  }

  Map<String, dynamic> toJson() => {'on': on, 'message': message.trim(), 'until': until?.toUtc().toIso8601String()};
}

class AppRules {
  const AppRules({this.notice = const AppNotice(), this.maintenance = const Maintenance()});

  final AppNotice notice;
  final Maintenance maintenance;
}

/// Relu à l'ouverture, au retour dans l'application et toutes les cinq minutes. Hors connexion : rien n'est fermé.
final appRulesProvider = FutureProvider<AppRules>((ref) async {
  final rows = await ref.watch(supabaseClientProvider).from('app_settings').select('key, value').inFilter('key', [
    'app.notice',
    'app.maintenance',
  ]);
  final v = {for (final r in rows) r['key'] as String: r['value']};
  return AppRules(notice: AppNotice.fromJson(v['app.notice']), maintenance: Maintenance.fromJson(v['app.maintenance']));
}, retry: (_, _) => null);
