import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:burkibuy/features/shops/presentation/banner_crop_page.dart';

void main() {
  test('le cadre reste trois fois plus large que haut, dans l’image', () {
    for (final (w, h) in [(1600.0, 1000.0), (4000.0, 500.0), (900.0, 1600.0)]) {
      for (final zoom in [1.0, 2.5]) {
        for (final c in const [Offset(.5, .5), Offset(-1, 2), Offset(1, 0)]) {
          final r = bannerCrop(w, h, zoom, c);
          expect(r.width * w / (r.height * h), closeTo(3, .001));
          expect(r.left >= 0 && r.top >= 0 && r.right <= 1.0001 && r.bottom <= 1.0001, isTrue);
        }
      }
    }
  });

  test('image envoyée : 1200 × 400, transparence sur fond blanc', () {
    final src = img.Image(width: 2400, height: 1600, numChannels: 4)..clear(img.ColorRgba8(0, 0, 0, 0));
    final out = img.decodeJpg(cropBanner((img.encodePng(src), 0, .25, 1, .5)))!;
    expect((out.width, out.height), (1200, 400));
    expect(out.getPixel(10, 10).r, greaterThan(250));
  });
}
