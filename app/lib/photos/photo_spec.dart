import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Тип фото для карточки партнёра и требования платформы VAYGO к нему.
enum PhotoKind { logo, main }

class PhotoSpec {
  final PhotoKind kind;
  final String name; // «Логотип», «Главное фото»
  final String ratioText; // «1 : 1»
  final int outW, outH; // рекомендуемый размер, в нём сохраняем
  final int minW, minH; // меньше — фото будет нечётким
  final int maxBytes;
  final bool png; // логотип в PNG (прозрачность), фото в JPG
  final String hint; // подсказка под рамкой

  const PhotoSpec._(this.kind, this.name, this.ratioText, this.outW, this.outH,
      this.minW, this.minH, this.maxBytes, this.png, this.hint);

  static const logo = PhotoSpec._(PhotoKind.logo, 'Логотип', '1 : 1', 800, 800,
      512, 512, 5 * 1024 * 1024, true, 'Квадратный, прозрачный фон допускается');
  static const main = PhotoSpec._(PhotoKind.main, 'Главное фото', '16 : 9',
      1600, 900, 1200, 675, 8 * 1024 * 1024, false,
      'Вход или общий вид заведения: это житель видит первым');

  static PhotoSpec of(PhotoKind k) => k == PhotoKind.logo ? logo : main;

  double get ratio => outW / outH;
  String get ext => png ? 'png' : 'jpg';
  String get formatName => png ? 'PNG' : 'JPG';
  String get outText => '$outW × $outH';
  String get minText => '$minW × $minH';
  String get maxText => '${maxBytes ~/ (1024 * 1024)} МБ';

  /// Форматы, которые принимает платформа.
  static const accepted = ['png', 'jpg', 'jpeg', 'webp'];

  /// Проверка исходного файла: список замечаний (ok — подходит).
  List<PhotoCheck> check(
      {required int width, required int height, required int bytes, required String fileName}) {
    final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : '';
    final r = width / height;
    final out = <PhotoCheck>[];
    out.add(accepted.contains(ext)
        ? PhotoCheck(true, 'Формат ${ext.toUpperCase()} подходит')
        : PhotoCheck(false,
            'Формат ${ext.isEmpty ? 'неизвестен' : ext.toUpperCase()}: сохраним в $formatName'));
    out.add((r - ratio).abs() / ratio < 0.01
        ? PhotoCheck(true, 'Пропорции $ratioText')
        : PhotoCheck(false, 'Пропорции ${ratioLabel(width, height)}, нужно $ratioText'));
    // Логотип вписывается в квадрат целиком: важна длинная сторона.
    // Фото обрезается до 16:9: важна ширина кадра, который из него выйдет.
    final usable = kind == PhotoKind.logo
        ? math.max(width, height)
        : math.min(width.toDouble(), height * ratio).floor();
    out.add(usable >= minW
        ? PhotoCheck(true, 'Размер достаточный (нужно от $minText)')
        : PhotoCheck(false, 'Мало пикселей (нужно от $minText): фото будет нечётким, лучше найти оригинал'));
    out.add(bytes <= maxBytes
        ? PhotoCheck(true, 'Вес ${sizeText(bytes)} — в пределах $maxText')
        : PhotoCheck(false, '${sizeText(bytes)} — больше $maxText'));
    return out;
  }
}

class PhotoCheck {
  final bool ok;
  final String text;
  const PhotoCheck(this.ok, this.text);
}

/// «4 : 3», «16 : 9», иначе «1,33 : 1».
String ratioLabel(int w, int h) {
  const known = {
    '1 : 1': 1.0, '4 : 3': 4 / 3, '3 : 4': 3 / 4, '16 : 9': 16 / 9,
    '9 : 16': 9 / 16, '3 : 2': 1.5, '2 : 3': 2 / 3, '5 : 2': 2.5,
  };
  final r = w / h;
  for (final e in known.entries) {
    if ((r - e.value).abs() / e.value < 0.02) return e.key;
  }
  return '${r.toStringAsFixed(2).replaceAll('.', ',')} : 1';
}

/// «620 КБ», «11,4 МБ».
String sizeText(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} КБ';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} МБ';
}

/// Чем заполнить поля квадрата, если логотип вписан целиком.
enum PhotoBg { original, transparent, white }

