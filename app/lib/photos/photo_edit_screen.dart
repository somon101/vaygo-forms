import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../data/photo_record.dart';
import '../data/store.dart';
import '../forms/pal.dart';
import 'photo_spec.dart';

/// Выбор снимка (галерея или камера) и экран обрезки. Возвращает готовое фото
/// (файл уже записан, в базу ещё не сохранено) или null, если отменили.
Future<PhotoRecord?> pickAndConvertPhoto(BuildContext context, PhotoKind kind) async {
  while (context.mounted) {
    final source = await _askSource(context);
    if (source == null || !context.mounted) return null;
    XFile? file;
    try {
      file = await ImagePicker().pickImage(source: source, requestFullMetadata: false);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Не удалось открыть галерею или камеру')));
      }
      return null;
    }
    if (file == null || !context.mounted) return null;
    final res = await Navigator.push<Object?>(context,
        MaterialPageRoute(builder: (_) => PhotoEditScreen(kind: kind, file: file!)));
    if (res is PhotoRecord) return res;
    if (res != _again) return null;
  }
  return null;
}

const _again = 'again';

Future<ImageSource?> _askSource(BuildContext context) async {
  // На компьютере камеры нет: сразу выбор файла.
  if (!(Platform.isAndroid || Platform.isIOS)) return ImageSource.gallery;
  return showFloatingWindow<ImageSource>(context, builder: (ctx) {
    final p = FPal.of(ctx);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const FWindowHead(),
        Text('Откуда взять фото?', style: fts(p, size: 20, w: FontWeight.w800)),
        const SizedBox(height: 14),
        FPill('Из галереи',
            icon: Icons.photo_library_outlined, onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
        const SizedBox(height: 8),
        FPill('Камера',
            quiet: true,
            icon: Icons.photo_camera_outlined,
            onTap: () => Navigator.pop(ctx, ImageSource.camera)),
      ]),
    );
  });
}

/// Проверка снимка по требованиям VAYGO и обрезка в рамке 1:1 или 16:9.
class PhotoEditScreen extends StatefulWidget {
  final PhotoKind kind;
  final XFile file;
  const PhotoEditScreen({super.key, required this.kind, required this.file});

  @override
  State<PhotoEditScreen> createState() => _PhotoEditScreenState();
}

class _PhotoEditScreenState extends State<PhotoEditScreen> {
  PhotoSpec get _spec => PhotoSpec.of(widget.kind);
  bool get _logo => widget.kind == PhotoKind.logo;

  // исходник
  ui.Image? _img;
  Uint8List? _rgba;
  int _origW = 0, _origH = 0, _bytes = 0;
  int _edge = 0xFFFFFFFF;
  List<PhotoCheck> _checks = const [];
  String? _error;

  // рамка и положение
  double _fw = 0;
  double _z = 1; // увеличение поверх базового масштаба
  double _ox = 0, _oy = 0; // угол исходника в рамке
  bool _fit = true; // логотип: вписать целиком (иначе обрезать)
  PhotoBg _bg = PhotoBg.original;
  bool _busy = false;
  bool _holding = false; // палец на рамке: страница не прокручивается

  // жест
  double _z0 = 1;
  Offset _o0 = Offset.zero, _f0 = Offset.zero;

