import 'dart:async';
import 'dart:typed_data';

import 'package:burkibuy/features/orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import 'package:burkibuy/features/places/place.dart';
import 'package:burkibuy/features/places/place_widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

class _Recorder implements VoiceRecorder {
  _Recorder({this.allowed = true});
  final bool allowed;
  @override
  Future<bool> start() async => allowed;
  @override
  Future<Uint8List?> stop() async => Uint8List.fromList([1, 2, 3]);
  @override
  Future<void> dispose() async {}
}

class _Player implements VoicePlayer {
  final _end = StreamController<void>.broadcast();
  int played = 0;
  @override
  Stream<void> get onEnd => _end.stream;
  @override
  Future<void> play({String? url, Uint8List? bytes}) async => played++;
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() => _end.close();
}

class _Form extends StatefulWidget {
  const _Form(this.onValue);
  final ValueChanged<Place> onValue;
  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  Place _v = const Place();
  @override
  Widget build(BuildContext context) => PlaceFields(
    value: _v,
    city: 'Bobo-Dioulasso',
    onChanged: (p) {
      widget.onValue(p);
      setState(() => _v = p);
    },
  );
}

void main() {
  Place last = const Place();
  final player = _Player();
  final opened = <Uri>[];

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    PlaceOptions options = (position: true, voice: true),
    bool mic = true,
    Future<LatLng> Function()? locate,
  }) async {
    last = const Place();
    opened.clear();
    tester.view
      ..physicalSize = const Size(390, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          placeOptionsProvider.overrideWith((ref) async => options),
          mapTilesProvider.overrideWithValue(() => null),
          locatorProvider.overrideWithValue(locate ?? () async => const LatLng(12.37, -1.52)),
          voiceRecorderProvider.overrideWithValue(() => _Recorder(allowed: mic)),
          voicePlayerProvider.overrideWithValue(() => player),
          externalLinkLauncherProvider.overrideWithValue((u) async {
            opened.add(u);
            return true;
          }),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(padding: const EdgeInsets.all(12), child: child),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('position : bouton, puis retrait', (tester) async {
    await pump(tester, _Form((p) => last = p));
    expect(find.text('Placer sur la carte'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('place-me')));
    await tester.pumpAndSettle();
    expect(last.at, const LatLng(12.37, -1.52));
    await tester.tap(find.byKey(const ValueKey('place-remove')));
    await tester.pumpAndSettle();
    expect(last.at, isNull);
  });

  testWidgets('position refusée : message clair, la carte reste possible', (tester) async {
    await pump(
      tester,
      _Form((p) => last = p),
      locate: () async => throw const PlaceFailure('Position refusée. Placez le repère sur la carte.'),
    );
    await tester.tap(find.byKey(const ValueKey('place-me')));
    await tester.pump();
    expect(find.text('Position refusée. Placez le repère sur la carte.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('place-map')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('C’est ici'));
    await tester.pumpAndSettle();
    expect(last.at!.latitude, closeTo(11.1771, .001), reason: 'carte ouverte sur la ville saisie');
  });

  testWidgets('voix : arrêt tout seul à 30 secondes, écoute, suppression', (tester) async {
    await pump(tester, _Form((p) => last = p));
    await tester.tap(find.byKey(const ValueKey('voice-record')));
    await tester.pump();
    expect(find.textContaining('Parlez…'), findsOneWidget);
    for (var i = 0; i < 31; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    expect(last.voiceSeconds, 30);
    expect(last.voiceBytes, isNotNull);
    await tester.tap(find.byKey(const ValueKey('voice-play')));
    await tester.pump();
    expect(player.played, 1);
    await tester.tap(find.byKey(const ValueKey('voice-delete')));
    await tester.pumpAndSettle();
    expect(last.hasVoice, isFalse);
  });

  testWidgets('micro refusé et réglages coupés', (tester) async {
    await pump(tester, _Form((p) => last = p), mic: false);
    await tester.tap(find.byKey(const ValueKey('voice-record')));
    await tester.pump();
    expect(find.textContaining('Micro refusé'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await pump(tester, _Form((p) => last = p), options: (position: false, voice: false));
    await tester.pumpAndSettle();
  });

  testWidgets('réglages coupés : rien n’est demandé', (tester) async {
    await pump(tester, _Form((p) => last = p), options: (position: false, voice: false));
    expect(find.byKey(const ValueKey('place-me')), findsNothing);
    expect(find.byKey(const ValueKey('voice-record')), findsNothing);
  });

  testWidgets('chez le livreur : itinéraire ; rien sans position ni voix', (tester) async {
    await pump(tester, const PlaceCard(address: {'lat': 12.5, 'lng': -1.5, 'voice': 'u/1.m4a', 'voice_seconds': 12}));
    expect(find.text('0:12'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('place-directions')));
    expect(opened.single.queryParameters['destination'], '12.5,-1.5');
    await pump(tester, const PlaceCard(address: {'city': 'Ouagadougou'}));
    expect(find.byKey(const ValueKey('place-directions')), findsNothing);
  });
}
