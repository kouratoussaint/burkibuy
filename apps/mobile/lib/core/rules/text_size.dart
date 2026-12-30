import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Taille du texte de l'application (lot 5), pour ce téléphone.
enum TextSize {
  small('Petite', .9),
  normal('Normale', 1),
  large('Grande', 1.15),
  huge('Très grande', 1.3);

  const TextSize(this.label, this.scale);
  final String label;
  final double scale;
}

/// null : suit le réglage du téléphone (choix de départ).
class TextSizeNotifier extends Notifier<TextSize?> {
  static const _key = 'ui.text_size';

  @override
  TextSize? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    try {
      final v = (await SharedPreferences.getInstance()).getString(_key);
      final saved = TextSize.values.where((s) => s.name == v).firstOrNull;
      if (saved != null && ref.mounted) state = saved;
    } catch (_) {}
  }

  Future<void> set(TextSize? size) async {
    state = size;
    try {
      final p = await SharedPreferences.getInstance();
      size == null ? await p.remove(_key) : await p.setString(_key, size.name);
    } catch (_) {}
  }
}

final textSizeProvider = NotifierProvider<TextSizeNotifier, TextSize?>(TextSizeNotifier.new);

/// Applique la taille choisie à tout l'écran.
class TextSizeScope extends ConsumerWidget {
  const TextSizeScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = ref.watch(textSizeProvider);
    if (size == null) return child;
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(size.scale)),
      child: child,
    );
  }
}
