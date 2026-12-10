import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/form_record.dart';
import '../data/photo_record.dart';
import '../data/store.dart';
import '../forms/pal.dart';
import '../forms/templates.dart';
import 'photo_edit_screen.dart';
import 'photo_spec.dart';

bool get _desktop => !(Platform.isAndroid || Platform.isIOS);

/// Миниатюра готового фото (логотип квадратом, главное фото 16:9).
class PhotoThumb extends StatelessWidget {
  final PhotoRecord photo;
  final double height;
  const PhotoThumb(this.photo, {super.key, this.height = 54});

  @override
  Widget build(BuildContext context) {
    final p = FPal.of(context);
    final w = photo.kind == PhotoKind.logo ? height : height * 16 / 9;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: w,
        height: height,
        color: p.card2,
        child: Image.file(File(photo.path),
            fit: BoxFit.cover,
            cacheWidth: (w * MediaQuery.devicePixelRatioOf(context)).round(),
            errorBuilder: (_, _, _) => Icon(Icons.broken_image_outlined, color: p.mut)),
      ),
    );
  }
}

/// «Студия «Ласточка»», иначе название типа анкеты.
String formLabel(FormRecord r) {
  final t = templateById(r.type);
  return r.title.isEmpty ? (t?.name ?? 'Анкета') : r.title;
}

/// Имя файла для отправки: VAYGO_Логотип_Название_2026-12-10.png
String photoFileName(PhotoRecord ph, String title) {
  String slug(String s) => s
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  final day = DateFormat('yyyy-MM-dd').format(ph.createdAt);
  final name = slug(title);
  return 'VAYGO_${slug(ph.spec.name)}${name.isEmpty ? '' : '_$name'}_$day.${ph.spec.ext}';
}

/// Отправить файл фото (телефон) или сохранить в «Документы/Анкеты VAYGO/Фото» (компьютер).
Future<void> sharePhoto(BuildContext context, PhotoRecord ph, {String title = ''}) async {
  final name = photoFileName(ph, title);
  try {
    if (_desktop) {
      final dir = Directory(p.join(
          (await getApplicationDocumentsDirectory()).path, 'Анкеты VAYGO', 'Фото'));
      await dir.create(recursive: true);
      final path = p.join(dir.path, name);
      await File(ph.path).copy(path);
      if (Platform.isWindows) {
        await Process.start('explorer.exe', ['/select,', path]);
      } else if (Platform.isMacOS) {
        await Process.start('open', ['-R', path]);
      } else {
        await Process.start('xdg-open', [dir.path]);
      }
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Сохранено: $path')));
      }
    } else {
      await SharePlus.instance.share(ShareParams(
        files: [XFile(ph.path, mimeType: ph.spec.png ? 'image/png' : 'image/jpeg')],
        fileNameOverrides: [name],
      ));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Не удалось отправить фото')));
    }
  }
}

/// Сохранить готовое фото в галерею телефона (альбом «VAYGO»).
/// На компьютере — в папку «Документы/Анкеты VAYGO/Фото».
Future<void> savePhotoToDevice(BuildContext context, PhotoRecord ph, {String title = ''}) async {
  if (_desktop) return sharePhoto(context, ph, title: title);
  void say(String t) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
    }
  }

  try {
    if (!await Gal.hasPermission(toAlbum: true) &&
        !await Gal.requestPermission(toAlbum: true)) {
      say('Нет разрешения на сохранение в галерею');
      return;
    }
    // Копия с понятным именем: так файл и называется в галерее.
    final tmp = p.join((await getTemporaryDirectory()).path, photoFileName(ph, title));
    await File(ph.path).copy(tmp);
    await Gal.putImage(tmp, album: 'VAYGO');
    await File(tmp).delete().catchError((_) => File(tmp));
    say('Сохранено в галерею, альбом «VAYGO»');
  } catch (_) {
    say('Не удалось сохранить фото в галерею');
  }
}

