import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mm_design_engine/mm_design_engine.dart' as engine;
import 'package:burkibuy/features/personalization/data/creation_store.dart';
import 'package:burkibuy/features/personalization/data/creation_sync.dart';
import 'package:burkibuy/features/personalization/data/creations_repository.dart';
import 'package:burkibuy/features/personalization/data/zones_repository.dart';
import 'package:burkibuy/features/personalization/presentation/editor/creation_session.dart';
import 'package:burkibuy/features/personalization/presentation/editor/design_editor_controller.dart';

import 'creation_fakes.dart';

const _p = '20000000-0000-4000-8000-000000000001';
const _v = '30000000-0000-4000-8000-000000000001';
const _zoneId = '40000000-0000-4000-8000-000000000001';

Map<String, dynamic> _doc(String text) => engine.CreationDocument(
  productId: _p,
  variantId: _v,
  zones: [
    engine.ZoneDesign(
      zoneId: _zoneId,
      zoneCode: 'poitrine',
      widthMm: 280,
      heightMm: 360,
      elements: [
        engine.TextElement(
          id: 'text-1',
          box: const engine.Box(x: 0.5, y: 0.5, w: 0.5, h: 0.1),
          text: text,
          fontFamily: 'Poppins',
          fontSizeMm: 30,
        ),
      ],
    ),
  ],
).toJson();

LocalCreation _creation(String id, {String text = 'BF', DateTime? at}) => LocalCreation(
  id: id,
  productId: _p,
  variantId: _v,
  productName: 'T-shirt',
  title: 'T-shirt',
  document: _doc(text),
  updatedAt: at ?? DateTime.now(),
);

String _id(int n) => '60000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

