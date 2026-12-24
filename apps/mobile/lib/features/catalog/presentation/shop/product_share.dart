import 'dart:io';

import 'package:flutter/foundation.dart' show consolidateHttpClientResponseBytes;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Partage d'un article (lot F1, maquette FP-M-Partage) : la photo de la couleur choisie, le message réglé dans la
/// console et le lien de l'application. Sans réseau pour la photo, le message part seul.
typedef ProductSharer = Future<void> Function({required String text, required String subject, String? imageUrl});

final productSharerProvider = Provider<ProductSharer>((ref) => shareProduct);

Future<void> shareProduct({required String text, required String subject, String? imageUrl}) async {
  XFile? photo;
  if (imageUrl != null) {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final res = await (await client.getUrl(Uri.parse(imageUrl))).close().timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final bytes = await consolidateHttpClientResponseBytes(res);
        final ext = Uri.parse(imageUrl).path.split('.').last.toLowerCase();
        final (suffix, mime) = switch (ext) {
          'png' => ('png', 'image/png'),
          'webp' => ('webp', 'image/webp'),
          _ => ('jpg', 'image/jpeg'),
        };
        final file = File('${(await getTemporaryDirectory()).path}/burkibuy-article.$suffix');
        await file.writeAsBytes(bytes, flush: true);
        photo = XFile(file.path, mimeType: mime);
      }
    } catch (_) {
      // Photo indisponible : le texte et le lien suffisent.
    } finally {
      client.close();
    }
  }
  await SharePlus.instance.share(ShareParams(text: text, subject: subject, files: photo == null ? null : [photo]));
}
