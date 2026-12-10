/// Шаблоны анкет. Новый тип анкеты = новый [FormTemplate] в [formTemplates].

enum QType { text, longText, one, many, yesNo, yesNoComment, grid }

class FormQuestion {
  final String key;
  final String label;
  final QType type;
  final String? hint; // подсказка в поле
  final List<String> options; // one, many
  final String? extraLabel; // для one: поле «Условия и стоимость» после выбора
  final List<String> rows; // yesNo, yesNoComment
  final List<String> columns; // grid
  final bool email; // поле электронной почты: своя клавиатура и проверка
  /// one, many: в конце вариант «Другое» и поле для своего ответа (`key_x`).
  final bool other;
  /// Вопрос о системе учёта (CRM, POS, PMS и т. п.): есть в каждой анкете.
  final bool accounting;

  const FormQuestion._(this.key, this.label, this.type,
      {this.hint,
      this.options = const [],
      this.extraLabel,
      this.rows = const [],
      this.columns = const [],
      this.email = false,
      this.other = false,
      this.accounting = false});

  const FormQuestion.text(String key, String label, {String? hint})
      : this._(key, label, QType.text, hint: hint);
  /// Электронная почта для уведомлений: нужна при подключении партнёра.
  const FormQuestion.email(String key, String label, {String? hint})
      : this._(key, label, QType.text, hint: hint, email: true);
  const FormQuestion.longText(String key, String label, {String? hint})
      : this._(key, label, QType.longText, hint: hint);
  const FormQuestion.one(String key, String label, List<String> options,
      {String? extraLabel, bool other = false, bool accounting = false})
      : this._(key, label, QType.one,
            options: options,
            extraLabel: extraLabel,
            other: other,
            accounting: accounting);
  const FormQuestion.many(String key, String label, List<String> options,
      {bool other = false, bool accounting = false})
      : this._(key, label, QType.many,
            options: options, other: other, accounting: accounting);

  /// Варианты на экране и в PDF: с «Другое» в конце, если оно разрешено.
  List<String> get choices => other ? [...options, otherOption] : options;
  const FormQuestion.yesNo(String key, String label, List<String> rows)
      : this._(key, label, QType.yesNo, rows: rows);
  const FormQuestion.yesNoComment(String key, String label, List<String> rows)
      : this._(key, label, QType.yesNoComment, rows: rows);
  const FormQuestion.grid(String key, String label, List<String> columns)
      : this._(key, label, QType.grid, columns: columns);
}

class FormSection {
  final String title;
  final String? note;
  final List<FormQuestion> questions;
  const FormSection(this.title, this.questions, {this.note});
}

class FormTemplate {
  final String id;
  final String name; // название типа в списке
  final String subtitle; // подпись в списке типов
  final String docTitle; // заголовок PDF
  final String docSubtitle;
  final String? intro; // пояснение «как заполнить»
  final String? footnote; // примечание в конце
  final List<String> titleKeys; // из каких полей берётся название анкеты
  final Map<String, String> prefill; // ключ поля -> поле партнёра
  final String? resultKey; // поле с итогом для метки в списке
  final bool signatureLine; // в конце PDF строка для подписи от руки
  /// Поле карточки, которое в этом шаблоне уже есть под другим ключом
  /// (ключ карточки -> ключ шаблона), чтобы не дублировать по смыслу.
  /// Например, у аптеки документ о квалификации — это фармлицензия.
  final Map<String, String> cardAliases;
  final List<FormSection> sections;

  const FormTemplate({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.docTitle,
    required this.docSubtitle,
    required this.titleKeys,
    required this.sections,
    this.intro,
    this.footnote,
    this.prefill = const {},
    this.resultKey,
    this.signatureLine = false,
    this.cardAliases = const {},
  });

  int get questionCount =>
      sections.fold(0, (n, s) => n + s.questions.length);

  FormTemplate _withSections(List<FormSection> s) => FormTemplate(
        id: id,
        name: name,
        subtitle: subtitle,
        docTitle: docTitle,
        docSubtitle: docSubtitle,
        titleKeys: titleKeys,
        intro: intro,
        footnote: footnote,
        prefill: prefill,
        resultKey: resultKey,
        signatureLine: signatureLine,
        cardAliases: cardAliases,
        sections: s,
      );

  Set<String> get _keys =>
      {for (final s in sections) for (final q in s.questions) q.key};

  /// Гарантирует поле электронной почты: если в шаблоне его нет, оно
  /// добавляется первым вопросом первого раздела. Так у любой будущей анкеты
  /// есть почта для уведомлений при подключении партнёра.
  FormTemplate withEmailField() {
    final has = sections.any((s) => s.questions.any((q) => q.email));
    if (has || sections.isEmpty) return this;
    final first = sections.first;
    return _withSections([
      FormSection(first.title, [emailQuestion, ...first.questions],
          note: first.note),
      ...sections.skip(1),
    ]);
  }

  /// Гарантирует карточку предприятия ([companyCardQuestions]): форму работы
  /// с VAYGO, реквизиты, подписанта, право на объект, документ о квалификации.
  /// Поле считается заданным, если в шаблоне есть вопрос с тем же ключом.
  /// Недостающие поля дописываются в раздел, где уже есть часть карточки;
  /// если такого раздела нет, раздел «Карточка предприятия» вставляется
  /// вторым, сразу после данных партнёра.
  FormTemplate withCompanyCard() {
    final keys = _keys;
    bool has(String k) => keys.contains(k) || keys.contains(cardAliases[k]);
    final missing = companyCardQuestions.where((q) => !has(q.key)).toList();
    if (missing.isEmpty || sections.isEmpty) return this;
    final cardKeys = {for (final q in companyCardQuestions) q.key, ...cardAliases.values};
    final i = sections
        .indexWhere((s) => s.questions.any((q) => cardKeys.contains(q.key)));
    if (i < 0) {
      return _withSections([
        sections.first,
        FormSection(companyCardTitle, missing, note: companyCardNote),
        ...sections.skip(1),
      ]);
    }
    final s = sections[i];
    // форма работы ставится первой, остальное дописывается в конец раздела
    final head = missing.where((q) => q.key == bizFormKey);
    final tail = missing.where((q) => q.key != bizFormKey);
    return _withSections([
      ...sections.take(i),
      FormSection(s.title, [...head, ...s.questions, ...tail], note: s.note),
      ...sections.skip(i + 1),
    ]);
  }

  /// Гарантирует вопрос о системе учёта: если в шаблоне его нет, общий
  /// вопрос [accountingQuestion] дописывается в конец карточки предприятия.
  FormTemplate withAccountingField() {
    final has = sections.any((s) => s.questions.any((q) => q.accounting));
    if (has || sections.isEmpty) return this;
    final keys = _keys;
    var i = sections.indexWhere((s) => s.title == companyCardTitle);
    if (i < 0) i = 0;
    final q = keys.contains(accountingQuestion.key)
        ? FormQuestion.many('accsys', accountingQuestion.label,
            accountingQuestion.options,
            other: true, accounting: true)
        : accountingQuestion;
    final s = sections[i];
    return _withSections([
      ...sections.take(i),
      FormSection(s.title, [...s.questions, q], note: s.note),
      ...sections.skip(i + 1),
    ]);
  }

  /// Всё, что обязано быть в каждой анкете: почта, карточка предприятия
  /// и система учёта.
  FormTemplate withStandardFields() =>
      withEmailField().withCompanyCard().withAccountingField();
}

