import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/env.dart';
import 'core/errors/error_reporter.dart';
import 'core/push/push_service.dart';
import 'core/storage/secure_session_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Sélecteur de photos d'Android : plusieurs images se cochent d'un toucher (B98). L'ancien demandait un appui long.
  if (ImagePickerPlatform.instance case final ImagePickerAndroid picker) picker.useAndroidPhotoPicker = true;

  if (!Env.isConfigured) {
    runApp(const _MissingConfigApp());
    return;
  }

  await Supabase.initialize(
    url: Env.supabaseOrigin,
    publishableKey: Env.supabasePublishableKey,
    authOptions: FlutterAuthClientOptions(localStorage: SecureSessionStorage()),
  );

  // Firebase démarre en parallèle : l'accueil s'affiche sans l'attendre (lot 10.9).
  unawaited(initFirebase());
  ErrorReporter.install(Supabase.instance.client);

  runApp(
    ProviderScope(
      // Réseau coupé : deux nouvelles tentatives, puis « Pas de connexion » et « Réessayer » en deux secondes.
      retry: (count, _) => count >= 2 ? null : Duration(milliseconds: 500 * (count + 1)),
      child: const BurkiBuyApp(),
    ),
  );
}

/// Affiché si l'application est compilée sans SUPABASE_URL / SUPABASE_PUBLISHABLE_KEY.
class _MissingConfigApp extends StatelessWidget {
  const _MissingConfigApp();

  @override
  Widget build(BuildContext context) => const MaterialApp(
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Configuration manquante : compiler avec --dart-define-from-file=env/dev.json',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ),
  );
}
