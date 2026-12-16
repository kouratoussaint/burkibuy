import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/push/push_service.dart';
import 'core/router/app_router.dart';
import 'design_system/theme.dart';

class MonMoodApp extends ConsumerStatefulWidget {
  const MonMoodApp({super.key});

  @override
  ConsumerState<MonMoodApp> createState() => _MonMoodAppState();
}

class _MonMoodAppState extends ConsumerState<MonMoodApp> {
  @override
  void initState() {
    super.initState();
    // Notifications push : jeton enregistré à la connexion ; une notification touchée ouvre son écran.
    ref.read(pushServiceProvider).start((route) => ref.read(routerProvider).push(route));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'MON MOOD.',
      debugShowCheckedModeBanner: false,
      theme: MmTheme.light(),
      routerConfig: ref.watch(routerProvider),
      locale: const Locale('fr'),
    );
  }
}