/// Стандартное поле электронной почты для уведомлений (есть в каждой анкете).
const emailQuestion = FormQuestion.email(
    'email', 'Электронная почта для уведомлений',
    hint: 'name@example.com');

/// Вариант «Другое»: после него появляется поле для своего ответа.
const otherOption = 'Другое';

/// Общий вопрос о системе учёта для типа анкеты, где своего нет.
const accountingQuestion = FormQuestion.many(
    'crm',
    'Система учёта / CRM',
    ['1С', 'МойСклад', 'Битрикс24', 'amoCRM', 'Excel / Google Таблицы', 'Не используется'],
    other: true,
    accounting: true);

/// Приводит старые ответы к вариантам: если в поле с «Другое» записан текст,
/// которого нет среди вариантов (раньше поле было текстовым), он становится
/// ответом «Другое» с этим текстом. Меняет [v] на месте и возвращает его.
Map<String, dynamic> normalizeValues(FormTemplate t, Map<String, dynamic> v) {
  for (final s in t.sections) {
    for (final q in s.questions) {
      if (!q.other) continue;
      final x = v[q.key];
      final extra = <String>[];
      if (q.type == QType.one) {
        if (x is String && x.trim().isNotEmpty && !q.choices.contains(x)) {
          extra.add(x.trim());
          v[q.key] = otherOption;
        }
      } else if (q.type == QType.many) {
        final list = x is List
            ? [for (final e in x) '$e']
            : (x is String && x.trim().isNotEmpty ? [x.trim()] : <String>[]);
        final known = [for (final e in list) if (q.choices.contains(e)) e];
        extra.addAll(list.where((e) => !q.choices.contains(e)));
        if (extra.isNotEmpty && !known.contains(otherOption)) known.add(otherOption);
        if (x is! List || extra.isNotEmpty) v[q.key] = known;
      }
      if (extra.isNotEmpty) {
        final cur = v['${q.key}_x'];
        final had = cur is String ? cur.trim() : '';
        v['${q.key}_x'] = [if (had.isNotEmpty) had, ...extra].join(', ');
      }
    }
  }
  return v;
}

/// Ключ поля «Форма работы с VAYGO» (одна из: ИП, самозанятый, ООО, физлицо).
const bizFormKey = 'bizform';

const companyCardTitle = 'Карточка предприятия';
const companyCardNote = 'Реквизиты для договора';

/// Карточка предприятия: есть в каждой анкете (см. [FormTemplate.withCompanyCard]).
/// Ключи совпадают с полями анкеты отеля, чтобы старые записи не терялись.
const companyCardQuestions = <FormQuestion>[
  FormQuestion.one(bizFormKey, 'Форма работы с VAYGO',
      ['ИП (предприниматель)', 'Самозанятый', 'ООО', 'Физическое лицо']),
  FormQuestion.text('legal', 'Юридическое название',
      hint: 'Наименование организации или ФИО предпринимателя / самозанятого'),
  FormQuestion.text('inn', 'ИНН'),
  FormQuestion.text('ogrn', 'ОГРН или ОГРНИП',
      hint: 'Для самозанятого и физлица: «не применяется»'),
  FormQuestion.text('tax', 'Система налогообложения',
      hint: 'ОСНО, УСН, ПСН, НПД (самозанятый) и др.'),
  FormQuestion.text('bank', 'Банковские реквизиты',
      hint: 'Расчётный счёт, банк, БИК, корреспондентский счёт'),
  FormQuestion.text('signer', 'Кто подписывает договор',
      hint: 'ФИО, должность, основание полномочий'),
  FormQuestion.text('right', 'Право на объект',
      hint: 'Собственность, аренда, управление, иное основание; нет помещения: «не применяется»'),
  FormQuestion.text('qualdoc', 'Документ о квалификации',
      hint: 'Лицензия, сертификат, диплом, разрешение: номер, дата; если не требуется: «не требуется»'),
];

/// Отвечен ли вопрос (для счётчика «Заполнено N из M»).
bool isAnswered(FormQuestion q, Map<String, dynamic> v) {
  final x = v[q.key];
  switch (q.type) {
    case QType.text:
    case QType.longText:
    case QType.one:
      return x is String && x.trim().isNotEmpty;
    case QType.many:
      return x is List && x.isNotEmpty;
    case QType.yesNo:
    case QType.yesNoComment:
      return x is Map && x.length >= q.rows.length;
    case QType.grid:
      return x is List &&
          x.any((r) => r is Map && r.values.any((e) => '$e'.trim().isNotEmpty));
  }
}

// ------------------------------------------------------------------
// Анкета продуктового магазина
// ------------------------------------------------------------------

const groceryForm = FormTemplate(
  id: 'grocery',
  name: 'Продуктовый магазин',
  subtitle: 'Готовность к подключению',
  docTitle: 'АНКЕТА ПРОДУКТОВОГО МАГАЗИНА',
  docSubtitle: 'Для оценки готовности к подключению к платформе',
  titleKeys: ['name'],
  prefill: {'name': 'name', 'addr': 'address', 'phone': 'phone'},
  resultKey: 'res',
  footnote:
      'Важно: магазин самостоятельно собирает и упаковывает заказы. VAYGO организует доставку готовых заказов.',
  sections: [
    FormSection('Данные магазина', [
      FormQuestion.text('name', 'Название магазина'),
      FormQuestion.text('addr', 'Адрес торговой точки'),
      FormQuestion.text('boss', 'ФИО руководителя'),
      FormQuestion.text('phone', 'Телефон для связи'),
      FormQuestion.email('email', 'Электронная почта для уведомлений',
          hint: 'name@example.com'),
      FormQuestion.text('points', 'Количество торговых точек'),
      FormQuestion.text('hours', 'Режим работы'),
    ]),
    FormSection('Собственная сборка заказов', [
      FormQuestion.one('staff',
          'Есть ли сотрудники, которые смогут собирать заказы VAYGO?',
          ['Да, отдельные сборщики', 'Действующие сотрудники']),
      FormQuestion.one('nostaff', 'Если пока нет сотрудников для сборки',
          ['Готовы назначить', 'Не можем обеспечить']),
      FormQuestion.text('staffn', 'Количество сотрудников для сборки'),
      FormQuestion.one('par', 'Возможность одновременной сборки',
          ['1–3 заказа', '4–7 заказов', 'Более 7']),
      FormQuestion.one('time', 'Среднее время сборки одного заказа',
          ['До 10 мин', '10–20 мин', 'Более 20 мин']),
      FormQuestion.yesNo('funcs',
          'Какие задачи магазин готов выполнять самостоятельно?', [
        'Принимать и подтверждать заказы',
        'Проверять наличие товаров',
        'Взвешивать товары и указывать фактическую стоимость',
        'Согласовывать замены отсутствующих товаров',
        'Комплектовать и упаковывать заказ',
        'Передавать готовый заказ курьеру VAYGO',
      ]),
    ], note: 'Обязательное условие'),
    FormSection('Ассортимент и техническая готовность', [
      FormQuestion.text('sku', 'Примерное количество товарных позиций'),
      FormQuestion.many('sys', 'Учётная система / касса', [
        '1С: Розница',
        'МойСклад',
        'Контур.Маркет',
        'Эвотор',
        'Frontol',
        'СБИС',
        'Не используется',
      ], other: true, accounting: true),
      FormQuestion.many('have', 'Что уже имеется?',
          ['Электронный каталог', 'Фото товаров', 'Выгрузка цен и остатков']),
      FormQuestion.one('net', 'Устройство с интернетом для приёма заказов',
          ['Да', 'Нет']),
      FormQuestion.text('upd', 'Как часто обновляются цены и остатки'),
    ]),
    FormSection('Готовность к запуску', [
      FormQuestion.many('ready', 'Что готов сделать магазин', [
        'Назначим ответственного за заказы',
        'Будем обновлять ассортимент и цены',
        'Готовы выполнить тестовый заказ перед запуском',
      ]),
      FormQuestion.text('date', 'Ориентировочная дата готовности'),
      FormQuestion.text(
          'contact', 'Контактное лицо по подключению и телефон'),
    ]),
    FormSection('Заполняет менеджер VAYGO', [
      FormQuestion.one('own', 'Наличие собственной сборки',
          ['Подтверждено', 'Нужно организовать', 'Отсутствует']),
      FormQuestion.one('res', 'Результат оценки',
          ['Готов к подключению', 'Требуется подготовка', 'Не готов']),
      FormQuestion.text('mgr', 'Менеджер / дата'),
    ]),
  ],
);

