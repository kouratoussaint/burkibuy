import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../design_system/tokens.g.dart';
import '../data/reviews_repository.dart';
import 'review_widgets.dart';

/// Photos dans les avis (R2, maquettes R2-M) : vignette, visionneuse plein écran, prise de photo.

/// Lien signé d'une photo, gardé tant qu'elle est affichée.
final reviewPhotoUrlProvider = FutureProvider.autoDispose.family<String, String>(
  (ref, path) => ref.watch(reviewsRepositoryProvider).photoUrl(path),
);

/// Prise d'une photo (appareil ou galerie), réduite à 1600 px ; remplaçable dans les tests.
typedef PickedReviewPhoto = ({Uint8List bytes, String extension});
final reviewPhotoPickerProvider = Provider<Future<PickedReviewPhoto?> Function({required bool camera})>(
  (ref) => ({required camera}) async {
    final f = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (f == null) return null;
    return (bytes: await f.readAsBytes(), extension: f.name.split('.').last);
  },
);

/// Vignette d'une photo d'avis (lien signé) ; « Masquée » par-dessus si la boutique l'a masquée.
class ReviewPhotoThumb extends ConsumerWidget {
  const ReviewPhotoThumb({super.key, required this.path, this.size = 64, this.hidden = false, this.onTap, this.label});

  final String path;
  final double size;
  final bool hidden;
  final VoidCallback? onTap;
  final String? label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(reviewPhotoUrlProvider(path)).value;
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox.square(
        dimension: size,
        child: ColoredBox(
          color: MmColors.background,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (url != null)
                Opacity(
                  opacity: hidden ? 0.35 : 1,
                  child: Image.network(
                    url,
                    fit: BoxFit.cover,
                    cacheWidth: (size * 3).round(),
                    errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: MmColors.inkMuted),
                  ),
                ),
              if (hidden)
                const Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.all(4),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: MmColors.ink,
                        borderRadius: BorderRadius.all(Radius.circular(6)),
                      ),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Text(
                          'Masquée',
                          style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (onTap == null) return Semantics(image: true, label: label ?? 'Photo de l’avis', child: image);
    return Semantics(
      button: true,
      label: label ?? 'Voir la photo',
      child: InkWell(borderRadius: BorderRadius.circular(10), onTap: onTap, child: image),
    );
  }
}

/// Une photo et l'avis qu'elle accompagne.
typedef ReviewPhotoEntry = ({ReviewPhoto photo, ReviewItem review});

Future<void> showReviewPhotosViewer(BuildContext context, List<ReviewPhotoEntry> entries, {int initial = 0}) =>
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: MmColors.ink,
        transitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, _, _) => ReviewPhotosViewer(entries: entries, initial: initial),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
      ),
    );

/// Visionneuse des photos d'avis (maquette R2-M-Photos d'un avis) : glisser pour la suivante, pincer ou toucher deux
/// fois pour agrandir ; l'avis de la photo affichée est rappelé dessous.
class ReviewPhotosViewer extends ConsumerStatefulWidget {
  const ReviewPhotosViewer({super.key, required this.entries, this.initial = 0});

  final List<ReviewPhotoEntry> entries;
  final int initial;

  @override
  ConsumerState<ReviewPhotosViewer> createState() => _ReviewPhotosViewerState();
}

class _ReviewPhotosViewerState extends ConsumerState<ReviewPhotosViewer> {
  late int _index = widget.initial.clamp(0, widget.entries.length - 1);
  late final _pages = PageController(initialPage: _index);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  static String _date(DateTime d) {
    final l = d.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)}/${l.year}';
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entries[_index];
    const light = TextStyle(fontSize: 12, color: Color(0xFFD1D5DB));
    return Scaffold(
      backgroundColor: MmColors.ink,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(MmSpace.s3),
              child: Row(
                children: [
                  IconButton.filledTonal(
                    key: const ValueKey('review-viewer-close'),
                    tooltip: 'Fermer',
                    style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.12)),
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      '${_index + 1} / ${widget.entries.length}',
                      key: const ValueKey('review-viewer-count'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pages,
                itemCount: widget.entries.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (_, i) => _ZoomablePhoto(path: widget.entries[i].photo.path),
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.12))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Row(
                    children: [
                      RatingStars(rating: e.review.rating.toDouble(), size: 14),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          e.review.author,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(_date(e.review.createdAt), style: light),
                    ],
                  ),
                  if (e.review.variant != null && e.review.variant!.isNotEmpty)
                    Text('Article acheté : ${e.review.variant}', style: light),
                  if (e.review.comment != null)
                    Text(e.review.comment!, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ZoomablePhoto extends ConsumerStatefulWidget {
  const _ZoomablePhoto({required this.path});

  final String path;

  @override
  ConsumerState<_ZoomablePhoto> createState() => _ZoomablePhotoState();
}

class _ZoomablePhotoState extends ConsumerState<_ZoomablePhoto> {
  final _t = TransformationController();
  TapDownDetails? _tap;

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  void _toggle() {
    final p = _tap?.localPosition ?? Offset.zero;
    _t.value = _t.value.getMaxScaleOnAxis() > 1.05
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(-p.dx * 1.5, -p.dy * 1.5, 0, 1)
            ..scaleByDouble(2.5, 2.5, 1, 1));
  }

  @override
  Widget build(BuildContext context) {
    final url = ref.watch(reviewPhotoUrlProvider(widget.path));
    return GestureDetector(
      onDoubleTapDown: (d) => _tap = d,
      onDoubleTap: _toggle,
      child: InteractiveViewer(
        transformationController: _t,
        minScale: 1,
        maxScale: 5,
        child: Center(
          child: switch (url) {
            AsyncData(:final value) => Image.network(
              value,
              fit: BoxFit.contain,
              semanticLabel: 'Photo du client',
              errorBuilder: (_, _, _) => const Text('Photo indisponible.', style: TextStyle(color: Colors.white)),
            ),
            AsyncError() => const Text('Photo indisponible.', style: TextStyle(color: Colors.white)),
            _ => const CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
          },
        ),
      ),
    );
  }
}
