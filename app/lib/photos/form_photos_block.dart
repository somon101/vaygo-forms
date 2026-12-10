import 'package:flutter/material.dart';

import '../data/photo_record.dart';
import '../data/store.dart';
import '../forms/pal.dart';
import 'photo_actions.dart';
import 'photo_spec.dart';

/// Шаг «Фото для карточки» в анкете: логотип и главное фото этого партнёра.
/// Новое фото сразу прикрепляется к анкете; можно взять из готовых без привязки.
class FormPhotosBlock extends StatefulWidget {
  final String formId;
  final String title; // название партнёра для имени файла
  final ValueChanged<int>? onCount; // сколько фото прикреплено
  const FormPhotosBlock({super.key, required this.formId, this.title = '', this.onCount});

  @override
  State<FormPhotosBlock> createState() => _FormPhotosBlockState();
}

class _FormPhotosBlockState extends State<FormPhotosBlock> {
  final _repo = FormStore.instance;
  List<PhotoRecord> _mine = [];
  List<PhotoRecord> _free = [];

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
    final all = await _repo.photos();
    final forms = {for (final f in await _repo.forms()) f.id};
    if (!mounted) return;
    setState(() {
      _mine = all.where((x) => x.formId == widget.formId).toList();
      _free = all
          .where((x) => x.formId == null || (x.formId != widget.formId && !forms.contains(x.formId)))
          .toList();
    });
    widget.onCount?.call(_mine.length);
  }

  Future<void> _fromReady(PhotoKind kind) async {
    final list = _free.where((x) => x.kind == kind).toList();
    final ph = await showFloatingWindow<PhotoRecord>(context, builder: (ctx) {
      final p = FPal.of(ctx);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const FWindowHead(),
          Text('Готовые: ${PhotoSpec.of(kind).name.toLowerCase()}',
              style: fts(p, size: 20, w: FontWeight.w800)),
          const SizedBox(height: 2),
          Text('Без привязки, из раздела «Фото»',
              style: fts(p, size: 13, w: FontWeight.w500, color: p.mut)),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.5),
            child: ListView(shrinkWrap: true, children: [
              for (final x in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: p.card2,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => Navigator.pop(ctx, x),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(children: [
                          PhotoThumb(x),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                                '${x.width} × ${x.height} · ${x.spec.formatName} · ${sizeText(x.bytes)}',
                                style: fts(p, size: 13, w: FontWeight.w600)),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ]),
      );
    });
    if (ph != null) await _repo.attachPhoto(ph, widget.formId);
  }

  Widget _card(FPal p, PhotoKind kind) {
    final s = PhotoSpec.of(kind);
    final ph = _mine.where((x) => x.kind == kind).firstOrNull;
    final ready = _free.where((x) => x.kind == kind).length;
    return FCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(s.name, style: fts(p, size: 15.5, w: FontWeight.w800))),
          ph == null ? FChip('Не добавлено') : FChip('Готово', color: p.ok),
        ]),
        const SizedBox(height: 10),
        if (ph != null)
          Row(children: [
            PhotoThumb(ph, height: kind == PhotoKind.logo ? 88 : 72),
            const SizedBox(width: 12),
            Expanded(
              child: Text('${ph.width} × ${ph.height}\n${ph.spec.formatName} · ${sizeText(ph.bytes)}',
                  style: fts(p, size: 13, w: FontWeight.w600)),
            ),
          ])
        else
          Text('${s.ratioText} · ${s.outText} · ${s.formatName}, до ${s.maxText}. ${s.hint}.',
              style: fts(p, size: 12.5, w: FontWeight.w500, color: p.mut)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FPill(ph == null ? 'Новое фото' : 'Заменить',
                quiet: ph != null,
                onTap: () => createPhoto(context, kind, formId: widget.formId)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ph == null
                ? FPill(ready == 0 ? 'Готовых нет' : 'Готовые · $ready',
                    quiet: true, onTap: ready == 0 ? null : () => _fromReady(kind))
                : FPill('Поделиться',
                    quiet: true, onTap: () => sharePhoto(context, ph, title: widget.title)),
          ),
        ]),
        if (ph != null)
          Wrap(alignment: WrapAlignment.spaceBetween, children: [
            TextButton.icon(
              onPressed: () => savePhotoToDevice(context, ph, title: widget.title),
              icon: Icon(Icons.download_rounded, size: 18, color: p.ink),
              label: Text('Сохранить в телефон',
                  style: fts(p, size: 12.5, w: FontWeight.w700)),
            ),
            TextButton(
              onPressed: () => _repo.attachPhoto(ph, null),
              child: Text('Открепить',
                  style: fts(p, size: 12.5, w: FontWeight.w600, color: p.mut)),
            ),
          ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = FPal.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _card(p, PhotoKind.logo),
      const SizedBox(height: 10),
      _card(p, PhotoKind.main),
    ]);
  }
}
