import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../design_system/components/mm_banner.dart';
import '../../design_system/components/mm_toast.dart';
import '../../design_system/components/mm_v2.dart' show mmErrorMessage;
import '../../design_system/tokens.g.dart';
import '../orders/presentation/order_detail_page.dart' show externalLinkLauncherProvider;
import '../shops/presentation/options/option_parts.dart' show BottomAction;
import 'place.dart';

/// Fond de carte OpenStreetMap ; null dans les tests (aucun appel au réseau).
final mapTilesProvider = Provider<Widget? Function()>(
  (ref) =>
      () => TileLayer(
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        userAgentPackageName: 'com.fasosoft.burkibuy',
        maxNativeZoom: 19,
      ),
);

const _pin = Icon(
  Icons.location_on,
  size: 46,
  color: MmColors.primary,
  shadows: [Shadow(blurRadius: 6, color: Colors.white)],
);

const _credit = Align(
  alignment: Alignment.bottomRight,
  child: ColoredBox(
    color: Color(0xCCFFFFFF),
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      child: Text('© OpenStreetMap', style: TextStyle(fontSize: 10.5, color: MmColors.inkMuted)),
    ),
  ),
);

/// Petite carte figée : elle ne gêne pas le défilement de la page.
class PlaceMap extends ConsumerWidget {
  const PlaceMap({super.key, required this.center, this.pinned = true, this.height = 180, this.onTap, this.hint});

  final LatLng center;
  final bool pinned;
  final double height;
  final VoidCallback? onTap;
  final String? hint;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: FlutterMap(
              key: ValueKey(center),
              options: MapOptions(
                initialCenter: center,
                initialZoom: pinned ? 17 : 12,
                backgroundColor: const Color(0xFFE8EDE6),
                interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
              ),
              children: [?ref.watch(mapTilesProvider)()],
            ),
          ),
          if (pinned)
            const Center(
              child: Padding(padding: EdgeInsets.only(bottom: 42), child: _pin),
            ),
          _credit,
          if (hint case final h?)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(12)),
                child: Text(h, style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          if (onTap != null)
            Material(
              type: MaterialType.transparency,
              child: InkWell(key: const ValueKey('place-map'), onTap: onTap),
            ),
        ],
      ),
    ),
  );
}

/// Carte plein écran : on la déplace sous le repère, puis on valide.
class PlacePickerPage extends ConsumerStatefulWidget {
  const PlacePickerPage({super.key, required this.start, required this.zoom});

  final LatLng start;
  final double zoom;

  @override
  ConsumerState<PlacePickerPage> createState() => _PlacePickerPageState();
}

class _PlacePickerPageState extends ConsumerState<PlacePickerPage> {
  final _map = MapController();
  late LatLng _at = widget.start;
  bool _locating = false;

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    try {
      final p = await ref.read(locatorProvider)();
      if (!mounted) return;
      _map.move(p, 18);
      _at = p;
    } catch (e) {
      if (mounted) MmToast.show(context, _message(e), kind: MmBannerKind.warning);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Votre porte')),
    bottomNavigationBar: BottomAction(
      label: 'C’est ici',
      icon: Icons.check,
      onPressed: () => Navigator.pop(context, _at),
    ),
    floatingActionButton: FloatingActionButton(
      tooltip: 'Ma position',
      backgroundColor: MmColors.tile,
      foregroundColor: MmColors.primary,
      onPressed: _locating ? null : _locate,
      child: _locating
          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
          : const Icon(Icons.my_location),
    ),
    body: Stack(
      fit: StackFit.expand,
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: widget.start,
            initialZoom: widget.zoom,
            minZoom: 6,
            maxZoom: 19,
            backgroundColor: const Color(0xFFE8EDE6),
            interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
            onPositionChanged: (c, _) => _at = c.center,
          ),
          children: [?ref.watch(mapTilesProvider)()],
        ),
        const IgnorePointer(
          child: Center(
            child: Padding(padding: EdgeInsets.only(bottom: 42), child: _pin),
          ),
        ),
        _credit,
        Align(
          alignment: Alignment.topCenter,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: MmColors.tile, borderRadius: BorderRadius.circular(12)),
            child: const Text('Déplacez la carte pour mettre le repère sur votre porte.', textAlign: TextAlign.center),
          ),
        ),
      ],
    ),
  );
}

String _message(Object e) => e is PlaceFailure ? e.message : mmErrorMessage(e, 'Position introuvable. Réessayez.');

