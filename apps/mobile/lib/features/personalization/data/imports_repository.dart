import 'dart:math' as math;
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'image_preparer.dart';

/// Import enregistré (table `assets`, lot 4.4).
class ImportedAsset {
  const ImportedAsset({
    required this.id,
    required this.widthPx,
    required this.heightPx,
    required this.mime,
    required this.previewPath,
  });

  factory ImportedAsset.fromJson(Map<String, dynamic> j) => ImportedAsset(
    id: j['id'] as String,
    widthPx: (j['width_px'] as num).toInt(),
    heightPx: (j['height_px'] as num).toInt(),
    mime: j['mime'] as String,
    previewPath: j['preview_path'] as String,
  );

  final String id;
  final int widthPx;
  final int heightPx;
  final String mime;
  final String previewPath;
}

class ImportFailureServer implements Exception {
  const ImportFailureServer(this.message);
  final String message;
  @override
  String toString() => message;
}

String _ext(String mime) => switch (mime) {
  'image/png' => 'png',
  'image/webp' => 'webp',
  _ => 'jpg',
};

/// Identifiant d'asset (UUID v4), choisi par l'application pour nommer le dossier.
String newAssetId([math.Random? random]) {
  final r = random ?? math.Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Envoi des imports dans le bucket privé `user-uploads` puis enregistrement par
/// `register_upload` (le serveur revérifie les règles M14 et la taille réelle du fichier).
class ImportsRepository {
  ImportsRepository(this._client);

  final SupabaseClient _client;

  static const bucket = 'user-uploads';

  Future<ImportedAsset> upload(PreparedImage image, {required bool rightsConfirmed}) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw const ImportFailureServer('Connectez-vous pour importer une image.');
    final id = newAssetId();
    final original = '$uid/$id/original.${_ext(image.mime)}';
    final preview = '$uid/$id/apercu.${_ext(image.previewMime)}';
    final storage = _client.storage.from(bucket);
    try {
      await storage.uploadBinary(original, image.bytes, fileOptions: FileOptions(contentType: image.mime));
      await storage.uploadBinary(preview, image.previewBytes, fileOptions: FileOptions(contentType: image.previewMime));
      final row = await _client.rpc<Map<String, dynamic>>(
        'register_upload',
        params: {
          'p_asset_id': id,
          'p_mime': image.mime,
          'p_preview_mime': image.previewMime,
          'p_width_px': image.widthPx,
          'p_height_px': image.heightPx,
          'p_bytes': image.bytes.length,
          'p_sha256': image.sha256,
          'p_rights_confirmed': rightsConfirmed,
        },
      );
      return ImportedAsset.fromJson(row);
    } catch (e) {
      // Import abandonné : on retire les fichiers déposés (permis tant qu'il n'est pas enregistré).
      try {
        await storage.remove([original, preview]);
      } catch (_) {}
      throw ImportFailureServer(_message(e));
    }
  }

  /// Copie allégée d'un import (reprise d'une création, lot 4.5).
  Future<Uint8List> previewBytes(ImportedAsset asset) => _client.storage.from(bucket).download(asset.previewPath);

  String _message(Object e) => switch (e) {
    PostgrestException(:final code, :final message) when code == '22023' || code == '54000' || code == 'P0002' =>
      message,
    StorageException(:final statusCode) when statusCode == '413' => 'Image trop lourde : 15 Mo au maximum.',
    StorageException() || PostgrestException() => 'L\'envoi de l\'image a échoué. Réessayez.',
    _ => 'Connexion impossible : vérifiez votre réseau puis réessayez.',
  };
}
