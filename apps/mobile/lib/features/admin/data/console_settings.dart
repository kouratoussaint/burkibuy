import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/supabase/providers.dart';

/// Réglages publics lus par la console hors de la page Paramètres (lot F2) : tailles et teintes proposées,
/// seuils des clients et du rapport. Valeurs d'origine pendant le chargement ou hors connexion.
class ConsoleSettings {
  const ConsoleSettings({
    this.sizes = const ['S', 'M', 'L', 'XL', 'XXL', 'XXXL', 'XXXXL'],
    this.palette = const [
      '#111827',
      '#FFFFFF',
      '#6B7280',
      '#DC2626',
      '#F97316',
      '#FACC15',
      '#16A34A',
      '#0EA5E9',
      '#1D4ED8',
      '#7C3AED',
      '#DB2777',
      '#92400E',
    ],
    this.loyalMin = 2,
    this.relaunchDays = 60,
    this.growthThreshold = 10,
    this.cancelThreshold = 10,
  });

  static const keys = [
    'catalog.sizes',
    'catalog.color_palette',
    'customers.loyal_min_orders',
    'customers.relaunch_days',
    'stats.growth_threshold',
    'stats.cancel_threshold',
  ];

  factory ConsoleSettings.fromSettings(Map<String, Object?> v) {
    const d = ConsoleSettings();
    int n(String k, int def) => v[k] is num ? (v[k]! as num).toInt() : def;
    List<String> l(String k, List<String> def) => v[k] is List ? (v[k]! as List).whereType<String>().toList() : def;
    return ConsoleSettings(
      sizes: l('catalog.sizes', d.sizes),
      palette: l('catalog.color_palette', d.palette),
      loyalMin: n('customers.loyal_min_orders', 2),
      relaunchDays: n('customers.relaunch_days', 60),
      growthThreshold: n('stats.growth_threshold', 10),
      cancelThreshold: n('stats.cancel_threshold', 10),
    );
  }

  final List<String> sizes;
  final List<String> palette;
  final int loyalMin;
  final int relaunchDays;
  final int growthThreshold;
  final int cancelThreshold;
}

final consoleSettingsProvider = FutureProvider<ConsoleSettings>((ref) async {
  try {
    final rows = await ref
        .watch(supabaseClientProvider)
        .from('app_settings')
        .select('key, value')
        .inFilter('key', ConsoleSettings.keys);
    return ConsoleSettings.fromSettings({for (final r in rows) r['key'] as String: r['value']});
  } catch (_) {
    return const ConsoleSettings();
  }
});

/// Lecture synchrone.
ConsoleSettings consoleSettings(WidgetRef ref) => ref.watch(consoleSettingsProvider).value ?? const ConsoleSettings();