  static const _maxSide = 4096; // больше не нужно: результат 1600 px

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _img?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await widget.file.readAsBytes();
      _bytes = data.length;
      final buf = await ui.ImmutableBuffer.fromUint8List(data);
      final desc = await ui.ImageDescriptor.encoded(buf);
      final dw = desc.width, dh = desc.height;
      int? tw, th;
      if (math.max(dw, dh) > _maxSide) {
        if (dw >= dh) {
          tw = _maxSide;
        } else {
          th = _maxSide;
        }
      }
      final codec = await desc.instantiateCodec(targetWidth: tw, targetHeight: th);
      final frame = await codec.getNextFrame();
      final im = frame.image;
      final bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (bd == null) throw StateError('rgba');
      final rgba = bd.buffer.asUint8List();
      // Если фото повёрнуто по EXIF, стороны меняются местами.
      final swapped = (im.width >= im.height) != (dw >= dh) && dw != dh;
      _origW = swapped ? dh : dw;
      _origH = swapped ? dw : dh;
      _edge = edgeColorOf(rgba, im.width, im.height);
      _checks = _spec.check(
          width: _origW, height: _origH, bytes: _bytes, fileName: widget.file.name);
      // Квадратный логотип вписывать незачем.
      _fit = _logo && (im.width / im.height - 1).abs() > 0.01;
      if (!mounted) return;
      setState(() {
        _img = im;
        _rgba = rgba;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Не удалось открыть фото. Попробуйте другое: JPG, PNG или WEBP.');
      }
    }
  }

  // ---------- геометрия ----------

  double get _fh => _fw / _spec.ratio;
  int get _iw => _img!.width;
  int get _ih => _img!.height;
  double get _base => (_fit ? math.min : math.max)(_fw / _iw, _fh / _ih);
  double get _k => _base * _z;

  void _reset() {
    _z = 1;
    _ox = (_fw - _iw * _k) / 2;
    _oy = (_fh - _ih * _k) / 2;
  }

  void _clamp() {
    final w = _iw * _k, h = _ih * _k;
    _ox = _ox.clamp(math.min(0, _fw - w), math.max(0, _fw - w)).toDouble();
    _oy = _oy.clamp(math.min(0, _fh - h), math.max(0, _fh - h)).toDouble();
  }

  void _zoomAt(double z, Offset focal) {
    final nz = z.clamp(1.0, 4.0);
    final r = nz / _z;
    _ox = focal.dx - (focal.dx - _ox) * r;
    _oy = focal.dy - (focal.dy - _oy) * r;
    _z = nz;
    _clamp();
  }

  /// Пикселей исходника на ширину кадра: меньше минимума — будет нечётко.
  bool get _blurry => _fw / _k < _spec.minW - 0.5;

  // ---------- готово ----------

  Future<void> _done() async {
    final img = _img, rgba = _rgba;
    if (img == null || rgba == null || _busy) return;
    setState(() => _busy = true);
    try {
      final r = _spec.outW / _fw;
      final job = ConvertJob(
        rgba: rgba,
        w: img.width,
        h: img.height,
        outW: _spec.outW,
        outH: _spec.outH,
        scale: _k * r,
        offX: _ox * r,
        offY: _oy * r,
        bg: _bg,
        edgeColor: _edge,
        png: _spec.png,
        maxBytes: _spec.maxBytes,
      );
      final out = await convertPhotoInBackground(job);
      final id = newId();
      final path = await FormStore.photoPath(id, widget.kind);
      await File(path).writeAsBytes(out, flush: true);
      if (!mounted) return;
      Navigator.pop(
          context,
          PhotoRecord(
            id: id,
            kind: widget.kind,
            path: path,
            width: _spec.outW,
            height: _spec.outH,
            bytes: out.length,
            createdAt: DateTime.now(),
          ));
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Не удалось подготовить фото')));
      }
    }
  }

  // ---------- экран ----------

  Widget _checkRow(FPal p, PhotoCheck c) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 18,
            height: 18,
            margin: const EdgeInsets.only(top: 1),
            decoration: BoxDecoration(color: c.ok ? p.ok : p.bad, shape: BoxShape.circle),
            child: Icon(c.ok ? Icons.check_rounded : Icons.priority_high_rounded,
                size: 13, color: const Color(0xFF0B0C0E)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(c.text, style: fts(p, size: 13.5, w: FontWeight.w500))),
        ]),
      );

  Widget _seg(FPal p, String text, bool on, VoidCallback onTap) => Expanded(
        child: Material(
          color: on ? p.accent : p.card2,
          shape: StadiumBorder(side: BorderSide(color: on ? p.accent : p.line)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Container(
              height: 44,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(text,
                  textAlign: TextAlign.center,
                  style: fts(p, size: 14, w: on ? FontWeight.w800 : FontWeight.w600,
                      color: on ? p.onAccent : p.ink)),
            ),
          ),
        ),
      );

  Color get _bgPreview => switch (_bg) {
        PhotoBg.white => Colors.white,
        PhotoBg.transparent => Colors.transparent,
        PhotoBg.original => Color(_edge),
      };

  Widget _frame(FPal p) {
    return LayoutBuilder(builder: (ctx, c) {
      final fw = c.maxWidth;
      if (fw != _fw) {
        _fw = fw;
        _reset();
      }
      final showChecker = _logo && (_bg == PhotoBg.transparent || (_edge >> 24) == 0);
      return Listener(
        onPointerDown: (_) => setState(() => _holding = true),
        onPointerUp: (_) => setState(() => _holding = false),
        onPointerCancel: (_) => setState(() => _holding = false),
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) {
            // колёсико над рамкой увеличивает фото, а не прокручивает страницу
            GestureBinding.instance.pointerSignalResolver.register(e, (ev) {
              final s = ev as PointerScrollEvent;
              setState(() => _zoomAt(_z * (s.scrollDelta.dy > 0 ? 0.9 : 1.1), s.localPosition));
            });
          }
        },
        child: GestureDetector(
          onScaleStart: (d) {
            _z0 = _z;
            _o0 = Offset(_ox, _oy);
            _f0 = d.localFocalPoint;
          },
          onScaleUpdate: (d) => setState(() {
            final nz = (_z0 * d.scale).clamp(1.0, 4.0);
            final r = nz / _z0;
            final f = d.localFocalPoint;
            _z = nz;
            _ox = f.dx - (_f0.dx - _o0.dx) * r;
            _oy = f.dy - (_f0.dy - _o0.dy) * r;
            _clamp();
          }),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(_logo ? 18 : 12),
            child: SizedBox(
              width: _fw,
              height: _fh,
              child: Stack(children: [
                Positioned.fill(
                  child: showChecker
                      ? CustomPaint(painter: _Checker())
                      : ColoredBox(color: _logo ? _bgPreview : Colors.black),
                ),
                Positioned(
                  left: _ox,
                  top: _oy,
                  width: _iw * _k,
                  height: _ih * _k,
                  child: RawImage(image: _img, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
                ),
                // сетка третей и рамка
                Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _Grid()))),
              ]),
            ),
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = FPal.of(context);
    final ready = _img != null;
    final desktop = !(Platform.isAndroid || Platform.isIOS);
    return FormsTheme(
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(children: [
                FRoundBtn(Icons.close_rounded, () => Navigator.pop(context)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_spec.name, style: fts(p, size: 20, w: FontWeight.w800)),
                    Text('${_spec.ratioText} · ${_spec.outText} · ${_spec.formatName}',
                        style: fts(p, size: 12.5, w: FontWeight.w500, color: p.mut)),
                  ]),
                ),
              ]),
            ),
            Expanded(
              child: _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(_error!,
                            textAlign: TextAlign.center,
                            style: fts(p, size: 14, w: FontWeight.w500, color: p.mut)),
                      ),
                    )
                  : !ready
                      ? const Center(child: CircularProgressIndicator())
                      : ListView(
                          physics: _holding ? const NeverScrollableScrollPhysics() : null,
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                          children: [
                            FCard(
                              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(
                                    'Исходное фото · $_origW × $_origH · ${sizeText(_bytes)}',
                                    style: fts(p, size: 12.5, w: FontWeight.w600, color: p.mut)),
                                for (final c in _checks) _checkRow(p, c),
                              ]),
                            ),
                            const SizedBox(height: 14),
                            _frame(p),
                            const SizedBox(height: 8),
                            Text(
                                desktop
                                    ? 'Перетащите фото мышью, увеличьте колёсиком'
                                    : 'Двигайте и увеличивайте фото пальцами',
                                textAlign: TextAlign.center,
                                style: fts(p, size: 12.5, w: FontWeight.w500, color: p.mut)),
                            Row(children: [
                              Icon(Icons.zoom_out_rounded, size: 20, color: p.mut),
                              Expanded(
                                child: Slider(
                                  value: _z,
                                  min: 1,
                                  max: 4,
                                  label: 'Увеличение',
                                  onChanged: (v) =>
                                      setState(() => _zoomAt(v, Offset(_fw / 2, _fh / 2))),
                                ),
                              ),
                              Icon(Icons.zoom_in_rounded, size: 20, color: p.mut),
                            ]),
                            if (_logo) ...[
                              Text('Как сделать квадрат',
                                  style: fts(p, size: 13, w: FontWeight.w600, color: p.mut)),
                              const SizedBox(height: 8),
                              Row(children: [
                                _seg(p, 'Вписать целиком', _fit, () => setState(() {
                                      _fit = true;
                                      _reset();
                                    })),
                                const SizedBox(width: 8),
                                _seg(p, 'Обрезать', !_fit, () => setState(() {
                                      _fit = false;
                                      _reset();
                                    })),
                              ]),
                              const SizedBox(height: 12),
                              Text('Фон по краям',
                                  style: fts(p, size: 13, w: FontWeight.w600, color: p.mut)),
                              const SizedBox(height: 8),
                              Row(children: [
                                _seg(p, 'Оригинал', _bg == PhotoBg.original,
                                    () => setState(() => _bg = PhotoBg.original)),
                                const SizedBox(width: 8),
                                _seg(p, 'Прозрачный', _bg == PhotoBg.transparent,
                                    () => setState(() => _bg = PhotoBg.transparent)),
                                const SizedBox(width: 8),
                                _seg(p, 'Белый', _bg == PhotoBg.white,
                                    () => setState(() => _bg = PhotoBg.white)),
                              ]),
                              const SizedBox(height: 8),
                              Text(
                                  '«Оригинал» — фон логотипа не удаляем и не перекрашиваем: '
                                  'поля квадрата заливаются цветом его краёв.',
                                  style: fts(p, size: 12, w: FontWeight.w500, color: p.mut)),
                            ],
                            const SizedBox(height: 14),
                            FCard(
                              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('Получится',
                                    style: fts(p, size: 12.5, w: FontWeight.w600, color: p.mut)),
                                const SizedBox(height: 4),
                                Row(children: [
                                  Icon(_blurry ? Icons.warning_amber_rounded : Icons.check_rounded,
                                      size: 18, color: _blurry ? p.run : p.ok),
                                  const SizedBox(width: 6),
                                  Text('${_spec.outText} · ${_spec.formatName} · до ${_spec.maxText}',
                                      style: fts(p, size: 15, w: FontWeight.w800)),
                                ]),
                                if (_blurry)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                        'Мало пикселей (нужно от ${_spec.minText}): фото будет нечётким. '
                                        'Уменьшите увеличение или найдите оригинал.',
                                        style: fts(p, size: 12, w: FontWeight.w500, color: p.run)),
                                  ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(_spec.hint,
                                      style: fts(p, size: 12, w: FontWeight.w500, color: p.mut)),
                                ),
                              ]),
                            ),
                          ],
                        ),
            ),
          ]),
        ),
        bottomNavigationBar: Container(
          color: p.bg,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 16),
            child: Row(children: [
              Expanded(
                child: FPill('Другое фото', quiet: true, onTap: () => Navigator.pop(context, _again)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FPill('Готово', busy: _busy, onTap: ready ? _done : null),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Шахматка: так показывается прозрачный фон.
class _Checker extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const s = 10.0;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final grey = Paint()..color = const Color(0xFFE3E3E7);
    for (var y = 0.0; y < size.height; y += s) {
      for (var x = ((y / s).floor().isOdd ? s : 0.0); x < size.width; x += 2 * s) {
        canvas.drawRect(Rect.fromLTWH(x, y, s, s), grey);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Сетка третей и белая рамка поверх кадра.
class _Grid extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final thin = Paint()
      ..color = const Color(0x59FFFFFF)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = size.width * i / 3, y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), thin);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), thin);
    }
    canvas.drawRect(
        (Offset.zero & size).deflate(1),
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