/// Задание на конвертацию: исходник (RGBA) и где он лежит в готовом кадре.
class ConvertJob {
  final Uint8List rgba;
  final int w, h; // размер исходника
  final int outW, outH;
  final double scale; // пикселей результата на пиксель исходника
  final double offX, offY; // левый верхний угол исходника в кадре результата
  final PhotoBg bg;
  final int edgeColor; // 0xAARRGGBB: цвет краёв логотипа для «Оригинал»
  final bool png;
  final int maxBytes;

  const ConvertJob({
    required this.rgba,
    required this.w,
    required this.h,
    required this.outW,
    required this.outH,
    required this.scale,
    required this.offX,
    required this.offY,
    required this.bg,
    required this.edgeColor,
    required this.png,
    required this.maxBytes,
  });
}

/// Средний цвет по краю изображения (RGBA): им заливаются поля «как в оригинале».
int edgeColorOf(Uint8List rgba, int w, int h) {
  var r = 0, g = 0, b = 0, n = 0;
  void add(int x, int y) {
    final i = (y * w + x) * 4;
    if (rgba[i + 3] < 128) return; // прозрачные края не считаем
    r += rgba[i];
    g += rgba[i + 1];
    b += rgba[i + 2];
    n++;
  }

  for (var x = 0; x < w; x++) {
    add(x, 0);
    add(x, h - 1);
  }
  for (var y = 1; y < h - 1; y++) {
    add(0, y);
    add(w - 1, y);
  }
  if (n == 0) return 0x00FFFFFF; // края прозрачные: поля тоже прозрачные
  return 0xFF000000 | ((r ~/ n) << 16) | ((g ~/ n) << 8) | (b ~/ n);
}

/// Готовит файл по требованиям: обрезает/вписывает, уменьшает и кодирует.
/// Чистый Dart: запускается в отдельном потоке (Isolate.run).
Uint8List convertPhoto(ConvertJob j) {
  final src = img.Image.fromBytes(
      width: j.w, height: j.h, bytes: j.rgba.buffer, numChannels: 4, order: img.ChannelOrder.rgba);
  final out = img.Image(width: j.outW, height: j.outH, numChannels: 4);
  final c = j.png
      ? switch (j.bg) {
          PhotoBg.transparent => img.ColorRgba8(0, 0, 0, 0),
          PhotoBg.white => img.ColorRgba8(255, 255, 255, 255),
          PhotoBg.original => img.ColorRgba8((j.edgeColor >> 16) & 255,
              (j.edgeColor >> 8) & 255, j.edgeColor & 255, (j.edgeColor >> 24) & 255),
        }
      : img.ColorRgba8(255, 255, 255, 255); // JPG без прозрачности
  img.fill(out, color: c);

  // Часть исходника, которая попадает в кадр.
  final x0 = math.max(0, (-j.offX / j.scale).floor());
  final y0 = math.max(0, (-j.offY / j.scale).floor());
  final x1 = math.min(j.w, ((j.outW - j.offX) / j.scale).ceil());
  final y1 = math.min(j.h, ((j.outH - j.offY) / j.scale).ceil());
  if (x1 > x0 && y1 > y0) {
    final part = img.copyCrop(src, x: x0, y: y0, width: x1 - x0, height: y1 - y0);
    final dw = math.max(1, (part.width * j.scale).round());
    final dh = math.max(1, (part.height * j.scale).round());
    final sized = img.copyResize(part,
        width: dw,
        height: dh,
        interpolation: j.scale < 1 ? img.Interpolation.average : img.Interpolation.cubic);
    img.compositeImage(out, sized,
        dstX: (j.offX + x0 * j.scale).round(),
        dstY: (j.offY + y0 * j.scale).round(),
        // прозрачный фон: пиксели логотипа как есть, без смешивания
        blend: j.png && j.bg == PhotoBg.transparent ? img.BlendMode.direct : img.BlendMode.alpha);
  }

  if (j.png) return img.encodePng(out, level: 6);
  var q = 90;
  var bytes = img.encodeJpg(out, quality: q);
  while (bytes.length > j.maxBytes && q > 40) {
    q -= 10;
    bytes = img.encodeJpg(out, quality: q);
  }
  return bytes;
}

/// Конвертация в отдельном потоке, чтобы экран не замирал. Функция верхнего
/// уровня: замыкание захватывает только задание, а не экран.
Future<Uint8List> convertPhotoInBackground(ConvertJob job) =>
    Isolate.run(() => convertPhoto(job));
