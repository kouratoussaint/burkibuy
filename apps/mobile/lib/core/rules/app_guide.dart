import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../supabase/providers.dart';

typedef GuideItem = ({String title, String text});

/// Une partie du guide : page « commande », page « protection » ou bulles de l'accueil.
class GuidePart {
  const GuidePart({this.on = true, this.title = '', required this.items, this.warningTitle = '', this.warning = ''});

  /// Une valeur absente ou vide garde le texte de départ.
  factory GuidePart.fromJson(Object? j, GuidePart base) {
    if (j is! Map) return base;
    String text(Object? v, String or) => v is String && v.trim().isNotEmpty ? v.trim() : or;
    final items = j['items'] is List ? j['items'] as List : const [];
    return GuidePart(
      on: j['on'] != false,
      title: text(j['title'], base.title),
      items: [
        for (final (i, b) in base.items.indexed)
          switch (i < items.length ? items[i] : null) {
            final Map<dynamic, dynamic> m => (title: text(m['title'], b.title), text: text(m['text'], b.text)),
            _ => b,
          },
      ],
      warningTitle: text(j['warning_title'], base.warningTitle),
      warning: text(j['warning'], base.warning),
    );
  }

  final bool on;
  final String title;
  final List<GuideItem> items;
  final String warningTitle;
  final String warning;

  GuidePart copyWith({bool? on, String? title, List<GuideItem>? items, String? warningTitle, String? warning}) =>
      GuidePart(
        on: on ?? this.on,
        title: title ?? this.title,
        items: items ?? this.items,
        warningTitle: warningTitle ?? this.warningTitle,
        warning: warning ?? this.warning,
      );

  Map<String, dynamic> toJson() => {
    'on': on,
    if (title.isNotEmpty) 'title': title,
    'items': [
      for (final i in items) {'title': i.title, 'text': i.text},
    ],
    if (warning.isNotEmpty) ...{'warning_title': warningTitle, 'warning': warning},
  };
}

/// Guide de démarrage (maquettes DG-1 à DG-8, 31/12/2026), réglé dans la console. Les mêmes textes sont dans
/// l'application : la première ouverture ne dépend pas du réseau.
class AppGuide {
  const AppGuide({
    this.on = true,
    this.version = 1,
    this.order = _order,
    this.protection = _protection,
    this.bubbles = _bubbles,
    this.returnDays = 7,
    this.returns = true,
  });

  factory AppGuide.fromJson(Object? j, {int returnDays = 7, bool returns = true}) {
    if (j is! Map) return AppGuide(returnDays: returnDays, returns: returns);
    return AppGuide(
      on: j['on'] != false,
      version: (j['version'] as num?)?.toInt() ?? 1,
      order: GuidePart.fromJson(j['order'], _order),
      protection: GuidePart.fromJson(j['protection'], _protection),
      bubbles: GuidePart.fromJson(j['bubbles'], _bubbles),
      returnDays: returnDays,
      returns: returns,
    );
  }

  static const _order = GuidePart(
    title: 'Suivez votre commande pas à pas',
    items: [
      (title: 'Choisissez', text: 'Plusieurs boutiques, un seul panier.'),
      (
        title: 'Payez',
        text: 'Les articles par Orange Money ou Moov Money, ou à la réception si la boutique l’accepte.',
      ),
      (title: 'Suivez', text: 'La boutique confirme et prépare. Vous êtes prévenu à chaque étape.'),
      (title: 'Recevez', text: 'Payez la livraison au livreur, vérifiez, puis appuyez sur « J’ai bien reçu ».'),
    ],
  );
  static const _protection = GuidePart(
    title: 'Votre achat est protégé',
    items: [
      (
        title: 'Votre argent est gardé',
        text: 'Payé d’avance, il reste chez BurkiBuy jusqu’à la réception de votre commande.',
      ),
      (
        title: '{jours} pour un retour',
        text:
            'Article défectueux, différent de l’annonce ou mauvaise taille. Aliments et beauté ouverte exclus, sauf '
            'défaut.',
      ),
      (title: 'BurkiBuy décide si besoin', text: 'Pas d’accord avec la boutique ? Nous examinons votre demande.'),
    ],
    warningTitle: 'Payez toujours dans BurkiBuy',
    warning:
        'En dehors, aucune garantie : ni livraison, ni retour, ni remboursement. Ne donnez jamais votre code secret.',
  );
  static const _bubbles = GuidePart(
    items: [
      (title: 'Cherchez ici', text: 'Un article, une marque ou une boutique.'),
      (title: 'Tous les articles', text: 'Le bouton rond ouvre tout le marché, avec les tris et les filtres.'),
      (title: 'Votre panier', text: 'Vos articles vous attendent ici, toutes boutiques réunies.'),
      (title: 'Votre compte', text: 'Suivez vos commandes, réglez l’application ou ouvrez votre boutique.'),
    ],
  );

  final bool on;
  final int version;
  final GuidePart order;
  final GuidePart protection;
  final GuidePart bubbles;

  /// Délai de retour commun, réglé dans la console.
  final int returnDays;

  /// Retours ouverts ; fermés : le guide n'en promet pas.
  final bool returns;

  bool get isEmpty => !on || (!order.on && !protection.on && !bubbles.on);

  /// « {jours} » devient « 7 jours ».
  String fill(String s) => s.replaceAll('{jours}', returnDays > 1 ? '$returnDays jours' : '$returnDays jour');

  AppGuide copyWith({bool? on, int? version, GuidePart? order, GuidePart? protection, GuidePart? bubbles}) => AppGuide(
    on: on ?? this.on,
    version: version ?? this.version,
    order: order ?? this.order,
    protection: protection ?? this.protection,
    bubbles: bubbles ?? this.bubbles,
    returnDays: returnDays,
    returns: returns,
  );

  Map<String, dynamic> toJson() => {
    'on': on,
    'version': version,
    'order': order.toJson(),
    'protection': protection.toJson(),
    'bubbles': bubbles.toJson(),
  };
}

final appGuideProvider = FutureProvider<AppGuide>((ref) async {
  final rows = await ref.watch(supabaseClientProvider).from('app_settings').select('key, value').inFilter('key', [
    'app.guide',
    'returns.window_days',
    'returns.enabled',
  ]);
  final v = {for (final r in rows) r['key'] as String: r['value']};
  return AppGuide.fromJson(
    v['app.guide'],
    returnDays: (v['returns.window_days'] as num?)?.toInt() ?? 7,
    returns: v['returns.enabled'] != false,
  );
}, retry: (_, _) => null);

/// Dernière version du guide vue sur ce téléphone.
abstract final class GuideMemory {
  static const _key = 'guide.version';

  /// Ancienne présentation déjà vue : le guide de départ (version 1) ne se montre pas à ces personnes.
  static const legacyKey = 'mm_onboarding_seen';

  static int seen(SharedPreferences p) => p.getInt(_key) ?? (p.getBool(legacyKey) == true ? 1 : 0);

  static Future<void> save(int version) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (version > seen(p)) await p.setInt(_key, version);
    } catch (_) {}
  }
}

/// Étape des bulles sur l'accueil ; null : pas de bulles.
class HomeBubbles extends Notifier<int?> {
  @override
  int? build() => null;

  void start() => state = 0;
  void next(int count) => state = state == null || state! + 1 >= count ? null : state! + 1;
  void stop() => state = null;
}

final homeBubblesProvider = NotifierProvider<HomeBubbles, int?>(HomeBubbles.new);