void main() {
  late Directory dir;
  late CreationStore store;
  late FakeCreationsRepository server;
  late CreationSync sync;
  var n = 100;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('burkibuy_sync_');
    store = CreationStore(root: () async => dir);
    server = FakeCreationsRepository();
    sync = CreationSync(store, server, newId: () => _id(++n));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('brouillon restauré après fermeture forcée (Lot 07 §11)', () async {
    await sync.saveLocal(_creation(_id(1), text: 'Avant fermeture'));
    // Écriture interrompue d'un autre brouillon : le fichier temporaire est ignoré.
    File('${dir.path}/creations/${_id(2)}.json.tmp').writeAsStringSync('{"id": "tronqu');
    final reopened = CreationStore(root: () async => dir); // nouveau processus
    final list = await reopened.list();
    expect(list.map((c) => c.id), [_id(1)]);
    expect(list.single.state, SyncState.pending);
    expect(list.single.document['zones'][0]['elements'][0]['text'], 'Avant fermeture');
  });

  test('hors connexion : reste sur le téléphone ; au retour du réseau, envoyé en révision 1', () async {
    await sync.saveLocal(_creation(_id(1)));
    server.offline = true;
    expect((await sync.push(_id(1))).state, SyncState.pending);
    server.offline = false;
    final synced = await sync.push(_id(1));
    expect(synced.state, SyncState.synced);
    expect(synced.baseRevision, 1);
    expect(server.server[_id(1)]!.revision, 1);
  });

  test('« Enregistrer » : versions 1 puis 2 ; sans réseau, l\'écran est prévenu', () async {
    await sync.saveLocal(_creation(_id(1)));
    expect((await sync.push(_id(1), newVersion: true)).lastVersionNo, 1);
    expect((await sync.push(_id(1), newVersion: true)).lastVersionNo, 2);
    server.offline = true;
    expect(() => sync.push(_id(1), newVersion: true), throwsA(isA<CreationOffline>()));
  });

  test('modifiée ailleurs : conflit, rien n\'est écrasé ; « Celle de ce téléphone »', () async {
    await sync.saveLocal(_creation(_id(1)));
    await sync.push(_id(1));
    server.editElsewhere(_id(1), title: 'Tablette', document: _doc('Autre appareil'));
    await sync.saveLocal(
      (await store.read(_id(1)))!.copyWith(document: _doc('Ce téléphone'), updatedAt: DateTime.now()),
    );
    final c = await sync.push(_id(1));
    expect(c.state, SyncState.conflict);
    expect(c.serverCopy!.title, 'Tablette');
    expect(c.document['zones'][0]['elements'][0]['text'], 'Ce téléphone');
    expect(server.server[_id(1)]!.c.document['zones'][0]['elements'][0]['text'], 'Autre appareil');

    final mine = await sync.resolve(_id(1), ConflictChoice.keepMine);
    expect(mine.state, SyncState.synced);
    expect(server.server[_id(1)]!.c.document['zones'][0]['elements'][0]['text'], 'Ce téléphone');
  });

  test('conflit : « L\'autre version » puis « Garder les deux »', () async {
    await sync.saveLocal(_creation(_id(1)));
    await sync.push(_id(1));
    server.editElsewhere(_id(1), title: 'Tablette', document: _doc('Autre appareil'));
    await sync.saveLocal(
      (await store.read(_id(1)))!.copyWith(document: _doc('Ce téléphone'), updatedAt: DateTime.now()),
    );
    await sync.push(_id(1));
    final theirs = await sync.resolve(_id(1), ConflictChoice.keepTheirs);
    expect(theirs.title, 'Tablette');
    expect(theirs.state, SyncState.synced);

    server.editElsewhere(_id(1), title: 'Tablette 2', document: _doc('Encore ailleurs'));
    await sync.saveLocal((await store.read(_id(1)))!.copyWith(document: _doc('Ici'), updatedAt: DateTime.now()));
    await sync.push(_id(1));
    final copy = await sync.resolve(_id(1), ConflictChoice.keepBoth);
    expect(copy.id, isNot(_id(1)));
    expect(copy.title, 'Tablette (copie)');
    expect(copy.document['zones'][0]['elements'][0]['text'], 'Ici');
    expect(copy.state, SyncState.synced);
    expect((await store.read(_id(1)))!.document['zones'][0]['elements'][0]['text'], 'Encore ailleurs');
    expect(server.server, hasLength(2));
  });

  test('rapprochement : création d\'un autre appareil récupérée, suppression d\'ailleurs appliquée', () async {
    await sync.saveLocal(_creation(_id(1)));
    await sync.push(_id(1));
    server.server[_id(2)] = (
      revision: 3,
      c: _creation(_id(2), text: 'Tablette').copyWith(baseRevision: 3),
      versions: 1,
    );
    await sync.saveLocal(_creation(_id(3), text: 'Hors ligne'));
    server.server.remove(_id(1));

    final list = await sync.refresh();
    expect(list.map((c) => c.id).toSet(), {_id(2), _id(3)});
    final other = list.firstWhere((c) => c.id == _id(2));
    expect((other.state, other.baseRevision, other.lastVersionNo), (SyncState.synced, 3, 1));
    expect(server.server.containsKey(_id(3)), isTrue, reason: 'le brouillon en attente est envoyé');
  });

  test('article supprimé par l\'équipe : création gardée, marquée retirée, plus envoyée', () async {
    await sync.saveLocal(_creation(_id(1)));
    await sync.push(_id(1));
    await sync.saveLocal((await store.read(_id(1)))!.copyWith(document: _doc('Après'), updatedAt: DateTime.now()));
    server.withdrawn.add(_id(1));
    final list = await sync.refresh();
    expect(list.single.withdrawn, isTrue);
    expect(list.single.state, SyncState.synced);
    final saves = server.saves;
    await sync.push(_id(1), newVersion: true);
    expect(server.saves, saves, reason: 'aucun envoi pour un article retiré');
    await sync.delete(_id(1));
    expect(await store.read(_id(1)), isNull);
  });

  test('dupliquer, renommer, supprimer (hors connexion : refusé si déjà sur le serveur)', () async {
    await sync.saveLocal(_creation(_id(1)));
    await sync.push(_id(1));
    final copy = await sync.duplicate(_id(1));
    expect(copy.title, 'T-shirt (copie)');
    expect((await sync.rename(copy.id, '  Pour Awa  ')).title, 'Pour Awa');
    expect(server.server[copy.id]!.c.title, 'Pour Awa');

    server.offline = true;
    expect(() => sync.delete(_id(1)), throwsA(isA<CreationOffline>()));
    await sync.saveLocal(_creation(_id(9)));
    await sync.delete(_id(9));
    expect(await store.read(_id(9)), isNull);
    server.offline = false;
    await sync.delete(_id(1));
    expect(await store.read(_id(1)), isNull);
    expect(server.server.containsKey(_id(1)), isFalse);
  });

  test('sauvegarde automatique : écrite sur le téléphone après la pause, puis envoyée', () async {
    const zone = PersonalizationZone(
      id: _zoneId,
      productId: _p,
      code: 'poitrine',
      name: 'Poitrine',
      face: SupportFace.front,
      widthMm: 280,
      heightMm: 360,
      status: ZoneStatus.active,
    );
    final controller = DesignEditorController(
      productId: _p,
      variantId: _v,
      zones: const [EditorZone(zone: zone)],
    );
    final session = CreationSession(
      sync: sync,
      controller: controller,
      initial: LocalCreation(
        id: _id(1),
        productId: _p,
        variantId: _v,
        title: 'T-shirt',
        document: const {},
        updatedAt: DateTime.now(),
      ),
      debounce: const Duration(milliseconds: 20),
    );
    expect(session.status, SessionStatus.idle);
    controller.addShape(engine.ShapeKind.rectangle);
    expect(session.status, SessionStatus.saving);
    expect(await store.read(_id(1)), isNull, reason: 'pas avant la fin de la pause');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect((await store.read(_id(1)))!.state, SyncState.synced);
    expect(server.server[_id(1)]!.c.document['zones'][0]['elements'], hasLength(1));
    expect(session.status, SessionStatus.synced);

    // Fermeture de l'atelier pendant la pause : rien n'est perdu.
    controller.addShape(engine.ShapeKind.ellipse);
    session.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(server.server[_id(1)]!.c.document['zones'][0]['elements'], hasLength(2));
    controller.dispose();
  });
}
