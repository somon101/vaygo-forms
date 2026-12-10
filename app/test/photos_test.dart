import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vaygo_forms/photos/photo_spec.dart';

/// Исходник: заливка цветом, по краю рамка другого цвета.
img.Image _src(int w, int h, {img.Color? edge}) {
  final m = img.Image(width: w, height: h, numChannels: 4);
  img.fill(m, color: img.ColorRgba8(200, 30, 30, 255));
  if (edge != null) {
    for (var x = 0; x < w; x++) {
      m.setPixel(x, 0, edge);
      m.setPixel(x, h - 1, edge);
    }
    for (var y = 0; y < h; y++) {
      m.setPixel(0, y, edge);
      m.setPixel(w - 1, y, edge);
    }
  }
  return m;
}

ConvertJob _job(img.Image s, PhotoSpec spec,
    {required double scale, double offX = 0, double offY = 0, PhotoBg bg = PhotoBg.original}) {
  final rgba = s.getBytes(order: img.ChannelOrder.rgba);
  return ConvertJob(
    rgba: rgba,
    w: s.width,
    h: s.height,
    outW: spec.outW,
    outH: spec.outH,
    scale: scale,
    offX: offX,
    offY: offY,
    bg: bg,
    edgeColor: edgeColorOf(rgba, s.width, s.height),
    png: spec.png,
    maxBytes: spec.maxBytes,
  );
}

void main() {
  test('проверка: 4000×3000 JPG 11 МБ для главного фото', () {
    final c = PhotoSpec.main
        .check(width: 4000, height: 3000, bytes: 11 * 1024 * 1024, fileName: 'IMG_1.JPG');
    expect(c[0].ok, isTrue); // формат
    expect(c[1].ok, isFalse); // 4:3 вместо 16:9
    expect(c[1].text, contains('4 : 3'));
    expect(c[2].ok, isTrue); // размер достаточный
    expect(c[3].ok, isFalse); // больше 8 МБ
  });

  test('проверка: маленький HEIC-логотип', () {
    final c = PhotoSpec.logo.check(width: 300, height: 300, bytes: 50000, fileName: 'a.heic');
    expect(c[0].ok, isFalse);
    expect(c[1].ok, isTrue);
    expect(c[2].ok, isFalse);
  });

  test('главное фото: 4:3 обрезается до 1600×900 JPG', () {
    final s = _src(400, 300);
    // cover: масштаб по ширине, по центру по высоте
    const scale = 1600 / 400;
    final out = img.decodeJpg(convertPhoto(_job(s, PhotoSpec.main,
        scale: scale, offY: (900 - 300 * scale) / 2)))!;
    expect(out.width, 1600);
    expect(out.height, 900);
    final px = out.getPixel(800, 450);
    expect(px.r, greaterThan(150));
  });

  test('логотип 5:2 вписан целиком: поля цветом краёв («Оригинал»)', () {
    final s = _src(500, 200, edge: img.ColorRgba8(240, 230, 210, 255));
    const scale = 800 / 500;
    final job = _job(s, PhotoSpec.logo, scale: scale, offY: (800 - 200 * scale) / 2);
    final out = img.decodePng(convertPhoto(job))!;
    expect(out.width, 800);
    expect(out.height, 800);
    final corner = out.getPixel(5, 5);
    expect([corner.r, corner.g, corner.b, corner.a], [240, 230, 210, 255]);
  });

  test('логотип с прозрачными полями и белыми', () {
    final s = _src(500, 200);
    const scale = 800 / 500;
    final t = img.decodePng(convertPhoto(
        _job(s, PhotoSpec.logo, scale: scale, offY: 240, bg: PhotoBg.transparent)))!;
    expect(t.getPixel(5, 5).a, 0);
    expect(t.getPixel(400, 400).a, 255);
    final w = img.decodePng(convertPhoto(
        _job(s, PhotoSpec.logo, scale: scale, offY: 240, bg: PhotoBg.white)))!;
    final c = w.getPixel(5, 5);
    expect([c.r, c.g, c.b], [255, 255, 255]);
  });

  test('подписи размеров и пропорций', () {
    expect(sizeText(620 * 1024), '620 КБ');
    expect(sizeText((11.4 * 1024 * 1024).round()), '11,4 МБ');
    expect(ratioLabel(1200, 480), '5 : 2');
    expect(ratioLabel(1920, 1080), '16 : 9');
  });
}
