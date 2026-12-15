import 'package:flutter/material.dart';
import 'owner_backend.dart';

const controlDefaults = <String, dynamic>{
  'writeoff': 2,
  'cash': 5,
  'shortage': 0,
  'digest': true,
  'hour': 9
};
const controlEndpoint = '/api/mobile/v1/control';
const controlExamples =
    'Напишите, например, «Установи рост закупочных цен 10%», «Лимит себестоимости Бургеры 35%» или «Сводка в 09:00».';

class ControlChange {
  final String title;
  final Map<String, dynamic> settings;
  const ControlChange(this.title, this.settings);
}

ControlChange? parseControlCommand(String message, Map? saved) {
  final input = message
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'[.!]$'), '');
  final s = <String, dynamic>{
    'type': 'Без шаблона',
    'zone': 'Asia/Baku',
    'enabled': false,
    ...?saved?.cast<String, dynamic>()
  };
  final limits = List<int>.from(saved?['limits'] ?? [10, 15, 10, 35]);
  final rules = {
    ...controlDefaults,
    ...?(saved?['rules'] as Map?)?.cast<String, dynamic>()
  };
  final categories = [
    for (final c in saved?['categories'] ?? []) Map<String, dynamic>.from(c)
  ];
  s.addAll({'limits': limits, 'rules': rules, 'categories': categories});
  RegExpMatch? match(String exp) =>
      RegExp('^(?:установи |поставь |задай |измени |правило |контроль )?$exp\$',
              caseSensitive: false)
          .firstMatch(input);
  final enabled =
      match(r'(включи|выключи|отключи) (?:фоновый )?(?:мониторинг|контроль)');
  if (enabled != null) {
    s['enabled'] = enabled[1]!.toLowerCase() == 'включи';
    return ControlChange(
        s['enabled']
            ? 'Включить фоновый контроль'
            : 'Выключить фоновый контроль',
        s);
  }
  final time = match(
      r'(?:ежедневная |присылай |отправляй )?сводк[ау] в (\d{1,2})(?::00)?');
  if (time != null && int.parse(time[1]!) < 24) {
    rules['hour'] = int.parse(time[1]!);
    rules['digest'] = true;
    return ControlChange("Ежедневная сводка в ${time[1]}:00 · ${s['zone']}", s);
  }
  final threshold = match(
      r'(?:лимит |порог )?(рост закупочных цен|закупки|падение выручки|падение среднего чека|себестоимость|себестоимости|списания|списаний|недостачи|касса)(?: на| до| =)? (\d{1,7})\s*(%|₼|манат|операций)?');
  if (threshold != null) {
    final value = int.parse(threshold[2]!);
    final spec = const {
      'рост закупочных цен': 0,
      'закупки': 0,
      'падение выручки': 1,
      'падение среднего чека': 2,
      'себестоимость': 3,
      'себестоимости': 3,
      'списания': 'writeoff',
      'списаний': 'writeoff',
      'недостачи': 'shortage',
      'касса': 'cash'
    }[threshold[1]!.toLowerCase()]!;
    final max = spec == 'shortage'
        ? 1000000
        : spec == 'cash' || spec == 0
            ? 500
            : 100;
    final unit = threshold[3]?.toLowerCase();
    final suffix = spec == 'shortage'
        ? ' ₼'
        : spec == 'cash'
            ? ' операций'
            : '%';
    if (value > max ||
        value < 1 && spec != 'shortage' ||
        unit != null &&
            unit != suffix.trim() &&
            !(spec == 'shortage' && unit == 'манат')) {
      return null;
    }
    final old = spec is int ? limits[spec] : rules[spec];
    if (spec is int) {
      limits[spec] = value;
    } else {
      rules[spec as String] = value;
    }
    return ControlChange('${threshold[1]} · $old$suffix → $value$suffix', s);
  }
  final category = match(
      r'(?:лимит )?себестоимост[ьи] (?:категории )?([^%=\d]{1,60}) (\d{1,3})\s*%');
  if (category != null) {
    final name = category[1]!.trim(), value = int.parse(category[2]!);
    if (value == 0 ||
        value > 100 ||
        ['до', 'на'].contains(name.toLowerCase())) {
      return null;
    }
    final index = categories.indexWhere(
        (e) => e['name'].toString().toLowerCase() == name.toLowerCase());
    final old = index < 0 ? limits[3] : categories[index]['limit'];
    if (index < 0) {
      categories.add({'name': name, 'limit': value});
    } else {
      categories[index]['limit'] = value;
    }
    return ControlChange('Себестоимость · $name · $old% → $value%', s);
  }
  return null;
}

Future<String?> confirmControlCommand(BuildContext context, String message,
    String workspace, String id, String name, bool Function() current) async {
  final data = await OwnerBackend.getJson(controlEndpoint,
      workspaceId: workspace, departmentIds: [id]);
  if (!context.mounted || !current()) return null;
  final proposal = parseControlCommand(message, data['settings']);
  if (proposal == null) return controlExamples;
  final active = proposal.settings['enabled'] == true;
  final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
              title: const Text('Изменить правило?'),
              content: Text(
                  '$name\n\n${proposal.title}\n\nФоновый контроль: ${active ? "включён" : "выключен"}.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Отмена')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Применить'))
              ]));
  if (!current() || !context.mounted) return null;
  if (ok != true) return 'Настройки остались прежними.';
  await OwnerBackend.postJson(controlEndpoint,
      workspaceId: workspace,
      departmentIds: [id],
      payload: {'version': data['version'], 'settings': proposal.settings},
      timeoutMessage: 'Откройте Контроль, чтобы проверить сохранение.');
  return 'Сохранено для $name. ${proposal.title}.${active ? "" : " Фоновый контроль выключен."}';
}