// ------------------------------------------------------------------
// Анкета отеля
// ------------------------------------------------------------------

const hotelForm = FormTemplate(
  id: 'hotel',
  name: 'Отель',
  subtitle: 'Подключение к VAYGO',
  docTitle: 'Анкета отеля для подключения к VAYGO',
  docSubtitle:
      'Заполняется представителем отеля и передаётся менеджеру VAYGO',
  intro:
      'Как заполнить: укажите актуальные данные по объекту размещения, классификации, номеру в реестре, номерному фонду, используемой PMS или иной системе учёта, условиям бронирования, оплате, отменам и контактам. Если какой-то пункт не относится к вашему объекту, напишите «не применяется». К анкете желательно приложить фото, реквизиты и документы, указанные в последнем разделе.',
  titleKeys: ['short', 'full'],
  signatureLine: true,
  prefill: {'full': 'name', 'short': 'name', 'addr': 'address'},
  sections: [
    FormSection('Данные об объекте размещения', [
      FormQuestion.text('full', 'Полное название объекта'),
      FormQuestion.text('short', 'Короткое название для карточки'),
      FormQuestion.one('format', 'Формат объекта', [
        'отель', 'гостиница', 'апарт-отель', 'гостевой дом', 'база отдыха', 'другое',
      ]),
      FormQuestion.text('addr', 'Адрес'),
      FormQuestion.text('geo', 'Ссылка на геолокацию'),
      FormQuestion.text('rooms', 'Количество номеров'),
      FormQuestion.one('stars', 'Звёздность отеля', [
        'без звёзд', '1 звезда', '2 звезды', '3 звезды', '4 звезды', '5 звёзд',
      ]),
      FormQuestion.text('reg', 'Номер в реестре средств размещения',
          hint: 'Номер записи в реестре, если присвоен'),
      FormQuestion.text('regdate', 'Дата внесения в реестр'),
      FormQuestion.text('classto', 'Срок действия классификации'),
      FormQuestion.one('cat', 'Категория объекта',
          ['эконом', 'средний сегмент', 'бизнес', 'премиум', 'другое']),
      FormQuestion.longText('about', 'Краткое описание',
          hint: '2–4 предложения об объекте, локации и преимуществах'),
      FormQuestion.longText('near', 'Ориентиры рядом',
          hint: 'Аэропорт, центр, мечеть, вокзал, достопримечательности и др.'),
    ]),
    FormSection('Номера и цены', [
      FormQuestion.grid('types', 'Типы номеров', [
        'Тип номера', 'Кол-во', 'Гостей', 'Кровати', 'Что включено', 'Цена за ночь',
      ]),
    ]),
    FormSection('Условия проживания', [
      FormQuestion.text('in', 'Время заезда'),
      FormQuestion.text('out', 'Время выезда'),
      FormQuestion.one('early', 'Ранний заезд', ['есть', 'нет'],
          extraLabel: 'Условия и стоимость'),
      FormQuestion.one('late', 'Поздний выезд', ['есть', 'нет'],
          extraLabel: 'Условия и стоимость'),
      FormQuestion.text('minstay', 'Минимальный срок проживания'),
      FormQuestion.text('kids', 'Размещение с детьми',
          hint: 'Возраст бесплатно, доп. место, детская кровать'),
      FormQuestion.one('pets', 'Домашние животные', ['можно', 'нельзя'],
          extraLabel: 'Условия и стоимость'),
      FormQuestion.one('deposit', 'Залог', ['есть', 'нет'],
          extraLabel: 'Размер и условия возврата'),
      FormQuestion.text('limits', 'Ограничения',
          hint: 'Возраст, документы, тишина, курение, вечеринки, группы'),
    ]),
    FormSection('Бронирование, оплата и отмена', [
      FormQuestion.one('confirm', 'Как подтверждается бронь',
          ['автоматически', 'вручную отелем', 'по запросу']),
      FormQuestion.text('who', 'Кто подтверждает бронь',
          hint: 'ФИО, должность, телефон, график связи'),
      FormQuestion.text('answer', 'Срок ответа на бронь',
          hint: 'Например: до 15 минут, до 1 часа, в рабочее время'),
      FormQuestion.one('pay', 'Оплата через VAYGO', ['принимаем', 'нужно обсудить']),
      FormQuestion.one('prepay', 'Предоплата', ['100 процентов', 'частичная', 'другое']),
      FormQuestion.text('extra', 'Доплаты на месте',
          hint: 'Завтрак, парковка, доп. место, ранний заезд, трансфер, мини-бар'),
      FormQuestion.text('cancel', 'Бесплатная отмена',
          hint: 'До какого срока гость может отменить без штрафа'),
      FormQuestion.text('fine', 'Штраф при поздней отмене',
          hint: 'Размер штрафа или условия удержания'),
      FormQuestion.text('noshow', 'Неявка гостя', hint: 'Условия no-show'),
      FormQuestion.text('hcancel', 'Отмена со стороны отеля',
          hint: 'Причины, порядок уведомления, кто отвечает за гостя'),
    ]),
    FormSection('Система учёта и техническая готовность', [
      FormQuestion.one('pms', 'Используемая PMS', [
        'TravelLine',
        'Bnovo',
        'Shelter',
        'Контур.Отель',
        'OPERA / Fidelio',
        '1С: Отель',
        'Не используется',
      ], other: true, accounting: true),
      FormQuestion.one('cm', 'Channel Manager', [
        'TravelLine',
        'Bnovo',
        'Контур.Отель',
        'WuBook',
        'Не используется',
      ], other: true),
      FormQuestion.many('crm', 'CRM или иной учёт', [
        'Excel / Google Таблицы',
        'Журнал',
        'Битрикс24',
        'amoCRM',
        '1С',
        'Не используется',
      ], other: true),
      FormQuestion.one('integr', 'Интеграция возможна', [
        'да', 'нет', 'нужно уточнить у разработчика или поставщика PMS',
      ]),
      FormQuestion.text('priceby', 'Кто обновляет цены',
          hint: 'ФИО, должность, телефон'),
      FormQuestion.text('availby', 'Кто обновляет наличие номеров',
          hint: 'ФИО, должность, телефон'),
      FormQuestion.one('freq', 'Как часто обновляются остатки',
          ['в реальном времени', 'ежедневно', 'по запросу', 'другое']),
      FormQuestion.text('stop', 'Стоп-продажи',
          hint: 'Кто и как закрывает даты, когда номеров нет'),
      FormQuestion.text('test', 'Тестовое бронирование',
          hint: 'Кто будет участвовать в тесте со стороны отеля'),
    ]),
    FormSection('Услуги и удобства', [
      FormQuestion.yesNoComment('services', 'Услуги', [
        'Завтрак', 'Ресторан или кафе', 'Wi-Fi', 'Парковка', 'Трансфер',
        'Прачечная', 'Конференц-зал', 'Доступная среда', 'Халяль-питание',
      ]),
    ]),
    FormSection('Контакты для работы', [
      FormQuestion.email('email', 'Электронная почта для уведомлений',
          hint: 'name@example.com'),
      FormQuestion.text('c1', 'Основной контакт',
          hint: 'ФИО, должность, телефон, WhatsApp, email'),
      FormQuestion.text('c2', 'Контакт по бронированиям',
          hint: 'ФИО, телефон, график связи'),
      FormQuestion.text('c3', 'Контакт бухгалтерии', hint: 'ФИО, телефон, email'),
      FormQuestion.many('notify', 'Канал уведомлений',
          ['кабинет VAYGO', 'WhatsApp', 'email', 'телефон']),
      FormQuestion.text('c4', 'Контакт по техническим вопросам',
          hint: 'ФИО, телефон, email'),
    ]),
    FormSection(companyCardTitle, [
      FormQuestion.text('legal', 'Юридическое название',
          hint: 'Наименование организации или ФИО предпринимателя'),
      FormQuestion.text('inn', 'ИНН'),
      FormQuestion.text('ogrn', 'ОГРН или ОГРНИП'),
      FormQuestion.text('tax', 'Система налогообложения'),
      FormQuestion.text('bank', 'Банковские реквизиты',
          hint: 'Расчётный счёт, банк, БИК, корреспондентский счёт'),
      FormQuestion.text('signer', 'Кто подписывает договор',
          hint: 'ФИО, должность, основание полномочий'),
      FormQuestion.text('right', 'Право на объект',
          hint: 'Собственность, аренда, управление, иное основание'),
      FormQuestion.text('classdoc', 'Документ о классификации',
          hint: 'Номер, дата, категория звёздности, срок действия'),
      FormQuestion.text('permits', 'Иные разрешительные документы',
          hint: 'Пожарная безопасность, санитарные документы, иные документы'),
    ]),
    FormSection('Что нужно приложить к анкете', [
      FormQuestion.yesNoComment('attach', 'Материалы', [
        'Реквизиты организации или ИП', 'Фото фасада и входа',
        'Фото ресепшена и общих зон', 'Фото каждого типа номера',
        'Фото санузлов', 'Фото завтрака, ресторана или кафе',
        'Логотип при наличии', 'Документ о классификации',
        'Подтверждение номера в реестре', 'Документы по объекту',
      ]),
    ]),
    FormSection('Дополнительная информация', [
      FormQuestion.longText('more', 'Дополнительная информация от представителя отеля'),
      FormQuestion.text('repname', 'ФИО представителя'),
      FormQuestion.text('reppos', 'Должность'),
      FormQuestion.text('repdate', 'Дата заполнения'),
    ]),
  ],
);

