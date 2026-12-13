import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/router/app_router.dart';
import 'design_system/theme.dart';

class MonMoodApp extends ConsumerWidget {
  const MonMoodApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'MON MOOD.',
      debugShowCheckedModeBanner: false,
      theme: MmTheme.light(),
      routerConfig: ref.watch(routerProvider),
      locale: const Locale('fr'),
    );
  }
}
