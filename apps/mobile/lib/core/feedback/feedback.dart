import 'dart:io' show Platform;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Animations, sons et vibrations (D108) : réglages du téléphone (Réglages › Animations et sons), activés par défaut
/// (réponse du 17/12/2026 : « Activés partout »). Les sons suivent le volume « système » : muets en mode silencieux.
class FeedbackPrefs {
  const FeedbackPrefs({this.animations = true, this.sounds = true, this.vibrations = true});

  final bool animations;
  final bool sounds;
  final bool vibrations;

  FeedbackPrefs copyWith({bool? animations, bool? sounds, bool? vibrations}) => FeedbackPrefs(
    animations: animations ?? this.animations,
    sounds: sounds ?? this.sounds,
    vibrations: vibrations ?? this.vibrations,
  );
}

class FeedbackPrefsNotifier extends Notifier<FeedbackPrefs> {
  static const _keys = (a: 'fx.animations', s: 'fx.sounds', v: 'fx.vibrations');

  @override
  FeedbackPrefs build() {
    _load();
    return const FeedbackPrefs();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      state = FeedbackPrefs(
        animations: p.getBool(_keys.a) ?? true,
        sounds: p.getBool(_keys.s) ?? true,
        vibrations: p.getBool(_keys.v) ?? true,
      );
    } catch (_) {}
  }

  Future<void> set({bool? animations, bool? sounds, bool? vibrations}) async {
    state = state.copyWith(animations: animations, sounds: sounds, vibrations: vibrations);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_keys.a, state.animations);
      await p.setBool(_keys.s, state.sounds);
      await p.setBool(_keys.v, state.vibrations);
    } catch (_) {}
  }
}

final feedbackPrefsProvider = NotifierProvider<FeedbackPrefsNotifier, FeedbackPrefs>(FeedbackPrefsNotifier.new);

/// Les sept sons (et le cran du glisser), fichiers `assets/sounds/<nom>.wav`.
enum MmSound { tap, add, like, ok, err, order, cash, tick }

enum MmHaptic { light, medium, success, error }

/// Joue un son et une vibration selon les réglages. Jamais d'erreur visible : un son qui ne part pas ne bloque rien.
class FeedbackService {
  FeedbackService(this._prefs);

  final FeedbackPrefs Function() _prefs;
  final _players = <MmSound, AudioPlayer>{};

  /// Tests : pas de lecteur audio (greffon absent).
  static final _inTests = !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  static final _context = AudioContext(
    android: const AudioContextAndroid(
      usageType: AndroidUsageType.assistanceSonification,
      contentType: AndroidContentType.sonification,
      audioFocus: AndroidAudioFocus.none,
    ),
    iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
  );

  Future<void> play(MmSound s) async {
    if (!_prefs().sounds || kIsWeb || _inTests) return;
    try {
      final p = _players[s] ??= AudioPlayer()..setPlayerMode(PlayerMode.lowLatency);
      await p.setAudioContext(_context);
      await p.stop();
      await p.play(AssetSource('sounds/${s.name}.wav'));
    } catch (_) {}
  }

  Future<void> haptic(MmHaptic h) async {
    if (!_prefs().vibrations) return;
    try {
      switch (h) {
        case MmHaptic.light:
          await HapticFeedback.selectionClick();
        case MmHaptic.medium:
          await HapticFeedback.lightImpact();
        case MmHaptic.success:
          await HapticFeedback.mediumImpact();
        case MmHaptic.error:
          await HapticFeedback.heavyImpact();
      }
    } catch (_) {}
  }

  /// Son et vibration ensemble (validation, ajout, erreur).
  void fire(MmSound s, [MmHaptic? h]) {
    play(s);
    if (h != null) haptic(h);
  }
}

final feedbackProvider = Provider<FeedbackService>((ref) => FeedbackService(() => ref.read(feedbackPrefsProvider)));

/// Animations voulues : réglage de l'application et réglage « réduire les animations » du téléphone.
bool mmAnimate(BuildContext context, WidgetRef ref) =>
    ref.watch(feedbackPrefsProvider).animations && !MediaQuery.disableAnimationsOf(context);
