import 'package:firebase_core/firebase_core.dart';

/// Configuration Firebase de l'application Android `com.fasosoft.monmood` (projet « mon-mood »), reprise de
/// google-services.json (16/12/2026). Ces valeurs identifient l'application ; elles ne sont pas secrètes (elles se
/// trouvent dans tout APK) et ne donnent aucun droit d'envoi. La clé doit être restreinte à l'application Android
/// dans la console Google Cloud (voir docs/operations/NOTIFICATIONS_PUSH.md). L'envoi des notifications passe par
/// le serveur, avec un compte de service qui n'est jamais dans l'application.
const firebaseAndroidOptions = FirebaseOptions(
  apiKey: 'AIzaSyCseGYG9m3ou7Gcf4CYG2elRdF-sHwaiMI',
  appId: '1:1029049976286:android:7c2c861fc47e141805494f',
  messagingSenderId: '1029049976286',
  projectId: 'mon-mood',
  storageBucket: 'mon-mood.firebasestorage.app',
);