final _outlined = OutlinedButton.styleFrom(
  foregroundColor: MmColors.ink,
  minimumSize: const Size.fromHeight(46),
  side: const BorderSide(color: MmColors.primary, width: 1.5),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
);

/// « Où êtes-vous ? » et « Expliquez le chemin » (maquette GP-1).
class PlaceFields extends ConsumerStatefulWidget {
  const PlaceFields({super.key, required this.value, required this.onChanged, this.city});

  final Place value;
  final ValueChanged<Place> onChanged;

  /// Ville déjà saisie : la carte s'ouvre dessus.
  final String? city;

  @override
  ConsumerState<PlaceFields> createState() => _PlaceFieldsState();
}

class _PlaceFieldsState extends ConsumerState<PlaceFields> {
  VoiceRecorder? _rec;
  Timer? _timer;
  int _seconds = 0;
  bool _locating = false;

  bool get _recording => _rec != null;

  @override
  void dispose() {
    _timer?.cancel();
    _rec?.dispose();
    super.dispose();
  }

  void _warn(String m) => MmToast.show(context, m, kind: MmBannerKind.warning);

  Future<void> _pick() async {
    final at = widget.value.at;
    final p = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) => PlacePickerPage(start: at ?? cityCenter(widget.city), zoom: at == null ? 13 : 17),
      ),
    );
    if (p != null && mounted) widget.onChanged(widget.value.withPosition(p));
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    try {
      final p = await ref.read(locatorProvider)();
      if (mounted) widget.onChanged(widget.value.withPosition(p));
    } catch (e) {
      if (mounted) _warn(_message(e));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _record() async {
    final rec = ref.read(voiceRecorderProvider)();
    try {
      if (!await rec.start()) {
        await rec.dispose();
        if (mounted) _warn('Micro refusé. Autorisez-le dans les réglages du téléphone.');
        return;
      }
    } catch (_) {
      await rec.dispose();
      if (mounted) _warn('Enregistrement impossible sur ce téléphone.');
      return;
    }
    if (!mounted) return rec.dispose();
    setState(() {
      _rec = rec;
      _seconds = 0;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _seconds++);
      if (_seconds >= VoiceRecorder.maxSeconds) _stop();
    });
  }

  Future<void> _stop() async {
    final rec = _rec;
    if (rec == null) return;
    _timer?.cancel();
    final seconds = _seconds;
    setState(() => _rec = null);
    final bytes = await rec.stop();
    await rec.dispose();
    if (!mounted) return;
    if (bytes == null || seconds < 1) return _warn('Enregistrement trop court. Parlez au moins une seconde.');
    widget.onChanged(widget.value.withVoice(bytes: bytes, seconds: seconds));
  }

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(placeOptionsProvider).value;
    if (options == null || (!options.position && !options.voice)) return const SizedBox.shrink();
    final v = widget.value;
    const muted = TextStyle(color: MmColors.inkMuted, height: 1.35);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (options.position) ...[
          const _Title('Où êtes-vous ?'),
          PlaceMap(
            center: v.at ?? cityCenter(widget.city),
            pinned: v.at != null,
            hint: v.at == null ? 'Placer sur la carte' : null,
            onTap: _pick,
          ),
          OutlinedButton.icon(
            key: const ValueKey('place-me'),
            style: _outlined,
            onPressed: _locating ? null : _locate,
            icon: const Icon(Icons.my_location, size: 20),
            label: Text(_locating ? 'Recherche…' : 'Utiliser ma position'),
          ),
          if (v.at != null)
            TextButton(
              key: const ValueKey('place-remove'),
              onPressed: () => widget.onChanged(v.withPosition(null)),
              child: const Text('Retirer la position'),
            ),
        ],
        if (options.voice) ...[
          if (options.position) const SizedBox(height: 4),
          const _Title('Expliquez le chemin'),
          const Text('Votre voix, 30 secondes au plus. Le livreur l’écoute avant de venir.', style: muted),
          if (_recording)
            Container(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              decoration: BoxDecoration(color: const Color(0xFFFEE2E2), borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  const Icon(Icons.mic, color: Color(0xFFB91C1C)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Parlez… ${_clock(_seconds)} sur ${_clock(VoiceRecorder.maxSeconds)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  FilledButton(
                    key: const ValueKey('voice-stop'),
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C)),
                    onPressed: _stop,
                    child: const Text('Arrêter'),
                  ),
                ],
              ),
            )
          else ...[
            if (v.hasVoice) VoiceNote(place: v, onDelete: () => widget.onChanged(v.withVoice())),
            OutlinedButton.icon(
              key: const ValueKey('voice-record'),
              style: _outlined,
              onPressed: _record,
              icon: const Icon(Icons.mic_none, size: 20),
              label: Text(v.hasVoice ? 'Enregistrer de nouveau' : 'Enregistrer ma voix'),
            ),
          ],
        ],
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
      ),
      const Text('Facultatif', style: TextStyle(fontSize: 12.5, color: MmColors.inkMuted)),
    ],
  );
}

