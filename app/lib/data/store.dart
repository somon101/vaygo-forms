import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../photos/photo_spec.dart';
import 'form_record.dart';
import 'photo_record.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();

/// Локальное хранилище анкет (SQLite на телефоне). Удаление «мягкое».
class FormStore extends ChangeNotifier {
  FormStore._();
  static final instance = FormStore._();

  late Database _db;

  Future<void> open() async {
    final path = p.join(await getDatabasesPath(), 'forms.db');
    _db = await openDatabase(
      path,
      version: 2,
      onCreate: (db, _) async {
        await db.execute('''
        CREATE TABLE forms(
          id TEXT PRIMARY KEY,
          type TEXT,
          title TEXT,
          data TEXT,
          status TEXT,
          pdf_path TEXT,
          created_at INTEGER,
          updated_at INTEGER,
          deleted INTEGER DEFAULT 0
        )''');
        await _createPhotos(db);
      },
      // версия 2: готовые фото для карточек (раздел «Фото»)
      onUpgrade: (db, from, _) async {
        if (from < 2) await _createPhotos(db);
      },
    );
  }

  static Future<void> _createPhotos(Database db) => db.execute('''
        CREATE TABLE photos(
          id TEXT PRIMARY KEY,
          kind TEXT,
          form_id TEXT,
          path TEXT,
          width INTEGER,
          height INTEGER,
          bytes INTEGER,
          created_at INTEGER,
          deleted INTEGER DEFAULT 0
        )''');

  // ---------- Фото ----------

  Future<List<PhotoRecord>> photos() async {
    final rows = await _db.query('photos',
        where: 'deleted = 0', orderBy: 'created_at DESC');
    return rows.map(PhotoRecord.fromMap).toList();
  }

  Future<List<PhotoRecord>> photosForForm(String formId) async {
    final rows = await _db.query('photos',
        where: 'deleted = 0 AND form_id = ?', whereArgs: [formId], orderBy: 'created_at DESC');
    return rows.map(PhotoRecord.fromMap).toList();
  }

  /// Сохраняет фото. Если оно прикреплено к анкете, прежнее фото того же
  /// типа у этой анкеты заменяется (удаляется вместе с файлом).
  Future<void> savePhoto(PhotoRecord ph) async {
    await _db.transaction((tx) async {
      if (ph.formId != null) await _dropSameKind(tx, ph);
      await tx.insert('photos', ph.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    });
    notifyListeners();
  }

  /// Прикрепить к анкете (formId) или открепить (null).
  Future<void> attachPhoto(PhotoRecord ph, String? formId) async {
    ph.formId = formId;
    await savePhoto(ph);
  }

  Future<void> deletePhoto(PhotoRecord ph) async {
    await _db.update('photos', {'deleted': 1}, where: 'id = ?', whereArgs: [ph.id]);
    await _deleteFile(ph.path);
    notifyListeners();
  }

  Future<void> _dropSameKind(DatabaseExecutor tx, PhotoRecord ph) async {
    final old = await tx.query('photos',
        where: 'deleted = 0 AND form_id = ? AND kind = ? AND id != ?',
        whereArgs: [ph.formId, ph.kind.name, ph.id]);
    for (final m in old) {
      final o = PhotoRecord.fromMap(m);
      await tx.update('photos', {'deleted': 1}, where: 'id = ?', whereArgs: [o.id]);
      await _deleteFile(o.path);
    }
  }

  static Future<void> _deleteFile(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  /// Папка готовых фото и путь нового файла.
  static Future<String> photoPath(String id, PhotoKind kind) async {
    final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'photos'));
    await dir.create(recursive: true);
    return p.join(dir.path, '$id.${PhotoSpec.of(kind).ext}');
  }

  Future<List<FormRecord>> forms() async {
    final rows = await _db.query('forms',
        where: 'deleted = 0', orderBy: 'updated_at DESC');
    return rows.map(FormRecord.fromMap).toList();
  }

  Future<FormRecord?> formById(String id) async {
    final rows = await _db.query('forms',
        where: 'id = ? AND deleted = 0', whereArgs: [id]);
    return rows.isEmpty ? null : FormRecord.fromMap(rows.first);
  }

  Future<void> saveForm(FormRecord f) async {
    f.updatedAt = DateTime.now();
    await _db.insert('forms', f.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
    notifyListeners();
  }

  Future<void> deleteForm(String id) async {
    // фото удалённой анкеты не пропадают: остаются в «Фото» без привязки
    await _db.update('photos', {'form_id': null}, where: 'form_id = ?', whereArgs: [id]);
    await _db.update(
      'forms',
      {'deleted': 1, 'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
    notifyListeners();
  }
}
