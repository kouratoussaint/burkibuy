import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mm_design_engine/mm_design_engine.dart';

import '../../data/creation_store.dart';
import '../../data/creation_sync.dart';
import 'design_editor_controller.dart';

/// État affiché par l'atelier.
enum SessionStatus {
  /// Rien à enregistrer encore (création vierge).
  idle,

  /// Modifications en cours d'écriture ou d'envoi.
  saving,

  /// Gardé sur le téléphone, envoi en attente (hors connexion).
  local,

  /// Identique au serveur.
  synced,

  /// Modifiée sur un autre appareil : le client doit choisir.
  conflict,

  /// Envoi impossible (modèle de l'équipe, sans copie sur le téléphone) : à réessayer.
  failed,
}

/// Enregistrement d'un document ouvert dans l'atelier (création d'un client ou modèle de
/// l'équipe).
abstract class EditorSession extends ChangeNotifier {
  SessionStatus get status;

  /// Écrit tout de suite ce qui ne l'est pas encore.
  Future<void> flush({bool push = true});
}

/// Sauvegarde automatique d'une création ouverte dans l'atelier (Lot 07 §11) :
/// - écriture sur le téléphone 1,5 s après la dernière modification (et tout de suite
///   quand l'application passe en arrière-plan) : rien n'est perdu en cas de fermeture forcée ;
/// - envoi au serveur ensuite, s'il y a du réseau ;
/// - « Enregistrer » crée en plus une version immuable numérotée.
class CreationSession extends EditorSession {
  CreationSession({
    required this.sync,
    required this.controller,
    required LocalCreation initial,
    this.debounce = const Duration(milliseconds: 1500),
  }) : _current = initial,
       _lastDoc = controller.editor.document,
       _status = initial.state == SyncState.conflict
           ? SessionStatus.conflict
           : initial.neverSynced && initial.state == SyncState.pending && initial.document.isEmpty
           ? SessionStatus.idle
           : initial.state == SyncState.synced
           ? SessionStatus.synced
           : SessionStatus.local {
    controller.addListener(_onChange);
  }

  final CreationSync sync;
  final DesignEditorController controller;
  final Duration debounce;

  LocalCreation _current;
  CreationDocument _lastDoc;
  Timer? _timer;
  bool _dirty = false;
  Future<void>? _pushing;
  bool _pushAgain = false;
  SessionStatus _status;

  LocalCreation get creation => _current;
  @override
  SessionStatus get status => _status;
  String get id => _current.id;

  bool _disposed = false;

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
    if (_status != SessionStatus.conflict) _set(SessionStatus.saving);
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(flush()));
  }

  /// Écrit tout de suite sur le téléphone ce qui n'y est pas encore, puis tente l'envoi.
  @override
  Future<void> flush({bool push = true}) async {
    _timer?.cancel();
    if (_dirty) {
      _dirty = false;
      _current = await sync.saveLocal(
        _current.copyWith(document: controller.editor.document.toJson(), updatedAt: DateTime.now()),
      );
      if (_status != SessionStatus.conflict) _set(SessionStatus.local);
    }
    if (push && _current.state == SyncState.pending) await _push();
  }

  Future<void> _push() async {
    if (_pushing != null) {
      _pushAgain = true;
      return _pushing;
    }
    final run = () async {
      do {
        _pushAgain = false;
        try {
          _current = await sync.push(_current.id);
        } catch (_) {
          // Refus ou erreur : reste sur le téléphone, nouvel essai plus tard.
        }
      } while (_pushAgain && _current.state == SyncState.pending);
      _set(switch (_current.state) {
        SyncState.synced => _dirty ? SessionStatus.saving : SessionStatus.synced,
        SyncState.pending => SessionStatus.local,
        SyncState.conflict => SessionStatus.conflict,
      });
    }();
    _pushing = run;
    try {
      await run;
    } finally {
      _pushing = null;
    }
  }

  /// « Enregistrer » : version immuable numérotée. Lève [CreationOffline] sans réseau
  /// (le brouillon reste sur le téléphone) et [CreationRejected] si le serveur refuse.
  Future<int> saveVersion() async {
    _dirty = true; // même sans modification, une version est demandée
    await flush(push: false);
    await _pushing;
    if (_current.state == SyncState.conflict) {
      _set(SessionStatus.conflict);
      throw StateError('conflict');
    }
    _set(SessionStatus.saving);
    try {
      _current = await sync.push(_current.id, newVersion: true);
    } finally {
      _set(switch (_current.state) {
        SyncState.synced => SessionStatus.synced,
        SyncState.pending => SessionStatus.local,
        SyncState.conflict => SessionStatus.conflict,
      });
    }
    if (_current.state == SyncState.conflict) throw StateError('conflict');
    return _current.lastVersionNo ?? 0;
  }

  /// Change le titre (écrit sur le téléphone puis envoyé).
  Future<void> rename(String title) async {
    _current = _current.copyWith(title: title.trim());
    _dirty = true;
    await flush();
  }

  /// Fin de session : ce qui n'est pas encore écrit l'est, puis envoyé (sans attendre).
  @override
  void dispose() {
    controller.removeListener(_onChange);
    _timer?.cancel();
    _disposed = true;
    if (_dirty) unawaited(flush());
    super.dispose();
  }
}
