import 'dart:typed_data';

/// Règles d'import des images clients (M14, validée le 14/12/2026). Le serveur
/// (`register_upload`, bucket `user-uploads`) vérifie les mêmes limites.
abstract final class ImportRules {
  static const maxBytes = 15 * 1024 * 1024;
  static const minSidePx = 300;
  static const maxSidePx = 8000;
  static const maxImagesPerCreation = 10;

  /// Copie allégée sur laquelle travaille l'éditeur (l'original est conservé à part).
  static const previewMaxSidePx = 1600;
}

enum SourceFormat {
  jpeg('image/jpeg'),
  png('image/png'),
  webp('image/webp'),

  /// Photo HEIC/HEIF d'un téléphone : convertie en JPEG avant l'envoi.
  heic('image/heic');

  const SourceFormat(this.mime);
  final String mime;

  /// PNG et WebP peuvent porter de la transparence : elle est conservée.
  bool get mayHaveAlpha => this == png || this == webp;
}

/// Refus d'un import, avec un message à afficher tel quel.
class ImportFailure implements Exception {
  const ImportFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Format réel d'après les premiers octets (l'extension et le type annoncé ne comptent pas).
/// SVG, PDF, GIF et tout autre format : null (refusés au MVP, M14).
SourceFormat? detectFormat(Uint8List b) {
  bool at(int offset, List<int> sig) {
    if (b.length < offset + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (b[offset + i] != sig[i]) return false;
    }
    return true;
  }

  if (at(0, const [0xFF, 0xD8, 0xFF])) return SourceFormat.jpeg;
  if (at(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return SourceFormat.png;
  if (at(0, 'RIFF'.codeUnits) && at(8, 'WEBP'.codeUnits)) return SourceFormat.webp;
  if (at(4, 'ftyp'.codeUnits) && b.length >= 12) {
    final brand = String.fromCharCodes(b.sublist(8, 12));
    if (const {'heic', 'heix', 'hevc', 'hevx', 'heim', 'heis', 'mif1', 'msf1'}.contains(brand)) {
      return SourceFormat.heic;
    }
  }
  return null;
}

String formatMegabytes(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} Mo';
