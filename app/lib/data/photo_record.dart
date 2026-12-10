import '../photos/photo_spec.dart';

/// Готовое фото для карточки партнёра. formId — анкета (партнёр), к которой
/// оно прикреплено; null — «без привязки», лежит в разделе «Фото».
class PhotoRecord {
  final String id;
  final PhotoKind kind;
  String? formId;
  final String path;
  final int width, height, bytes;
  final DateTime createdAt;

  PhotoRecord({
    required this.id,
    required this.kind,
    required this.path,
    required this.width,
    required this.height,
    required this.bytes,
    required this.createdAt,
    this.formId,
  });

  PhotoSpec get spec => PhotoSpec.of(kind);

  Map<String, Object?> toMap() => {
        'id': id,
        'kind': kind.name,
        'form_id': formId,
        'path': path,
        'width': width,
        'height': height,
        'bytes': bytes,
        'created_at': createdAt.millisecondsSinceEpoch,
        'deleted': 0,
      };

  factory PhotoRecord.fromMap(Map<String, Object?> m) => PhotoRecord(
        id: m['id'] as String,
        kind: m['kind'] == 'logo' ? PhotoKind.logo : PhotoKind.main,
        formId: m['form_id'] as String?,
        path: m['path'] as String? ?? '',
        width: (m['width'] as int?) ?? 0,
        height: (m['height'] as int?) ?? 0,
        bytes: (m['bytes'] as int?) ?? 0,
        createdAt: DateTime.fromMillisecondsSinceEpoch((m['created_at'] as int?) ?? 0),
      );
}
