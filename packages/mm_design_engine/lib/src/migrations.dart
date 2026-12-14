import 'document.dart';

/// Migration d'une version N vers N + 1, sur le JSON brut (Lot 07 §11).
typedef DocumentMigration = Map<String, dynamic> Function(Map<String, dynamic> json);

/// Registre des migrations : clé = version de départ. Vide en version 1 ; chaque
/// nouvelle version du format ajoute une entrée et ses tests (exemples avant/après).
const Map<int, DocumentMigration> documentMigrations = {};

class MigrationException implements Exception {
  const MigrationException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Amène un document JSON à la version courante. Refuse un document plus récent
/// que l'application (mise à jour de l'application nécessaire) ou sans migration connue.
Map<String, dynamic> migrateDocument(
  Map<String, dynamic> json, {
  Map<int, DocumentMigration> migrations = documentMigrations,
  int target = currentSchemaVersion,
}) {
  final version = json['schema_version'];
  if (version is! int || version < 1) throw const MigrationException('Version de document absente ou invalide.');
  if (version > target) {
    throw MigrationException('Document en version $version : mettez à jour l\'application pour l\'ouvrir.');
  }
  var current = json;
  for (var v = version; v < target; v++) {
    final step = migrations[v];
    if (step == null) throw MigrationException('Aucune migration de la version $v vers ${v + 1}.');
    current = step(current);
    if (current['schema_version'] != v + 1) {
      throw MigrationException('La migration $v → ${v + 1} n\'a pas mis à jour schema_version.');
    }
  }
  return current;
}