/// Окно «Куда сохранить?»: анкета (партнёр) или «Без привязки».
/// Возвращает id анкеты, '' — без привязки, null — закрыли окно.
Future<String?> showAttachWindow(BuildContext context, PhotoRecord ph) async {
  final repo = FormStore.instance;
  final forms = await repo.forms();
  final photos = await repo.photos();
  if (!context.mounted) return null;
  String? sel = ph.formId ?? '';
  var query = '';
  return showFloatingWindow<String>(context, builder: (ctx) {
    return StatefulBuilder(builder: (ctx, setS) {
      final p = FPal.of(ctx);
      final q = query.trim().toLowerCase();
      final shown = [
        for (final r in forms)
          if (q.isEmpty || formLabel(r).toLowerCase().contains(q) ||
              (templateById(r.type)?.name.toLowerCase().contains(q) ?? false))
            r,
      ];
      Widget option(String id, String title, String sub, {bool dashed = false}) {
        final on = sel == id;
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Material(
            color: dashed ? Colors.transparent : p.card2,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: on ? p.ink : p.line, width: on ? 2 : 1)),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => setS(() => sel = id),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Row(children: [
                  Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                      size: 20, color: on ? p.ink : p.mut),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: fts(p, size: 14.5, w: FontWeight.w700)),
                      Text(sub, style: fts(p, size: 12, w: FontWeight.w500, color: p.mut)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        );
      }

      String sub(FormRecord r) {
        final has = photos.any((x) => x.formId == r.id && x.kind == ph.kind && x.id != ph.id);
        final t = templateById(r.type)?.name ?? 'Анкета';
        return has ? '$t · ${ph.spec.name.toLowerCase()} будет заменено' : t;
      }

      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const FWindowHead(),
          Text('Куда сохранить?', style: fts(p, size: 20, w: FontWeight.w800)),
          const SizedBox(height: 2),
          Text('${ph.spec.name} · ${ph.width} × ${ph.height} · ${sizeText(ph.bytes)}',
              style: fts(p, size: 13, w: FontWeight.w500, color: p.mut)),
          const SizedBox(height: 12),
          if (forms.length > 4) ...[
            TextField(
              onChanged: (s) => setS(() => query = s),
              style: fts(p, size: 14, w: FontWeight.w500),
              decoration: InputDecoration(
                hintText: 'Найти анкету или партнёра',
                prefixIcon: Icon(Icons.search_rounded, color: p.mut),
                filled: true,
                fillColor: p.card2,
                isDense: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 10),
          ],
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.45),
            child: ListView(shrinkWrap: true, children: [
              for (final r in shown) option(r.id, formLabel(r), sub(r)),
              option('', 'Без привязки', 'Сохранить в «Фото», прикрепить позже', dashed: true),
            ]),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              flex: 2,
              child: FPill(_desktop ? 'В папку' : 'Поделиться',
                  quiet: true, onTap: () => sharePhoto(ctx, ph)),
            ),
            const SizedBox(width: 8),
            Expanded(flex: 3, child: FPill('Сохранить', onTap: () => Navigator.pop(ctx, sel))),
          ]),
        ]),
      );
    });
  });
}

/// Новое фото целиком: выбор снимка, обрезка, затем привязка.
/// [formId] задан — фото сразу прикрепляется к этой анкете (без окна выбора).
Future<PhotoRecord?> createPhoto(BuildContext context, PhotoKind kind, {String? formId}) async {
  final ph = await pickAndConvertPhoto(context, kind);
  if (ph == null || !context.mounted) return null;
  if (formId != null) {
    ph.formId = formId;
  } else {
    final to = await showAttachWindow(context, ph);
    if (to == null) {
      // окно закрыли: фото не теряется, остаётся без привязки
      ph.formId = null;
    } else {
      ph.formId = to.isEmpty ? null : to;
    }
  }
  await FormStore.instance.savePhoto(ph);
  return ph;
}
