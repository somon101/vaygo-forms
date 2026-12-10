import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/form_record.dart';
import '../data/photo_record.dart';
import '../data/store.dart';
import '../forms/pal.dart';
import '../forms/templates.dart';
import 'photo_actions.dart';
import 'photo_spec.dart';

/// Раздел «Фото»: подготовить логотип или главное фото, готовые фото —
/// без привязки и по партнёрам (анкетам).
class PhotosView extends StatefulWidget {
  const PhotosView({super.key});

  @override
  State<PhotosView> createState() => _PhotosViewState();
}

class _PhotosViewState extends State<PhotosView> {
  final _repo = FormStore.instance;
  List<PhotoRecord> _photos = [];
  Map<String, FormRecord> _forms = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _repo.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _repo.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final photos = await _repo.photos();
    final forms = await _repo.forms();
    if (!mounted) return;
    setState(() {
      _photos = photos;
      _forms = {for (final f in forms) f.id: f};
      _loading = false;
    });
  }

  /// Фото, привязанное к анкете, которой нет (не сохранили), считается свободным.
  bool _free(PhotoRecord ph) => ph.formId == null || !_forms.containsKey(ph.formId);

  Future<void> _attach(PhotoRecord ph) async {
    final to = await showAttachWindow(context, ph);
    if (to == null) return;
    await _repo.attachPhoto(ph, to.isEmpty ? null : to);
  }

  Future<void> _delete(PhotoRecord ph) async {
    final ok = await showFloatingWindow<bool>(context, builder: (ctx) {
      final p = FPal.of(ctx);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const FWindowHead(),
          Text('Удалить фото?', style: fts(p, size: 20, w: FontWeight.w800)),
          const SizedBox(height: 14),
          FPill('Удалить', danger: true, onTap: () => Navigator.pop(ctx, true)),
        ]),
      );
    });
    if (ok == true) await _repo.deletePhoto(ph);
  }

  Widget _newBtn(FPal p, PhotoKind kind) {
    final s = PhotoSpec.of(kind);
    return Material(
      color: p.card,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => createPhoto(context, kind),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20), border: Border.all(color: p.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: kind == PhotoKind.logo ? 40 : 71,
              height: 40,
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.ink, width: 2)),
              child: Icon(Icons.add_rounded, size: 20, color: p.ink),
            ),
            const SizedBox(height: 10),
            Text(s.name, style: fts(p, size: 15, w: FontWeight.w800)),
            const SizedBox(height: 2),
            Text('${s.ratioText} · ${s.outText}\n${s.formatName}, до ${s.maxText}',
                style: fts(p, size: 12, w: FontWeight.w500, color: p.mut)),
          ]),
        ),
      ),
    );
  }

  Widget _menu(FPal p, PhotoRecord ph, String title) => PopupMenuButton<String>(
        icon: Icon(Icons.more_vert_rounded, color: p.mut),
        color: p.card2,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22), side: BorderSide(color: p.line)),
        onSelected: (v) {
          if (v == 'share') sharePhoto(context, ph, title: title);
          if (v == 'device') savePhotoToDevice(context, ph, title: title);
          if (v == 'attach') _attach(ph);
          if (v == 'free') _repo.attachPhoto(ph, null);
          if (v == 'delete') _delete(ph);
        },
        itemBuilder: (_) => [
          PopupMenuItem(value: 'device', child: Text('Сохранить в телефон', style: fts(p))),
          PopupMenuItem(value: 'share', child: Text('Поделиться', style: fts(p))),
          PopupMenuItem(
              value: 'attach',
              child: Text(_free(ph) ? 'Прикрепить к анкете' : 'Перенести в другую анкету',
                  style: fts(p))),
          if (!_free(ph))
            PopupMenuItem(value: 'free', child: Text('Открепить', style: fts(p))),
          PopupMenuItem(
              value: 'delete', child: Text('Удалить', style: fts(p, color: p.bad))),
        ],
      );

  Widget _photoRow(FPal p, PhotoRecord ph, String title) {
    final day = DateFormat('d MMM, HH:mm', 'ru').format(ph.createdAt);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        PhotoThumb(ph),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ph.spec.name, style: fts(p, size: 14.5, w: FontWeight.w700)),
            Text('${ph.width} × ${ph.height} · ${ph.spec.formatName} · ${sizeText(ph.bytes)}',
                style: fts(p, size: 12, w: FontWeight.w500, color: p.mut)),
            Text(day, style: fts(p, size: 12, w: FontWeight.w500, color: p.mut)),
          ]),
        ),
        _menu(p, ph, title),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = FPal.of(context);
    if (_loading) return const Center(child: CircularProgressIndicator());
    final free = _photos.where(_free).toList();
    final byForm = <String, List<PhotoRecord>>{};
    for (final ph in _photos.where((x) => !_free(x))) {
      byForm.putIfAbsent(ph.formId!, () => []).add(ph);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Text('Подготовить новое', style: fts(p, size: 13, w: FontWeight.w600, color: p.mut)),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _newBtn(p, PhotoKind.logo)),
          const SizedBox(width: 10),
          Expanded(child: _newBtn(p, PhotoKind.main)),
        ]),
        const SizedBox(height: 18),
        if (_photos.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: Text(
                'Здесь будут готовые фото. Приложение подгонит любое фото под требования VAYGO: '
                'логотип 1:1, главное фото 16:9.',
                textAlign: TextAlign.center,
                style: fts(p, size: 14, w: FontWeight.w500, color: p.mut)),
          )
        else
          Text('Готовые фото', style: fts(p, size: 13, w: FontWeight.w600, color: p.mut)),
        if (free.isNotEmpty) ...[
          const SizedBox(height: 8),
          FCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FChip('Без привязки · ${free.length}', color: p.run),
              for (final ph in free) _photoRow(p, ph, ''),
            ]),
          ),
        ],
        for (final e in byForm.entries) ...[
          const SizedBox(height: 10),
          FCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(formLabel(_forms[e.key]!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: fts(p, size: 15.5, w: FontWeight.w800)),
              Text(templateById(_forms[e.key]!.type)?.name ?? 'Анкета',
                  style: fts(p, size: 12.5, w: FontWeight.w500, color: p.mut)),
              for (final ph in e.value) _photoRow(p, ph, formLabel(_forms[e.key]!)),
              if (e.value.length > 1)
                TextButton.icon(
                  onPressed: () async {
                    for (final ph in e.value) {
                      await savePhotoToDevice(context, ph, title: formLabel(_forms[e.key]!));
                    }
                  },
                  icon: Icon(Icons.download_rounded, size: 18, color: p.ink),
                  label: Text('Сохранить все в телефон',
                      style: fts(p, size: 13.5, w: FontWeight.w700)),
                ),
            ]),
          ),
        ],
      ],
    );
  }
}