// ------------------------------------------------------------------
// Анкета подключения: раздел «Услуги»
// ------------------------------------------------------------------

const servicesForm = FormTemplate(
  id: 'services',
  name: 'Услуги',
  subtitle: 'Исполнитель и его услуги',
  docTitle: 'АНКЕТА ПОДКЛЮЧЕНИЯ. РАЗДЕЛ «УСЛУГИ»',
  docSubtitle: 'Для размещения исполнителя и его услуг в приложении VAYGO',
  intro:
      'Заполните сведения, отметьте подходящие варианты и приложите актуальный прайс.',
  titleKeys: ['name'],
  prefill: {'name': 'name', 'addr': 'address', 'phone': 'phone'},
  resultKey: 'status',
  footnote:
      'Указанные сведения используются для подготовки карточки и настройки услуг. Коммерческие и платёжные условия подключения определяются отдельно при заключении договора.',
  sections: [
    FormSection('Сведения о партнёре', [
      FormQuestion.text('name', 'Название компании / бренда или ФИО специалиста'),
      FormQuestion.text('city', 'Город / населённый пункт'),
      FormQuestion.text('contact', 'Контактное лицо'),
      FormQuestion.text('phone', 'Телефон для связи'),
      FormQuestion.email('email', 'Электронная почта для уведомлений',
          hint: 'name@example.com'),
      FormQuestion.text('site', 'Сайт / социальные сети'),
    ]),
    FormSection('Направления услуг', [
      FormQuestion.many('cats', 'Категории', [
        'Бытовые услуги',
        'Ремонт и мастера',
        'Фото и видео',
        'Клининг / уборка',
        'Обучение / репетиторство',
        'Недвижимость',
        'Юридические / консультационные',
        'IT / дизайн',
        'Мероприятия',
      ]),
      FormQuestion.longText('spec', 'Другие услуги / специализация'),
    ]),
    FormSection('География и формат работы', [
      FormQuestion.one('fmt', 'Формат',
          ['У клиента', 'В офисе / студии', 'Онлайн', 'Комбинированный']),
      FormQuestion.text('addr', 'Адрес оказания услуг (если есть)'),
      FormQuestion.text('area', 'Районы / населённые пункты выезда'),
      FormQuestion.text('hours', 'График работы / выходные'),
      FormQuestion.text('orderhours', 'Доступные часы приёма заказов'),
      FormQuestion.one('trip', 'Выезд платный', ['Нет', 'Да'],
          extraLabel: 'Стоимость / условия'),
    ]),
    FormSection('Каталог услуг и цены', [
      FormQuestion.grid('catalog', 'Основные услуги',
          ['Наименование услуги', 'Что входит / длительность', 'Цена, ₽']),
      FormQuestion.one('pricing', 'Как формируется цена?',
          ['Фиксированная', 'От указанной суммы', 'После оценки заявки']),
      FormQuestion.one('materials', 'Материалы / расходники',
          ['Включены', 'Оплачиваются отдельно', 'Не требуются']),
      FormQuestion.longText('options',
          'Дополнительные платные опции (срочность, выезд, материалы и др.)'),
    ], note: 'Если услуг больше пяти, приложите отдельный прайс со всеми позициями и ценами'),
    FormSection('Приём заявок и запись', [
      FormQuestion.one('order', 'Способ заказа', [
        'По записи на время',
        'Заявка с подтверждением',
        'По свободному графику',
      ]),
      FormQuestion.text('lead', 'Минимальный срок записи (часы / дни)'),
      FormQuestion.text('confirm', 'Среднее время подтверждения заявки'),
      FormQuestion.text('staff', 'Количество исполнителей / специалистов'),
      FormQuestion.text('par', 'Сколько заказов одновременно возможно'),
      FormQuestion.many('crm', 'CRM / система записи и учёта', [
        'YCLIENTS',
        'DIKIDI',
        'Битрикс24',
        'amoCRM',
        '1С',
        'Excel / Google Таблицы',
        'Не используется',
      ], other: true, accounting: true),
      FormQuestion.one('prepay', 'Предоплата',
          ['Не требуется', 'Требуется'],
          extraLabel: 'Условия предоплаты'),
      FormQuestion.one('resched', 'Перенос / отмена',
          ['Без ограничений', 'По правилам исполнителя']),
      FormQuestion.longText('rules',
          'Правила отмены, важные условия и ограничения оказания услуги'),
    ]),
    FormSection('Материалы для размещения', [
      FormQuestion.many('forcard', 'Для карточки', [
        'Логотип / фото профиля',
        'Фотографии работ',
        'Описание услуг',
        'Актуальный прайс',
        'Адрес и геолокация',
        'График работы',
      ]),
      FormQuestion.text('docs', 'Документы по деятельности',
          hint: 'Регистрационные сведения, разрешения, лицензии, если обязательны для услуги'),
      FormQuestion.text('portfolio', 'Где посмотреть примеры работ / портфолио'),
      FormQuestion.longText('before',
          'Что важно сообщить клиенту до заказа',
          hint: 'Ограничения, подготовка, гарантия, выезд и др.'),
    ]),
    FormSection('Готовность к подключению', [
      FormQuestion.text('resp', 'Ответственный за обработку заявок'),
      FormQuestion.text('respc', 'Контакт этого сотрудника'),
      FormQuestion.text('start', 'Планируемая дата начала работы в VAYGO'),
      FormQuestion.longText('wishes', 'Дополнительные пожелания партнёра'),
    ]),
    FormSection('Заполняет менеджер VAYGO', [
      FormQuestion.text('mgr', 'Менеджер / дата'),
      FormQuestion.one('status', 'Статус подключения',
          ['Готов к подключению', 'Требуется подготовка', 'Не готов']),
      FormQuestion.many('checked', 'Проверено',
          ['Контакты', 'Прайс', 'Фото / описание', 'Правовой статус']),
      FormQuestion.many('next', 'Следующий шаг', [
        'Договор',
        'Создать карточку',
        'Настроить услуги',
        'Тестовый заказ',
      ]),
      FormQuestion.longText('comment', 'Комментарий / ответственный / срок'),
    ]),
  ],
);

