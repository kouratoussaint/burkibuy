import 'dart:async';

import 'package:mm_design_engine/mm_design_engine.dart';

import '../../data/templates_repository.dart';
import 'creation_session.dart';
import 'design_editor_controller.dart';

/// Conception d'un modèle par l'équipe (lot 4.6) : le brouillon est enregistré sur le
/// serveur 1,5 s après la dernière modification ; « Publier » crée une version immuable.
/// (Pas de copie sur le téléphone : l'équipe travaille connectée.)
class TemplateDraftSession extends EditorSession {
  TemplateDraftSession({
    required this.repository,
    required this.controller,
    required this.templateId,
    this.debounce = const Duration(milliseconds: 1500),
  }) : _lastDoc = controller.editor.document {
    controller.addListener(_onChange);
  }

  final TemplatesRepository repository;
  final DesignEditorController controller;
  final String templateId;
  final Duration debounce;

  CreationDocument _lastDoc;
  Timer? _timer;
  bool _dirty = false;
  bool _disposed = false;
  SessionStatus _status = SessionStatus.idle;
  Future<void>? _saving;

  @override
  SessionStatus get status => _status;

  void _set(SessionStatus s) {
    if (_status == s || _disposed) return;
    _status = s;
    notifyListeners();
  }

  void _onChange() {
    final doc = controller.editor.document;
    if (identical(doc, _lastDoc) || controller.gestureActive) return;
    _lastDoc = doc;
    _dirty = true;
    _set(SessionStatus.saving);
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(flush().catchError((_) {})));
  }

  /// Enregistre le brouillon sur le serveur ; lève [TemplateFailure] en cas d'échec.
  @override
  Future<void> flush({bool push = true, bool force = false}) async {
    _timer?.cancel();
    await _saving;
    if (!_dirty && !force) return;
    _dirty = false;
    _set(SessionStatus.saving);
    final run = repository.saveDraft(templateId, controller.editor.document.toJson());
    _saving = run;
    try {
      await run;
      _set(_dirty ? SessionStatus.saving : SessionStatus.synced);
    } catch (_) {
      _dirty = true;
      _set(SessionStatus.failed);
      rethrow;
    } finally {
      _saving = null;
    }
  }

  /// Enregistre le brouillon puis publie une nouvelle version ; renvoie son numéro.
  Future<int> publish() async {
    await flush(force: true);
    return repository.publish(templateId);
  }

  @override
  void dispose() {
    controller.removeListener(_onChange);
    _timer?.cancel();
    _disposed = true;
    if (_dirty) unawaited(flush().catchError((_) {}));
    super.dispose();
  }
}
