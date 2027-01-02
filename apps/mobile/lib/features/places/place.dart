import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase/providers.dart';

/// Position et repère vocal d'une adresse (maquettes GP-1 et GP-2, 02/01/2027). Les deux sont facultatifs.
class Place {
  const Place({this.at, this.voicePath, this.voiceSeconds, this.voiceBytes});

  /// Adresse enregistrée (`lat`, `lng`, `voice_path`) ou adresse d'une commande (`voice`).
  factory Place.fromJson(Map<String, dynamic>? j) {
    final lat = (j?['lat'] as num?)?.toDouble(), lng = (j?['lng'] as num?)?.toDouble();
    return Place(
      at: lat == null || lng == null ? null : LatLng(lat, lng),
      voicePath: (j?['voice_path'] ?? j?['voice']) as String?,
      voiceSeconds: (j?['voice_seconds'] as num?)?.toInt(),
    );
  }

  final LatLng? at;
  final String? voicePath;
  final int? voiceSeconds;

  /// Enregistrement fait à l'instant, envoyé avec l'adresse.
  final Uint8List? voiceBytes;

  bool get hasVoice => voicePath != null || voiceBytes != null;
  bool get isEmpty => at == null && !hasVoice;

  Place withPosition(LatLng? p) =>
      Place(at: p, voicePath: voicePath, voiceSeconds: voiceSeconds, voiceBytes: voiceBytes);
  Place withVoice({String? path, int? seconds, Uint8List? bytes}) =>
      Place(at: at, voicePath: path, voiceSeconds: seconds, voiceBytes: bytes);

  Map<String, dynamic> toRow() => {
    'lat': at?.latitude,
    'lng': at?.longitude,
    'voice_path': voicePath,
    'voice_seconds': voicePath == null ? null : voiceSeconds,
  };
}

/// Centre de la carte tant qu'aucune position n'est choisie.
LatLng cityCenter(String? city) => switch ((city ?? '').trim().toLowerCase()) {
  'bobo-dioulasso' || 'bobo dioulasso' || 'bobo' => const LatLng(11.1771, -4.2979),
  'koudougou' => const LatLng(12.2526, -2.3627),
  'banfora' => const LatLng(10.6333, -4.7667),
  'ouahigouya' => const LatLng(13.5828, -2.4216),
  'kaya' => const LatLng(13.0917, -1.0844),
  'fada n\'gourma' || 'fada' => const LatLng(12.0616, 0.3583),
  _ => const LatLng(12.3714, -1.5197),
};

/// Itinéraire dans l'application de cartes du téléphone.
Uri directionsTo(LatLng p) =>
    Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': '${p.latitude},${p.longitude}'});

class PlaceFailure implements Exception {
  const PlaceFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Ce que la console permet : position, repère vocal.
typedef PlaceOptions = ({bool position, bool voice});

final placeOptionsProvider = FutureProvider<PlaceOptions>((ref) async {
  final rows = await ref.watch(supabaseClientProvider).from('app_settings').select('key, value').inFilter('key', [
    'addresses.position',
    'addresses.voice',
  ]);
  final v = {for (final r in rows) r['key'] as String: r['value']};
  return (position: v['addresses.position'] == true, voice: v['addresses.voice'] == true);
}, retry: (_, _) => null);

/// Position actuelle du téléphone, demandée seulement quand la personne appuie sur le bouton.
final locatorProvider = Provider<Future<LatLng> Function()>(
  (ref) => () async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const PlaceFailure('Activez la localisation du téléphone, puis réessayez.');
    }
    var allowed = await Geolocator.checkPermission();
    if (allowed == LocationPermission.denied) allowed = await Geolocator.requestPermission();
    if (allowed == LocationPermission.denied || allowed == LocationPermission.deniedForever) {
      throw const PlaceFailure('Position refusée. Placez le repère sur la carte.');
    }
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      return LatLng(p.latitude, p.longitude);
    } on TimeoutException {
      throw const PlaceFailure('Position introuvable ici. Placez le repère sur la carte.');
    }
  },
);

/// Enregistreur du repère vocal : 30 secondes au plus, voix seule, fichier léger.
abstract class VoiceRecorder {
  static const maxSeconds = 30;

  /// Faux si le micro est refusé.
  Future<bool> start();
  Future<Uint8List?> stop();
  Future<void> dispose();
}

class _PhoneRecorder implements VoiceRecorder {
  final _rec = AudioRecorder();

  @override
  Future<bool> start() async {
    if (!await _rec.hasPermission()) return false;
    final path = kIsWeb ? '' : '${(await getTemporaryDirectory()).path}/repere.m4a';
    await _rec.start(const RecordConfig(bitRate: 32000, sampleRate: 22050, numChannels: 1), path: path);
    return true;
  }

  @override
  Future<Uint8List?> stop() async {
    final path = await _rec.stop();
    if (path == null || kIsWeb) return null;
    final file = File(path);
    final bytes = await file.readAsBytes();
    await file.delete();
    return bytes;
  }

  @override
  Future<void> dispose() => _rec.dispose();
}

final voiceRecorderProvider = Provider<VoiceRecorder Function()>((ref) => _PhoneRecorder.new);

/// Lecture d'un repère vocal ; une seule à la fois dans l'application.
abstract class VoicePlayer {
  Stream<void> get onEnd;
  Future<void> play({String? url, Uint8List? bytes});
  Future<void> stop();
  Future<void> dispose();
}

class _PhonePlayer implements VoicePlayer {
  final _p = AudioPlayer();

  @override
  Stream<void> get onEnd => _p.onPlayerComplete;
  @override
  Future<void> play({String? url, Uint8List? bytes}) =>
      _p.play(bytes != null ? BytesSource(bytes, mimeType: 'audio/mp4') : UrlSource(url!));
  @override
  Future<void> stop() => _p.stop();
  @override
  Future<void> dispose() => _p.dispose();
}

final voicePlayerProvider = Provider<VoicePlayer Function()>((ref) => _PhonePlayer.new);

/// Fichiers des repères vocaux : dépôt dans le dossier de la personne, écoute par un lien de courte durée.
class VoiceStore {
  const VoiceStore(this._client);

  static const bucket = 'address-voices';
  final SupabaseClient _client;

  Future<String> upload(Uint8List bytes) async {
    final path = '${_client.auth.currentUser!.id}/${DateTime.now().microsecondsSinceEpoch}.m4a';
    await _client.storage
        .from(bucket)
        .uploadBinary(path, bytes, fileOptions: const FileOptions(contentType: 'audio/mp4'));
    return path;
  }

  Future<String> url(String path) => _client.storage.from(bucket).createSignedUrl(path, 600);
}

final voiceStoreProvider = Provider((ref) => VoiceStore(ref.watch(supabaseClientProvider)));