// ------------------------------------------------------------------
// Анкета ресторана / кафе
// ------------------------------------------------------------------

const restaurantForm = FormTemplate(
  id: 'restaurant',
  name: 'Ресторан / кафе',
  subtitle: 'Подключение заведения',
  docTitle: 'АНКЕТА ПОДКЛЮЧЕНИЯ РЕСТОРАНА',
  docSubtitle:
      'Заполняется представителем заведения совместно с менеджером VAYGO',
  intro:
      'Отметьте подходящие варианты и внесите данные в свободные поля. Для каждого филиала при отличиях заполните отдельную анкету.',
  titleKeys: ['name'],
  prefill: {'name': 'name', 'addr': 'address'},
  signatureLine: true,
  footnote:
      'Модель расчётов, состав чека и распределение обязанностей по фискализации определяются договором и платёжной схемой VAYGO.',
  sections: [
    FormSection('Сведения о заведении', [
      FormQuestion.text('name', 'Коммерческое название / вывеска'),
      FormQuestion.text('addr', 'Адрес заведения, этаж, ориентиры'),
      FormQuestion.text('geo', 'Ссылка на геолокацию'),
      FormQuestion.text('site', 'Сайт / социальные сети / онлайн-меню'),
      FormQuestion.text('boss', 'Контакт руководителя',
          hint: 'ФИО, телефон'),
      FormQuestion.text('contact', 'Ответственный за подключение',
          hint: 'ФИО, должность, телефон'),
      FormQuestion.email('email', 'Электронная почта для уведомлений',
          hint: 'name@example.com'),
      FormQuestion.one('format', 'Формат', [
        'ресторан',
        'кафе',
        'кофейня',
        'пекарня / кондитерская',
        'фастфуд',
        'столовая',
      ], other: true),
      FormQuestion.text('cuisine', 'Тип кухни / основные специализации'),
      FormQuestion.one('halal', 'Халяль', ['да', 'нет', 'частично']),
      FormQuestion.one('branches', 'Филиалы', ['один', 'несколько'],
          extraLabel: 'Сколько и где'),
    ]),
    FormSection('График и организация работы', [
      FormQuestion.text('hours', 'Режим работы заведения (по дням)'),
      FormQuestion.text('vhours', 'Часы приёма заказов через VAYGO'),
      FormQuestion.text('kitchen', 'Время закрытия кухни / последний заказ'),
      FormQuestion.text('holidays', 'Выходные, праздники, сезонные ограничения'),
      FormQuestion.many('receive', 'Способы получения',
          ['доставка VAYGO', 'самовывоз', 'предзаказ']),
      FormQuestion.text('check', 'Средний чек / заказов в день (примерно)'),
      FormQuestion.text('minorder', 'Минимальная сумма заказа (если есть)'),
    ]),
    FormSection('Доставка и самовывоз', [
      FormQuestion.text('handoff', 'Адрес и точное место выдачи курьеру'),
      FormQuestion.text('handby', 'Кто передаёт заказ курьеру',
          hint: 'Должность, телефон'),
      FormQuestion.text('problem', 'Контакт при задержке или проблеме с заказом'),
      FormQuestion.longText('cook', 'Сроки готовности',
          hint: 'Напитки / выпечка / холодные блюда / горячие блюда / крупные заказы'),
      FormQuestion.text('readyhow',
          'Как определяется и подтверждается время готовности'),
      FormQuestion.longText('owndel', 'Своя доставка',
          hint: 'Зоны, график, минимальный заказ, стоимость'),
      FormQuestion.text('dellimits', 'Ограничения доставки',
          hint: 'Блюда, радиус, время, погодные условия'),
      FormQuestion.many('pack', 'Упаковка', [
        'своя',
        'требуется согласование',
        'брендированная',
        'термоупаковка',
      ]),
      FormQuestion.text('kit', 'Кто комплектует заказ',
          hint: 'Приборы, салфетки, соусы, пломбы / маркировка'),
    ]),
    FormSection('Меню и контент', [
      FormQuestion.many('menufmt', 'Формат передачи меню',
          ['Excel', 'PDF', 'ссылка', 'фото', 'выгрузка из POS'],
          other: true),
      FormQuestion.one('dishphoto', 'Фото блюд',
          ['есть для всех', 'частично', 'нужна съёмка']),
      FormQuestion.many('cats', 'Категории', [
        'завтраки',
        'супы',
        'горячее',
        'салаты',
        'выпечка',
        'десерты',
        'напитки',
        'комбо',
        'детское',
      ]),
      FormQuestion.text('items', 'Сколько позиций в меню / сколько сезонных'),
      FormQuestion.text('priceby', 'Кто утверждает цены и изменения меню'),
      FormQuestion.text('stop', 'Кто обновляет стоп-лист и как часто'),
      FormQuestion.text('mods', 'Модификаторы',
          hint: 'Размер, добавки, соусы, острота'),
      FormQuestion.many('menuinfo', 'Что указано в меню', [
        'состав',
        'вес / объём',
        'аллергены',
        'КБЖУ',
        'пищевая ценность',
      ]),
      FormQuestion.longText('promo',
          'Специальные условия / акции / комбо / ограничения по составу'),
    ]),
    FormSection('Приём заказов и интеграция', [
      FormQuestion.many('orders', 'Как принимаются онлайн-заказы сейчас',
          ['касса / POS', 'планшет', 'телефон', 'мессенджер'],
          other: true),
      FormQuestion.many('pos', 'Система учёта / POS', [
        'iiko',
        'r_keeper',
        'Quick Resto',
        'Poster',
        'СБИС Presto',
        '1С: Общепит',
        'Frontol',
        'Эвотор',
        'Не используется',
      ], other: true, accounting: true),
      FormQuestion.text('posver', 'Поставщик и версия системы (если известно)'),
      FormQuestion.one('integr', 'Нужна интеграция',
          ['да', 'нет', 'требуется консультация']),
      FormQuestion.text('tech', 'Технический контакт / поставщик POS',
          hint: 'Телефон, email'),
      FormQuestion.text('who', 'Кто принимает и подтверждает заказы VAYGO'),
      FormQuestion.text('backup', 'Резервный сотрудник при отсутствии ответственного'),
      FormQuestion.text('device', 'Канал уведомлений / рабочее устройство / интернет'),
      FormQuestion.longText('cancel',
          'Порядок действий при отмене, замене блюда, отсутствии позиции'),
    ]),
    FormSection('Оплата, чеки, возвраты', [
      FormQuestion.text('kkt', 'ККТ / оператор фискальных данных / ответственное лицо'),
      FormQuestion.text('receipts',
          'Как сейчас оформляются чеки при доставке и самовывозе'),
      FormQuestion.text('acc', 'Контакт бухгалтерии и ответственного за сверки'),
      FormQuestion.longText('refund',
          'Порядок согласования возврата и компенсации по проблемным заказам'),
    ], note: 'Налоги и банковские реквизиты — в карточке предприятия'),
    FormSection('Качество и особые условия', [
      FormQuestion.text('claims', 'Кто рассматривает претензии клиентов',
          hint: 'Оперативный контакт'),
      FormQuestion.text('storage', 'Особенности хранения и перевозки блюд',
          hint: 'Температура, хрупкость и т. п.'),
      FormQuestion.text('restrict',
          'Ограничения по продаже отдельных товаров / обязательные документы'),
      FormQuestion.longText('more', 'Дополнительные условия, важные для запуска'),
    ]),
    FormSection('Перечень материалов', [
      FormQuestion.yesNoComment('attach', 'Материалы (Да — есть, Нет — нет)', [
        'Карточка предприятия и реквизиты',
        'Меню с актуальными ценами',
        'Фото блюд',
        'Логотип и обложка',
        'Фото фасада / входа',
        'График работы и контакты',
        'Документы / подтверждения по заявленным свойствам',
        'Данные POS и технический контакт',
        'Условия самовывоза / доставки',
      ]),
    ]),
    FormSection('Подключение и проверка готовности', [
      FormQuestion.one('astatus', 'Статус анкеты', ['первичная анкета', 'уточнение']),
      FormQuestion.one('stage', 'Текущий этап', [
        'данные собираются',
        'договор на согласовании',
        'подписан',
        'карточка',
        'меню',
        'обучение',
        'тест',
        'LIVE',
      ]),
      FormQuestion.text('train', 'Кто проходит обучение и участвует в тестовом заказе'),
      FormQuestion.text('date', 'Желаемая дата подключения / тестового заказа'),
      FormQuestion.text('mgr', 'Ответственный менеджер VAYGO и следующий шаг'),
      FormQuestion.longText('issues', 'Нерешённые вопросы, замечания и договорённости'),
      FormQuestion.text('repname', 'ФИО представителя / должность'),
      FormQuestion.text('repdate', 'Дата заполнения'),
    ]),
  ],
);

