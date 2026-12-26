import 'package:firebase_core/firebase_core.dart';

const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
const _appId = String.fromEnvironment('FIREBASE_APP_ID');
const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
const _bucket = String.fromEnvironment('FIREBASE_STORAGE_BUCKET');

/// Configuration Firebase de l'application Android `com.fasosoft.burkibuy`, fournie à la construction de l'APK depuis
/// le secret GitHub GOOGLE_SERVICES_JSON (scripts/deploy/firebase-app.mjs). Elle identifie l'application et ne donne
/// aucun droit d'envoi. Nulle sans ce secret : l'application démarre sans notifications sur le téléphone.
const FirebaseOptions? firebaseAndroidOptions = _apiKey == '' || _appId == '' || _senderId == '' || _projectId == ''
    ? null
    : FirebaseOptions(
        apiKey: _apiKey,
        appId: _appId,
        messagingSenderId: _senderId,
        projectId: _projectId,
        storageBucket: _bucket == '' ? null : _bucket,
      );
