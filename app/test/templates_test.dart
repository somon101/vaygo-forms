import 'package:flutter_test/flutter_test.dart';
import 'package:vaygo_forms/data/form_record.dart';
import 'package:vaygo_forms/forms/templates.dart';

void main() {
  test('шаблоны анкет заполнены и ключи полей не повторяются', () {
    expect(formTemplates.length, 6);
    for (final t in formTemplates) {
      expect(t.sections, isNotEmpty);
      expect(t.questionCount, greaterThan(10));
      final keys = <String>[
        for (final s in t.sections) for (final q in s.questions) q.key,
      ];
      expect(keys.toSet().length, keys.length, reason: 'повтор ключа в ${t.id}');
      expect(templateById(t.id), isNotNull);
      final emails = [
        for (final s in t.sections) for (final q in s.questions) if (q.email) q,
      ];
      expect(emails.length, 1, reason: 'почта должна быть ровно одна в ${t.id}');
      for (final c in companyCardQuestions) {
        expect(keys, contains(t.cardAliases[c.key] ?? c.key),
            reason: '${c.key} нет в карточке ${t.id}');
      }
      final bizKey = t.cardAliases[bizFormKey] ?? bizFormKey;
      final biz = [
        for (final s in t.sections) for (final q in s.questions) if (q.key == bizKey) q,
      ].single;
      expect(biz.type, QType.one, reason: 'форма работы выбирается одна');
      final acc = [
        for (final s in t.sections) for (final q in s.questions) if (q.accounting) q,
      ];
      expect(acc, hasLength(1), reason: 'система учёта ровно одна в ${t.id}');
      expect(acc.single.other, isTrue, reason: 'в системе учёта можно указать свою');
      expect(acc.single.choices.last, otherOption);
      expect(biz.options, hasLength(4));
      expect(biz.options.any((o) => o.startsWith('ИП')), isTrue);
      expect(biz.options, containsAll(['Самозанятый', 'ООО', 'Физическое лицо']));
    }
  });

  test('в новый шаблон без карточки она добавляется сама вторым разделом', () {
    const bare = FormTemplate(
      id: 'y',
      name: 'Тест',
      subtitle: '',
      docTitle: 'Т',
      docSubtitle: '',
      titleKeys: ['a'],
      sections: [
        FormSection('Данные', [FormQuestion.text('a', 'Название')]),
        FormSection('Прочее', [FormQuestion.text('b', 'Б')]),
      ],
    );
    final fixed = bare.withStandardFields();
    expect(fixed.sections.length, 3);
    expect(fixed.sections[1].title, companyCardTitle);
    expect(fixed.sections[1].questions.first.key, bizFormKey);
    // карточка + общий вопрос о системе учёта в её конце
    expect(fixed.sections[1].questions.length, companyCardQuestions.length + 1);
    expect(fixed.withStandardFields().questionCount, fixed.questionCount);
  });

  test('частичная карточка дополняется в своём разделе', () {
    const part = FormTemplate(
      id: 'z',
      name: 'Тест',
      subtitle: '',
      docTitle: 'Т',
      docSubtitle: '',
      titleKeys: ['a'],
      sections: [
        FormSection('Данные', [FormQuestion.text('a', 'Название')]),
        FormSection('Реквизиты', [FormQuestion.text('inn', 'ИНН')]),
      ],
    );
    final fixed = part.withCompanyCard();
    expect(fixed.sections.length, 2);
    final q = fixed.sections[1].questions;
    expect(q.first.key, bizFormKey);
    expect(q[1].key, 'inn');
    expect(q.length, companyCardQuestions.length);
  });

  test('в новый шаблон без почты поле добавляется само', () {
    const bare = FormTemplate(
      id: 'x',
      name: 'Тест',
      subtitle: '',
      docTitle: 'Т',
      docSubtitle: '',
      titleKeys: ['a'],
      sections: [
        FormSection('Раздел', [FormQuestion.text('a', 'Название')]),
      ],
    );
    expect(bare.sections.first.questions.any((q) => q.email), isFalse);
    final fixed = bare.withEmailField();
    expect(fixed.sections.first.questions.first.email, isTrue);
    expect(fixed.sections.first.questions.length, 2);
    // повторный вызов ничего не дублирует
    expect(fixed.withEmailField().sections.first.questions.length, 2);
  });

  test('в шаблон без системы учёта добавляется общий вопрос', () {
    const bare = FormTemplate(
      id: 'w',
      name: 'Тест',
      subtitle: '',
      docTitle: 'Т',
      docSubtitle: '',
      titleKeys: ['a'],
      sections: [
        FormSection('Данные', [FormQuestion.text('a', 'Название')]),
      ],
    );
    final fixed = bare.withStandardFields();
    final card = fixed.sections.firstWhere((s) => s.title == companyCardTitle);
    expect(card.questions.last.accounting, isTrue);
    expect(fixed.withStandardFields().questionCount, fixed.questionCount);
  });

  test('старый текстовый ответ становится вариантом «Другое»', () {
    final hotel = templateById('hotel')!;
    final v = normalizeValues(hotel, {'pms': 'Своя программа', 'crm': 'Excel'});
    expect(v['pms'], otherOption);
    expect(v['pms_x'], 'Своя программа');
    expect(v['crm'], [otherOption]);
    expect(v['crm_x'], 'Excel');
    final ok = normalizeValues(hotel, {'pms': 'Bnovo', 'crm': ['1С']});
    expect(ok['pms'], 'Bnovo');
    expect(ok['crm'], ['1С']);
    expect(ok.containsKey('pms_x'), isFalse);
  });

  test('запись анкеты сохраняется и читается без потерь', () {
    final r = FormRecord(
      id: 'a1',
      type: 'grocery',
      createdAt: DateTime(2026, 11, 11),
      updatedAt: DateTime(2026, 11, 11),
      title: 'Магазин',
      values: {'name': 'Магазин', 'funcs': {'0': 'Да'}},
      done: true,
    );
    final back = FormRecord.fromMap(r.toMap());
    expect(back.title, 'Магазин');
    expect(back.done, isTrue);
    expect(back.values['name'], 'Магазин');
    expect((back.values['funcs'] as Map)['0'], 'Да');
  });
}