// ------------------------------------------------------------------
// Анкета аптеки
// ------------------------------------------------------------------

const pharmacyForm = FormTemplate(
  id: 'pharmacy',
  name: 'Аптека',
  subtitle: 'Подключение аптеки или аптечной сети',
  docTitle: 'АНКЕТА АПТЕЧНОГО ПАРТНЁРА',
  docSubtitle:
      'Для подключения аптеки или аптечной сети к мультисервисной платформе VAYGO',
  intro:
      'Условия VAYGO: комиссия с аптеки — 0%; подключение и ежемесячная плата — 0 ₽. Условия доставки и расчётов закрепляются договором.',
  titleKeys: ['name', 'legal'],
  prefill: {'name': 'name', 'addr': 'address', 'phone': 'phone'},
  cardAliases: {'qualdoc': 'lic'},
  sections: [
    FormSection('Сведения об аптеке', [
      FormQuestion.text('name', 'Торговое наименование'),
      FormQuestion.text('phone', 'Телефон аптеки'),
      FormQuestion.text('addr', 'Юридический адрес'),
      FormQuestion.text('site', 'Сайт / социальные сети'),
      FormQuestion.text('contact', 'Контактное лицо, должность'),
      FormQuestion.text('contactphone', 'Телефон контакта'),
      FormQuestion.email('email', 'Электронная почта для уведомлений',
          hint: 'name@example.com'),
      FormQuestion.one('format', 'Формат работы', ['Одна аптека', 'Сеть аптек']),
    ]),
    // Форма работы, налоги, подписант и право на помещение добавляются сами.
    // Документ о квалификации — фармлицензия (раздел «Лицензии и разрешения»).
    FormSection(companyCardTitle, [
      FormQuestion.text('legal', 'Полное наименование юрлица / ИП'),
      FormQuestion.text('inn', 'ИНН'),
      FormQuestion.text('kpp', 'КПП (если есть)'),
      FormQuestion.text('ogrn', 'ОГРН / ОГРНИП'),
      FormQuestion.text('payee', 'Получатель платежей (наименование)'),
      FormQuestion.text('account', 'Расчётный счёт'),
      FormQuestion.text('bank', 'Банк'),
      FormQuestion.text('bik', 'БИК'),
      FormQuestion.text('corr', 'Корреспондентский счёт'),
    ], note: companyCardNote),
    FormSection('Лицензии и разрешения', [
      FormQuestion.text('lic', 'Фармлицензия: номер, дата'),
      FormQuestion.text('licholder', 'Лицензиат / адрес(а) деятельности'),
      FormQuestion.one('rx', 'Разрешение Росздравнадзора на дистанционную торговлю лекарствами',
          ['Есть', 'Нет', 'В оформлении']),
      FormQuestion.text('rxnum', 'Номер / дата разрешения (если есть)'),
      FormQuestion.many('sell', 'Что планируется размещать в VAYGO', [
        'Безрецептурные лекарства', 'Аптечные товары (не лекарства)',
      ]),
    ], note:
        'Для дистанционной продажи лекарств нужны лицензия и разрешение Росздравнадзора. Рецептурные препараты и запрещённые категории в онлайн-заказ не включаются.'),
    FormSection('Точки выдачи и график', [
      FormQuestion.text('branches', 'Количество филиалов'),
      FormQuestion.longText('points', 'Адрес(а), ориентир, вход',
          hint: 'Для каждого филиала: адрес, ориентир, вход'),
      FormQuestion.text('hours', 'Режим работы / праздничные дни'),
      FormQuestion.text('branchphone', 'Контактный телефон филиала(ов)'),
    ], note:
        'Если филиалов несколько, приложите список адресов, режимов работы, телефонов и лицензированных мест деятельности.'),
    FormSection('Ассортимент и каталог', [
      FormQuestion.many('cats', 'Категории товаров', [
        'Лекарства без рецепта', 'Медицинские изделия', 'БАД', 'Косметика и уход',
      ]),
      FormQuestion.many('cats2', 'Дополнительные категории', [
        'Товары для детей', 'Гигиена', 'Прочее',
      ]),
      FormQuestion.text('catlimits', 'Прочие категории / ограничения'),
      FormQuestion.text('sku', 'Ориентировочное число SKU'),
      FormQuestion.many('catsrc', 'Источник каталога', [
        'Учётная система / API', 'Excel/CSV/XML', 'Ручная загрузка',
      ]),
      FormQuestion.text('priceby', 'Кто обновляет цены и остатки'),
      FormQuestion.one('stockfreq', 'Актуализация остатков',
          ['Автоматически', 'Несколько раз в день', 'Вручную']),
      FormQuestion.one('photo', 'Фото товаров и описания',
          ['Предоставляет аптека', 'Есть у поставщика', 'Нужна загрузка']),
      FormQuestion.one('marking', 'Есть учёт обязательной маркировки и МДЛП',
          ['Да', 'Нет', 'Не применяется']),
    ], note:
        'Заполняется ответственным сотрудником аптеки совместно с менеджером VAYGO.'),
    FormSection('Программы и интеграция', [
      FormQuestion.many('prog', 'Учётная / аптечная программа', [
        '1С: Розница. Аптека',
        'М-Аптека плюс',
        'Ф-Аптека',
        'Эприка',
        'Мегаптека',
        'СБИС',
        'Не используется',
      ], other: true, accounting: true),
      FormQuestion.text('progver', 'Версия программы / разработчик'),
      FormQuestion.one('connect', 'Способ подключения к VAYGO',
          ['API / интеграция', 'Через кабинет VAYGO', 'Пока не определено']),
      FormQuestion.text('techcontact', 'Технический контакт (ФИО, телефон)'),
      FormQuestion.text('techemail', 'Email технического специалиста',
          hint: 'name@example.com'),
      FormQuestion.many('sync', 'Что можно синхронизировать',
          ['Товары и цены', 'Остатки', 'Статусы заказов']),
      FormQuestion.longText('integlimits', 'Особенности интеграции / ограничения'),
    ]),
    FormSection('Приём, сборка и выдача заказов', [
      FormQuestion.text('acceptby', 'Кто принимает онлайн-заказы'),
      FormQuestion.text('confirmtime', 'Время подтверждения'),
      FormQuestion.text('assembletime', 'Время сборки'),
      FormQuestion.one('acceptmode', 'Приём заказов',
          ['В часы работы', 'Круглосуточно с обработкой в рабочее время']),
      FormQuestion.many('handover', 'Передача заказов',
          ['В кабинете VAYGO', 'В аптечной программе', 'Другое']),
      FormQuestion.one('replace', 'Замены отсутствующих товаров',
          ['Только после согласования с покупателем', 'Не допускаются']),
      FormQuestion.text('assemblecontact', 'Контакт ответственного за сборку'),
    ]),
    FormSection('Выдача и доставка', [
      FormQuestion.many('pickup', 'Доступные способы получения',
          ['Самовывоз', 'Доставка курьером (при соблюдении требований)']),
      FormQuestion.text('courieraddr', 'Адрес передачи заказов курьеру'),
      FormQuestion.text('couriertime', 'Время передачи заказов курьеру'),
      FormQuestion.one('temp', 'Нужен ли специальный температурный режим',
          ['Да', 'Нет', 'Для части позиций']),
      FormQuestion.text('tempgroups', 'Какие группы требуют спецусловий'),
      FormQuestion.one('packing',
          'Возможность обеспечить упаковку и условия транспортировки',
          ['Да', 'Нет', 'Нужна отдельная схема']),
      FormQuestion.text('deliverycontact', 'Контакт по вопросам выдачи / доставки'),
    ], note: 'Информация для запуска, договора и последующего сопровождения.'),
    FormSection('Финансовые и договорные сведения', [
      FormQuestion.one('payfreq', 'Предпочтительный график перечислений',
          ['Ежедневно', 'Раз в неделю', 'Два раза в месяц', 'Раз в месяц']),
      FormQuestion.text('accountant', 'Контакт бухгалтера / email'),
      FormQuestion.longText('cancelterms', 'Условия отмены / возврата заказа'),
    ], note:
        'Продажу товаров осуществляет аптека. Безналичная оплата, чеки, возвраты и перечисления средств оформляются в договоре и техническом регламенте.'),
    FormSection('Комплект документов и подтверждение', [
      FormQuestion.many('attach', 'Приложения к анкете', [
        'Карточка предприятия', 'Сведения о фармлицензии',
        'Разрешение на дистанционную торговлю (если есть)',
      ]),
      FormQuestion.many('extra', 'Дополнительные материалы', [
        'Список филиалов', 'Выгрузка каталога', 'Контакты IT-специалиста',
      ]),
      FormQuestion.text('respons', 'Ответственный за подключение'),
      FormQuestion.text('filldate', 'Дата заполнения'),
      FormQuestion.text('sign', 'Подпись / ФИО'),
    ]),
    FormSection('Служебная отметка VAYGO', [
      FormQuestion.many('mark', 'Отметка', [
        'Анкета принята', 'Документы проверены',
        'Интеграция согласована', 'Тестовый заказ выполнен',
      ]),
    ], note: 'Заполняет менеджер VAYGO'),
  ],
);

