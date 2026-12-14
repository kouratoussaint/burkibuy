import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'system_probe.dart';

/// Résultats des mesures, gardés sur le téléphone (dossier cache de l'application) pour
/// survivre à une fermeture. Une session d'endurance écrit aussi sa progression : si
/// l'application s'arrête pendant les 30 minutes, la session est signalée « interrompue »
/// au lancement suivant.
class ResultsStore extends ChangeNotifier {
  ResultsStore({Directory? directory}) : _dir = directory ?? Directory.systemTemp;

  final Directory _dir;
  final List<Map<String, Object?>> runs = [];

  File get _results => File('${_dir.path}/mm_proto3d_resultats.json');
  File get _soak => File('${_dir.path}/mm_proto3d_endurance_en_cours.json');
  File get _errors => File('${_dir.path}/mm_proto3d_erreurs.log');

  /// Erreur Dart non rattrapée (les plantages natifs, eux, ne laissent que l'étape en cours).
  void recordError(Object error, StackTrace? stack) {
    try {
      final first = stack?.toString().split('\n').take(6).join(' | ') ?? '';
      _errors.writeAsStringSync(
        '${DateTime.now().toIso8601String()} $error $first\n',
        mode: FileMode.append,
        flush: true,
      );
    } on Object {
      // Journal impossible à écrire : rien à faire.
    }
  }

  Future<List<String>> _takeErrors() async {
    if (!await _errors.exists()) return const [];
    final lines = (await _errors.readAsLines()).where((l) => l.trim().isNotEmpty).toList();
    await _errors.delete();
    return lines.length > 10 ? lines.sublist(lines.length - 10) : lines;
  }

  Future<void> load() async {
    try {
      if (await _results.exists()) {
        final data = jsonDecode(await _results.readAsString()) as List<dynamic>;
        runs
          ..clear()
          ..addAll(data.cast<Map<String, dynamic>>());
      }
      if (await _soak.exists()) {
        final progress = jsonDecode(await _soak.readAsString()) as Map<String, dynamic>;
        await _soak.delete();
        final errors = await _takeErrors();
        runs.add({
          ...progress,
          'statut': 'interrompue',
          'remarque': interruptionCause(progress, errors),
          if (errors.isNotEmpty) 'erreurs_dart': errors,
        });
        await _save();
      }
    } on Object {
      // Fichier illisible : on repart d'une liste vide plutôt que de bloquer le banc.
    }
    notifyListeners();
  }

  Future<void> add(Map<String, Object?> run) async {
    runs.add(run);
    await _save();
    notifyListeners();
  }

  Future<void> clear() async {
    runs.clear();
    await _save();
    notifyListeners();
  }

  // Mesure en cours (complète ou endurance) : écrite dès l'ouverture de l'écran de mesure,
  // y compris pendant le chargement du moteur, et à chaque passage premier plan / arrière-plan.
  Map<String, Object?>? _progress;
  bool _foreground = true;

  Future<void> writeSoakProgress(Map<String, Object?> progress) async {
    _progress = {...progress, 'au_premier_plan': _foreground};
    await _soak.writeAsString(jsonEncode(_progress));
  }

  /// Met à jour quelques champs de la mesure en cours (étape, etc.).
  Future<void> updateProgress(Map<String, Object?> fields) async {
    final current = _progress;
    if (current != null) await writeSoakProgress({...current, ...fields});
  }

  /// Appelé à chaque passage premier plan / arrière-plan. Écriture synchrone : Android peut
  /// arrêter le processus juste après sa mise en arrière-plan.
  void setForeground(bool foreground) {
    _foreground = foreground;
    final current = _progress;
    if (current == null) return;
    _progress = {...current, 'au_premier_plan': foreground};
    try {
      _soak.writeAsStringSync(jsonEncode(_progress), flush: true);
    } on Object {
      // Écriture impossible : la cause de l'arrêt restera indéterminée.
    }
  }

  Future<void> endSoak() async {
    _progress = null;
    if (await _soak.exists()) await _soak.delete();
    if (await _errors.exists()) await _errors.delete();
  }

  Future<void> _save() => _results.writeAsString(jsonEncode(runs));

  /// Texte copié par « Copier les résultats » : appareil + toutes les mesures.
  String export(DeviceDescription device, {double? refreshRate}) => const JsonEncoder.withIndent('  ').convert({
    'outil': 'MON MOOD. prototype 3D (lot 5.1)',
    'appareil': {...device.toJson(), 'frequence_ecran_hz': refreshRate?.round()},
    'mesures': runs,
  });
}

/// Cause probable d'une mesure interrompue, d'après le dernier état écrit.
String interruptionCause(Map<String, dynamic> progress, List<String> errors) {
  final step = progress['etape'] ?? 'inconnue';
  if (errors.isNotEmpty) return "Arrêt après une erreur Dart (voir « erreurs_dart »), étape : $step.";
  if (progress['au_premier_plan'] == false) {
    return "L'application était en arrière-plan quand elle s'est arrêtée : fermée par l'utilisateur ou par "
        'Android. Pas un plantage du moteur.';
  }
  if (progress['au_premier_plan'] == true) {
    return "L'application était à l'écran, sans erreur Dart : plantage natif probable du moteur, étape : $step.";
  }
  return "Arrêt sans erreur Dart (version précédente du banc : premier plan inconnu), étape : $step.";
}

double median(List<double> values) {
  if (values.isEmpty) return 0;
  final sorted = [...values]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

double round1(double v) => (v * 10).roundToDouble() / 10;