String _clock(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

/// Repère vocal : écouter, et le supprimer si c'est le sien.
class VoiceNote extends ConsumerStatefulWidget {
  const VoiceNote({super.key, required this.place, this.onDelete});

  final Place place;
  final VoidCallback? onDelete;

  @override
  ConsumerState<VoiceNote> createState() => _VoiceNoteState();
}

class _VoiceNoteState extends ConsumerState<VoiceNote> {
  VoicePlayer? _player;
  StreamSubscription<void>? _end;
  bool _playing = false;

  @override
  void didUpdateWidget(VoiceNote old) {
    super.didUpdateWidget(old);
    if (_playing &&
        (old.place.voicePath != widget.place.voicePath || old.place.voiceBytes != widget.place.voiceBytes)) {
      _player?.stop();
      _playing = false;
    }
  }

  @override
  void dispose() {
    _end?.cancel();
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player?.stop();
      if (mounted) setState(() => _playing = false);
      return;
    }
    final player = _player ??= ref.read(voicePlayerProvider)();
    _end ??= player.onEnd.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
    setState(() => _playing = true);
    try {
      final bytes = widget.place.voiceBytes;
      await player.play(
        bytes: bytes,
        url: bytes == null ? await ref.read(voiceStoreProvider).url(widget.place.voicePath!) : null,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _playing = false);
      MmToast.show(context, 'Repère vocal illisible. Vérifiez votre connexion.', kind: MmBannerKind.warning);
    }
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
    decoration: BoxDecoration(color: MmColors.iconTint, borderRadius: BorderRadius.circular(14)),
    child: Row(
      children: [
        IconButton.filled(
          key: const ValueKey('voice-play'),
          tooltip: _playing ? 'Arrêter' : 'Écouter le repère',
          style: IconButton.styleFrom(backgroundColor: MmColors.primary, foregroundColor: Colors.white),
          onPressed: _toggle,
          icon: Icon(_playing ? Icons.stop_rounded : Icons.play_arrow_rounded),
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: SizedBox(height: 26, child: CustomPaint(painter: _WavePainter())),
        ),
        const SizedBox(width: 10),
        Text(_clock(widget.place.voiceSeconds ?? 0), style: const TextStyle(fontWeight: FontWeight.w600)),
        if (widget.onDelete != null)
          IconButton(
            key: const ValueKey('voice-delete'),
            tooltip: 'Supprimer',
            onPressed: widget.onDelete,
            icon: const Icon(Icons.delete_outline, color: Color(0xFFB91C1C)),
          )
        else
          const SizedBox(width: 8),
      ],
    ),
  );
}

class _WavePainter extends CustomPainter {
  const _WavePainter();

  static const _bars = [3, 6, 10, 5, 8, 12, 7, 4, 9, 11, 6, 3, 7, 10, 12, 8, 5, 9, 6, 4];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = MmColors.primary;
    for (var x = 0.0, i = 0; x < size.width - 4; x += 6.5, i++) {
      final h = _bars[i % _bars.length].toDouble();
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height / 2 - h, 3.5, 2 * h), const Radius.circular(2)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => false;
}

/// Chez celui qui livre (maquette GP-2) : carte, écoute du repère, itinéraire. Rien si le client n'a rien mis.
class PlaceCard extends ConsumerWidget {
  const PlaceCard({super.key, required this.address, this.map = true});

  final Map<String, dynamic>? address;

  /// Sans la carte dans une liste.
  final bool map;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Place.fromJson(address);
    if (p.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (map && p.at != null) PlaceMap(center: p.at!),
        if (p.hasVoice) VoiceNote(place: p),
        if (p.at case final at?)
          FilledButton.icon(
            key: const ValueKey('place-directions'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            onPressed: () async {
              final ok = await ref.read(externalLinkLauncherProvider)(directionsTo(at));
              if (!ok && context.mounted) {
                MmToast.show(context, 'Aucune application de cartes trouvée.', kind: MmBannerKind.warning);
              }
            },
            icon: const Icon(Icons.route_outlined, size: 20),
            label: const Text('Itinéraire'),
          ),
      ],
    );
  }
}