// ------------------------------------------------------------------
// Анкета цветочного магазина
// ------------------------------------------------------------------

const flowerForm = FormTemplate(
  id: 'flower',
  name: 'Цветочный магазин',
  subtitle: 'Подключение цветочного магазина или салона',
  docTitle: 'АНКЕТА ЦВЕТОЧНОГО МАГАЗИНА',
  docSubtitle: 'Для подключения магазина к приложению VAYGO',
  intro:
      'Заполните доступные сведения; отсутствующие данные можно уточнить с менеджером.',
  footnote:
      'Анкета используется для подготовки подключения. Комиссия, сроки выплат, порядок возвратов и иные обязательства определяются отдельным соглашением сторон.',
  titleKeys: ['name', 'legal'],
  prefill: {'name': 'name', 'addr': 'address', 'phone': 'phone'},
  // форма деятельности хранится под ключом 'form' (как в первых анкетах)
  cardAliases: {bizFormKey: 'form'},
  sections: [
    FormSection('Сведения о магазине', [
      FormQuestion.text('name', 'Торговое название магазина'),
      FormQuestion.text('addr', 'Фактический адрес магазина'),
      FormQuestion.text('points', 'Количество торговых точек'),
      FormQuestion.text('contact', 'Контактное лицо и должность'),
      FormQuestion.text('phone', 'Контактный телефон / WhatsApp'),
      FormQuestion.email('email', 'Электронная почта для уведомлений',
          hint: 'name@example.com'),
      FormQuestion.text('site', 'Сайт / социальные сети'),
    ]),
    // Подписант, право на помещение и документ о квалификации добавляются сами.
    FormSection(companyCardTitle, [
      FormQuestion.one('form', 'Форма работы с VAYGO',
          ['ООО', 'ИП', 'Самозанятый', 'Физическое лицо']),
      FormQuestion.text('legal', 'Юридическое наименование / Ф. И. О.'),
      FormQuestion.text('inn', 'ИНН'),
      FormQuestion.text('ogrn', 'ОГРН / ОГРНИП (если есть)'),
      FormQuestion.text('tax', 'Применяемая система налогообложения'),
      FormQuestion.text('vat', 'Ставка НДС / основание без НДС'),
      FormQuestion.text('bank', 'Банк и получатель платежей'),
      FormQuestion.text('account', 'Расчётный счёт / реквизиты (можно приложить)'),
    ], note: companyCardNote),
    FormSection('График и возможности', [
      FormQuestion.text('hours', 'Режим работы по дням недели'),
      FormQuestion.one('r24', 'Работа круглосуточно', ['Да', 'Нет']),
      FormQuestion.one('preorder', 'Приём заказов на будущую дату / время',
          ['Да', 'Нет']),
      FormQuestion.one('urgent', 'Возможен срочный заказ', ['Да', 'Нет']),
      FormQuestion.text('assemblemin', 'Минимальное время сборки букета',
          hint: 'в минутах'),
      FormQuestion.text('holidays', 'Работа в праздничные дни / особенности'),
    ]),
    FormSection('Ассортимент', [
      FormQuestion.many('cats', 'Категории товаров (отметьте все подходящие)', [
        'Готовые букеты', 'Авторские букеты', 'Цветы поштучно',
        'Композиции в корзинах', 'Цветы в коробках', 'Свадебная флористика',
        'Комнатные растения', 'Искусственные цветы', 'Воздушные шары',
        'Мягкие игрушки', 'Открытки', 'Подарочные наборы',
      ]),
      FormQuestion.text('othercats', 'Другие категории товаров'),
      FormQuestion.text('skus', 'Приблизительное число позиций'),
      FormQuestion.text('minorder', 'Минимальная сумма заказа', hint: '₽'),
      FormQuestion.text('avgcheck', 'Средний чек', hint: '₽'),
      FormQuestion.one('custom', 'Сборка букета по индивидуальному запросу',
          ['Да', 'Нет']),
      FormQuestion.one('colorchoice', 'Выбор клиентом цвета / количества цветов',
          ['Да', 'Нет']),
      FormQuestion.text('extras', 'Дополнительные услуги (упаковка и др.)'),
    ]),
    FormSection('Цены и обработка заказов', [
      FormQuestion.one('seasonal', 'Цены меняются по сезону / к праздникам',
          ['Да', 'Нет']),
      FormQuestion.text('updfreq', 'Как часто обновляется ассортимент'),
      FormQuestion.text('priceresp', 'Ответственный за цены и наличие в VAYGO'),
      FormQuestion.one('replace',
          'Замена цветов при отсутствии согласовывается с клиентом', ['Да', 'Нет']),
      FormQuestion.one('photoprev', 'Фото готового букета клиенту до отправки',
          ['Да', 'Нет']),
      FormQuestion.one('cardtext', 'Принимаете ли заказы с текстом открытки',
          ['Да', 'Нет']),
      FormQuestion.text('confirmmin', 'Максимальное время подтверждения заказа',
          hint: 'в минутах'),
      FormQuestion.text('confirmphone', 'Телефон для оперативного подтверждения заказов'),
    ]),
    FormSection('Получение заказа и доставка', [
      FormQuestion.many('pickup', 'Способы получения заказа', [
        'Самовывоз', 'Собственная доставка', 'Курьер VAYGO (после согласования)',
      ]),
      FormQuestion.text('pickaddr', 'Адрес / точка самовывоза'),
      FormQuestion.text('zone', 'Зона собственной доставки'),
      FormQuestion.text('delcost', 'Стоимость собственной доставки', hint: '₽'),
      FormQuestion.one('freedel', 'Бесплатная доставка от суммы заказа',
          ['Да', 'Нет']),
      FormQuestion.text('freefrom', 'При наличии: от какой суммы', hint: '₽'),
      FormQuestion.text('deltime', 'Обычное время доставки', hint: 'в минутах'),
      FormQuestion.one('timedel', 'Доставка к указанному времени', ['Да', 'Нет']),
      FormQuestion.one('anon', 'Анонимная доставка (без имени отправителя)',
          ['Да', 'Нет']),
      FormQuestion.one('surprise', 'Доставка-сюрприз получателю', ['Да', 'Нет']),
      FormQuestion.longText('limits', 'Ограничения при доставке / особые условия'),
    ]),
    FormSection('Каталог и учёт товаров', [
      FormQuestion.one('catalog', 'Есть действующий электронный каталог',
          ['Да', 'Нет']),
      FormQuestion.many('catformat', 'Формат товарного каталога',
          ['Excel', '1С', 'МойСклад', 'Другое']),
      FormQuestion.many('system', 'Система учёта', [
        'Posiflora',
        '1С',
        'МойСклад',
        'Эвотор',
        'Контур.Маркет',
        'Excel / Google Таблицы',
        'Не используется',
      ], other: true, accounting: true),
      FormQuestion.one('photos', 'Есть качественные фотографии товаров',
          ['Да', 'Частично', 'Нет']),
      FormQuestion.text('photoswho', 'Кто предоставит фото, названия и описания'),
      FormQuestion.text('catupd', 'Кто будет обновлять каталог в VAYGO'),
      FormQuestion.one('photouse',
          'Разрешаете использование предоставленных фото и описаний в карточках товаров VAYGO',
          ['Да', 'Требует согласования']),
    ]),
    FormSection('Расчёты и коммерческие условия', [
      FormQuestion.one('payfreq', 'Предпочтительная периодичность выплат', [
        'Ежедневно', 'Раз в неделю', 'Раз в две недели', 'Раз в месяц',
        'По согласованию',
      ]),
      FormQuestion.text('fee', 'Предполагаемая комиссия VAYGO',
          hint: '% (согласовывается)'),
      FormQuestion.one('refund',
          'Согласование отмены / возврата через ответственного', ['Да', 'Нет']),
      FormQuestion.text('refundresp', 'Ответственный по вопросам возвратов'),
    ]),
    FormSection('Организация подключения', [
      FormQuestion.text('techcontact', 'Контакт для технического подключения'),
      FormQuestion.text('notifyphone', 'Номер для рабочих уведомлений'),
      FormQuestion.one('training', 'Понадобится обучение работе с заказами',
          ['Да', 'Нет']),
      FormQuestion.one('catready', 'Готовность каталога',
          ['Готов', 'Нужна помощь', 'В работе']),
      FormQuestion.text('startdate', 'Желаемая дата начала приёма заказов'),
      FormQuestion.longText('comment', 'Комментарий / особые пожелания'),
      FormQuestion.many('handed', 'Что передано менеджеру VAYGO', [
        'Реквизиты', 'Меню / прайс', 'Фотографии', 'График работы',
        'Контакты ответственного',
      ]),
      FormQuestion.text('filldate', 'Дата заполнения'),
      FormQuestion.text('manager', 'Менеджер VAYGO'),
      FormQuestion.text('sign', 'Подпись представителя магазина'),
    ]),
  ],
);

/// Все типы анкет. Чтобы добавить новый тип: описать шаблон выше и дописать
/// его сюда. Почта, карточка предприятия (с формой работы: ИП, самозанятый,
/// ООО, физлицо) и система учёта добавятся сами, если их нет в шаблоне.
final formTemplates = <FormTemplate>[
  groceryForm,
  hotelForm,
  pharmacyForm,
  flowerForm,
  servicesForm,
  restaurantForm,
]
    .map((t) => t.withStandardFields())
    .toList();

FormTemplate? templateById(String id) {
  for (final t in formTemplates) {
    if (t.id == id) return t;
  }
  return null;
}
