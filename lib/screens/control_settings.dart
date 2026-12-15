import 'package:flutter/material.dart';
import '../core/control_rules.dart';
import 'package:flutter/services.dart';
import '../core/owner_theme.dart';

class ControlSettings extends StatefulWidget {
  const ControlSettings(
      {super.key,
      required this.name,
      required this.types,
      required this.labels,
      required this.initial,
      required this.save});
  final String name;
  final List<String> types, labels;
  final Map<String, dynamic> initial;
  final Future<void> Function(Map<String, dynamic>) save;
  @override
  State<ControlSettings> createState() => _ControlSettingsState();
}

class _ControlSettingsState extends State<ControlSettings> {
  late final options = Map<String, dynamic>.from(widget.initial['rules']);
  final form = GlobalKey<FormState>();
  late String type = widget.initial['type'], zone = widget.initial['zone'];
  late bool active = widget.initial['enabled'];
  late final values = List<int>.from(widget.initial['limits']);
  late final rules = [
    for (final r in widget.initial['categories']) Map<String, dynamic>.from(r)
  ];
  bool busy = false;
  String? error;

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.save({
        'type': type,
        'zone': zone.trim(),
        'limits': values,
        'enabled': active,
        'rules': options,
        'categories': rules
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e.toString();
        });
      }
    }
  }

  Widget panel(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Material(
            color: OwnerPalette.surface(context),
            borderRadius: BorderRadius.circular(18),
            child: Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children)))
      ]));

  Widget percent(int value, ValueChanged<int> change,
          {int max = 100, String? label}) =>
      SizedBox(
          width: 88,
          child: TextFormField(
              initialValue: value.toString(),
              keyboardType: TextInputType.number,
              textAlign: TextAlign.center,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(3)
              ],
              decoration: InputDecoration(
                  suffixText: '%',
                  hintText: label,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 12)),
              validator: (v) {
                final n = int.tryParse(v ?? '') ?? 0;
                return n < 1 || n > max ? '1–$max' : null;
              },
              onChanged: (s) => change(int.tryParse(s) ?? 0)));

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(
        fontSize: 13, height: 1.4, color: OwnerPalette.muted(context));
    return Scaffold(
        appBar: AppBar(
            title: const Text('Настройки контроля',
                style: TextStyle(fontSize: 18))),
        body: SafeArea(
            child: Column(children: [
          Expanded(
              child: AbsorbPointer(
                  absorbing: busy,
                  child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                      child: Form(
                          key: form,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                panel(widget.name, [
                                  SwitchListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text('Фоновый контроль',
                                          style: TextStyle(
                                              fontWeight: FontWeight.w600)),
                                      value: active,
                                      onChanged: (v) =>
                                          setState(() => active = v)),
                                  Text(
                                      'Проверки выполняются примерно раз в 15 минут. Для push включите уведомления в профиле.',
                                      style: small),
                                  const SizedBox(height: 18),
                                  DropdownButtonFormField<String>(
                                      initialValue: type,
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                          labelText: 'Формат заведения'),
                                      items: [
                                        for (final t in widget.types)
                                          DropdownMenuItem(
                                              value: t,
                                              child: Text(t,
                                                  overflow:
                                                      TextOverflow.ellipsis))
                                      ],
                                      onChanged: (v) =>
                                          setState(() => type = v ?? type)),
                                  const SizedBox(height: 16),
                                  TextFormField(
                                      initialValue: zone,
                                      decoration: const InputDecoration(
                                          labelText: 'Часовой пояс',
                                          hintText: 'Asia/Baku'),
                                      validator: (s) =>
                                          s == null || s.trim().isEmpty
                                              ? 'Укажите часовой пояс'
                                              : null,
                                      onChanged: (v) => zone = v),
                                ]),
                                panel('Пороги срабатывания', [
                                  for (final i in [0, 3, 1, 2]) ...[
                                    if (i != 0) const Divider(height: 20),
                                    Row(children: [
                                      Expanded(
                                          child: Text(widget.labels[i],
                                              style: const TextStyle(
                                                  fontSize: 15,
                                                  fontWeight:
                                                      FontWeight.w500))),
                                      const SizedBox(width: 10),
                                      percent(values[i], (n) => values[i] = n,
                                          max: i == 0 ? 500 : 100)
                                    ])
                                  ],
                                ]),
                                panel('Настройка через чат AI',
                                    [const Text(controlExamples)]),
                                panel('Ежедневная сводка', [
                                  SwitchListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text('Итоги дня'),
                                      subtitle: const Text(
                                          'При включённом фоновом контроле'),
                                      value: options['digest'],
                                      onChanged: (v) => setState(
                                          () => options['digest'] = v)),
                                  if (options['digest'] == true)
                                    DropdownButtonFormField<int>(
                                        initialValue: options['hour'],
                                        decoration: const InputDecoration(
                                            labelText: 'По времени ресторана'),
                                        items: [
                                          for (int i = 0; i < 24; i++)
                                            DropdownMenuItem(
                                                value: i,
                                                child: Text(
                                                    '${i.toString().padLeft(2, '0')}:00'))
                                        ],
                                        onChanged: (v) => options['hour'] = v),
                                ]),
                                panel('Склад и касса', [
                                  for (final spec in [
                                    (
                                      'writeoff',
                                      'Списания от выручки, %',
                                      1,
                                      100
                                    ),
                                    (
                                      'shortage',
                                      'Недостача за 7 дней, сумма',
                                      0,
                                      1000000
                                    ),
                                    (
                                      'cash',
                                      'Операций одного типа в день',
                                      1,
                                      500
                                    )
                                  ])
                                    Padding(
                                        padding: const EdgeInsets.symmetric(
                                            vertical: 9),
                                        child: TextFormField(
                                            initialValue:
                                                options[spec.$1].toString(),
                                            keyboardType: TextInputType.number,
                                            inputFormatters: [
                                              FilteringTextInputFormatter
                                                  .digitsOnly
                                            ],
                                            decoration: InputDecoration(
                                                labelText: spec.$2),
                                            onChanged: (v) => options[spec.$1] =
                                                int.tryParse(v),
                                            validator: (v) {
                                              final n =
                                                  int.tryParse(v ?? '') ?? -1;
                                              return n < spec.$3 || n > spec.$4
                                                  ? 'От ${spec.$3} до ${spec.$4}'
                                                  : null;
                                            }))
                                ]),
                                panel('Себестоимость по категориям', [
                                  if (type != 'Без шаблона')
                                    Wrap(spacing: 6, children: [
                                      for (final name
                                          in (const <String, List<String>>{
                                                'Бургерная': [
                                                  'Бургеры',
                                                  'Гарниры',
                                                  'Напитки'
                                                ],
                                                'Кофейня': [
                                                  'Кофе',
                                                  'Десерты',
                                                  'Напитки'
                                                ],
                                                'Пиццерия': [
                                                  'Пицца',
                                                  'Паста',
                                                  'Напитки'
                                                ],
                                                'Кондитерская': [
                                                  'Торты',
                                                  'Десерты'
                                                ],
                                                'Паб': ['Пиво', 'Закуски'],
                                                'Бар': ['Коктейли', 'Напитки'],
                                                'Суши-бар': ['Роллы', 'Суши'],
                                                'Fast Food': [
                                                  'Сэндвичи',
                                                  'Напитки'
                                                ],
                                                'Национальная кухня': [
                                                  'Кебабы',
                                                  'Супы',
                                                  'Напитки'
                                                ],
                                              }[type] ??
                                              [
                                                'Основные блюда',
                                                'Напитки',
                                                'Десерты'
                                              ]))
                                        if (!rules
                                            .any((e) => e['name'] == name))
                                          ActionChip(
                                              label: Text('+ $name'),
                                              onPressed: rules.length >= 40
                                                  ? null
                                                  : () => setState(() => rules
                                                          .add({
                                                        'name': name,
                                                        'limit': values[3]
                                                      })))
                                    ]),
                                  Text(
                                      'Укажите название из меню. Для остальных блюд действует общий лимит.',
                                      style: small),
                                  for (final r in rules)
                                    Padding(
                                        key: ObjectKey(r),
                                        padding: const EdgeInsets.only(top: 14),
                                        child: Row(children: [
                                          Expanded(
                                              child: TextFormField(
                                                  initialValue: r['name'],
                                                  decoration:
                                                      const InputDecoration(
                                                          labelText:
                                                              'Категория',
                                                          hintText: 'Бургеры'),
                                                  onChanged: (v) =>
                                                      r['name'] = v.trim(),
                                                  validator: (v) {
                                                    final name = (v ?? '')
                                                        .trim()
                                                        .toLowerCase();
                                                    if (name.isEmpty) {
                                                      return 'Введите название';
                                                    }
                                                    if (name.length > 100) {
                                                      return 'До 100 символов';
                                                    }
                                                    return rules.any((e) =>
                                                            e != r &&
                                                            e['name']
                                                                    .toString()
                                                                    .toLowerCase() ==
                                                                name)
                                                        ? 'Уже добавлено'
                                                        : null;
                                                  })),
                                          const SizedBox(width: 8),
                                          percent(r['limit'],
                                              (n) => r['limit'] = n),
                                          IconButton(
                                              onPressed: () => setState(
                                                  () => rules.remove(r)),
                                              tooltip: 'Удалить категорию',
                                              icon: const Icon(
                                                  Icons.remove_circle_outline))
                                        ])),
                                  const SizedBox(height: 10),
                                  OutlinedButton.icon(
                                      icon: const Icon(Icons.add),
                                      label: const Text('Добавить категорию'),
                                      onPressed: rules.length >= 40
                                          ? null
                                          : () => setState(() => rules.add({
                                                'name': '',
                                                'limit': values[3]
                                              }))),
                                ])
                              ]))))),
          Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (error != null)
                      Text(error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                    FilledButton(
                        onPressed: busy ? null : submit,
                        child:
                            Text(busy ? 'Сохраняем…' : 'Сохранить настройки'))
                  ]))
        ])));
  }
}
