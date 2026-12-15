import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/owner_backend.dart';
import '../core/owner_state.dart';

List<String> salesReview(Map data, int revenueLimit, int checkLimit) {
  final metrics = data['metrics'] as Map?;
  double? value(String metric, String period) {
    final group = metrics?[metric] as Map?;
    if (group?['comparableCount'] != 1) return null;
    return ((group?['total'] as Map?)?[period] as num?)?.toDouble();
  }

  double? average(String period) {
    final count = value('checks', period), money = value('revenue', period);
    return count == null || count <= 0 || money == null ? null : money / count;
  }

  String describe(String name, double? current, double? previous, int limit) {
    if (current == null || previous == null || previous <= 0) {
      return '$name • нет сопоставимых данных';
    }
    final change = (current / previous - 1) * 100;
    final flag = change < -limit - 1e-8 ? '↓ Выше порога падения. ' : '';
    return '$flag$name  ${previous.toStringAsFixed(2)} → ${current.toStringAsFixed(2)} (${change.toStringAsFixed(1)}%)';
  }

  return [
    describe('Выручка', value('revenue', 'current'),
        value('revenue', 'comparison'), revenueLimit),
    describe(
        'Средний чек', average('current'), average('comparison'), checkLimit)
  ];
}

class OwnerControl extends StatefulWidget {
  const OwnerControl(
      {super.key,
      required this.workspace,
      required this.restaurant,
      required this.name});
  final String workspace, restaurant, name;
  @override
  State<OwnerControl> createState() => _OwnerControlState();
}

class _OwnerControlState extends State<OwnerControl> {
  static const types = [
    'Без шаблона',
    'Национальная кухня',
    'Европейская кухня',
    'Смешанная кухня',
    'Бургерная',
    'Пиццерия',
    'Кофейня',
    'Кондитерская',
    'Суши-бар',
    'Паб',
    'Бар',
    'Fast Food',
    'Fine Dining',
    'Столовая',
    'Dark Kitchen',
    'Другое'
  ];
  static const labels = [
    'Рост закупочной цены',
    'Падение выручки',
    'Падение среднего чека',
    'Лимит себестоимости'
  ];
  final limits = [10, 15, 10, 35];
  bool enabled = false;
  String zone = 'Asia/Baku';
  String categories = '';
  int? version;
  String? lastRun;
  static const controlPath = '/api/mobile/v1/control';
  String type = types.first;
  late final String prefKey;

  bool loading = false;
  String? warning;
  List<String>? sales;
  Map? purchases;
  String? purchaseError, salesError;
  String today = '', yesterday = '', week = '';
  Map? stock;
  String? stockError;
  @override
  void initState() {
    super.initState();
    prefKey = jsonEncode([
      'control1',
      OwnerBackend.apiBase,
      OwnerBackend.client.auth.currentUser?.id,
      widget.workspace,
      widget.restaurant
    ]);
    init();
  }

  Future<void> init() async {
    try {
      final store = await SharedPreferences.getInstance();
      if (!mounted) return;

      final saved = store.getStringList(prefKey);
      if (saved != null && saved.length == 4 && types.contains(saved.first)) {
        type = saved.first;
        for (var i = 0; i < 3; i++) {
          limits[i] = int.parse(saved[i + 1]);
        }
      }
    } catch (_) {
      warning = 'Настройки устройства недоступны.';
    }
    await sync();
    if (mounted) run();
  }

  Future<void> sync() async {
    try {
      final data = await OwnerBackend.getJson(controlPath,
          workspaceId: widget.workspace,
          departmentIds: [widget.restaurant],
          retryTransient: false);
      if (!mounted) return;
      final cfg = data['settings'] as Map?;
      if (cfg != null) {
        limits.setAll(0, (cfg['limits'] as List).cast<int>());
        type = types.contains(cfg['type']) ? cfg['type'] : types.first;
        enabled = cfg['enabled'] == true;
        zone = cfg['zone'];
        categories = (cfg['categories'] as List)
            .map((v) => "${v['name']} = ${v['limit']}")
            .join('\n');
      }
      version = data['version'] as int;
      final checked = data['checked'] as int?;
      final summary = data['summary'] as Map?;
      final status = const {
        'sent': 'push отправлен',
        'quiet': 'без сигналов',
        'failed': 'ошибка отправки',
        'noDevice': 'нет устройства',
        'unconfigured': 'push не настроен',
        'duplicate': 'уже отправлено'
      }[summary?['delivery']];
      lastRun = checked == null
          ? null
          : '${DateTime.fromMillisecondsSinceEpoch(checked).toString().substring(0, 16)} · ${data['failure'] != null ? 'ошибка проверки' : status ?? 'проверено'}${summary?['partial'] == true ? ' · неполные данные' : ''}';
      warning = null;
    } catch (_) {
      version = null;
      warning =
          'Серверные настройки недоступны. Статус мониторинга неизвестен.';
    }
  }

  Future<void> run() async {
    if (loading) return;
    final now = DateTime.now();
    String day(int ago) =>
        OwnerState.formatDate(DateTime(now.year, now.month, now.day - ago));
    setState(() {
      today = day(0);
      yesterday = day(1);
      week = day(8);
      loading = true;
      purchases = null;
      stock = null;
      stockError = null;
      sales = null;
      purchaseError = null;
      salesError = null;
    });
    Future<void> read(bool prices) async {
      try {
        final result = await OwnerBackend.getJson(
            prices ? '/api/mobile/v1/purchase-review' : '/api/mobile/v1/lfl',
            workspaceId: widget.workspace,
            departmentIds: [widget.restaurant],
            retryTransient: false,
            timeout: const Duration(seconds: 115),
            streamReport: !prices,
            query: prices
                ? {'day': today, 'limit': limits.first.toString()}
                : {
                    'from': yesterday,
                    'to': yesterday,
                    'compareFrom': week,
                    'compareTo': week
                  });
        if (!mounted) return;
        if (prices && result['alerts'] is! List) throw const FormatException();
        setState(() {
          if (prices) {
            purchases = result;
          } else {
            sales = salesReview(result, limits[1], limits[2]);
          }
        });
      } catch (e) {
        if (!mounted) return;
        final message = ownerErrorMessage(
            e, 'Данные недоступны. Повторите проверку позже.');
        setState(() {
          if (prices) {
            purchaseError = message;
          } else {
            salesError = message;
          }
        });
      }
    }

    Future<void> readStock() async {
      try {
        final result = await OwnerBackend.getJson('/api/mobile/v1/alerts',
            workspaceId: widget.workspace,
            departmentIds: [widget.restaurant],
            query: {'date': today},
            retryTransient: false);
        if (result['rows'] is! List) throw const FormatException();
        if (mounted) setState(() => stock = result);
      } catch (e) {
        if (mounted) {
          setState(
              () => stockError = ownerErrorMessage(e, 'Остатки недоступны.'));
        }
      }
    }

    await Future.wait([read(true), read(false), readStock()]);
    if (mounted) setState(() => loading = false);
  }

  Future<void> configure() async {
    final form = GlobalKey<FormState>();
    var choice = type;
    var active = enabled;
    var tz = zone;
    var rules = <Map<String, dynamic>>[];
    final values = [...limits];
    final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Настройки ресторана'),
                content: SingleChildScrollView(
                    child: Form(
                        key: form,
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                          DropdownButtonFormField<String>(
                              initialValue: type,
                              isExpanded: true,
                              decoration:
                                  const InputDecoration(labelText: 'Формат'),
                              items: [
                                for (final t in types)
                                  DropdownMenuItem(value: t, child: Text(t))
                              ],
                              onChanged: (v) => choice = v!),
                          for (var i = 0; i < values.length; i++)
                            TextFormField(
                                initialValue: values[i].toString(),
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                    labelText: labels[i], suffixText: '%'),
                                validator: (v) {
                                  final n = int.tryParse(v ?? '') ?? 0;
                                  final max = i == 0 ? 500 : 100;
                                  return n < 1 || n > max
                                      ? 'От 1 до $max'
                                      : null;
                                },
                                onSaved: (v) => values[i] = int.parse(v!)),
                          const SizedBox(height: 12),
                          TextFormField(
                              initialValue: categories,
                              minLines: 2,
                              maxLines: 5,
                              decoration: const InputDecoration(
                                  labelText: 'Лимиты категорий, %',
                                  hintText: 'Бургеры = 35\nНапитки = 40',
                                  helperText: 'По одной категории в строке'),
                              validator: (value) {
                                rules = [];
                                for (final line in (value ?? '').split('\n')) {
                                  if (line.trim().isEmpty) continue;
                                  final parts = line.split('=');
                                  final n =
                                      int.tryParse(parts.last.trim()) ?? 0;
                                  if (parts.length != 2 ||
                                      parts.first.trim().isEmpty ||
                                      n < 1 ||
                                      n > 100) {
                                    return 'Пример: Бургеры = 35';
                                  }
                                  rules.add(
                                      {'name': parts.first.trim(), 'limit': n});
                                }
                                return null;
                              }),
                          TextFormField(
                              initialValue: zone,
                              decoration: const InputDecoration(
                                  labelText: 'Часовой пояс ресторана'),
                              onSaved: (v) => tz = v!.trim()),
                          StatefulBuilder(
                              builder: (context, refresh) => SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Фоновый контроль'),
                                  subtitle: const Text(
                                      'Закупки и прогноз себестоимости. Push на подключённые устройства.'),
                                  value: active,
                                  onChanged: (v) => refresh(() => active = v))),
                        ]))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Отмена')),
                  FilledButton(
                      onPressed: () {
                        if (form.currentState!.validate()) {
                          form.currentState!.save();
                          Navigator.pop(context, true);
                        }
                      },
                      child: const Text('Применить'))
                ]));
    if (!mounted || ok != true) return;
    setState(() => loading = true);
    try {
      await OwnerBackend.postJson(controlPath,
          workspaceId: widget.workspace,
          departmentIds: [widget.restaurant],
          payload: {
            'version': version,
            'settings': {
              'limits': values,
              'type': choice,
              'zone': tz,
              'enabled': active,
              'categories': rules
            }
          },
          timeoutMessage: 'Проверьте сохранение настроек после обновления.');
      if (!mounted) return;
      await sync();
      if (!mounted) return;
      loading = false;
      run();
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          warning = ownerErrorMessage(
              e, 'Не удалось подтвердить сохранение. Обновите экран.');
        });
      }
    }
  }

  String fmt(dynamic number) => (number as num).toStringAsFixed(2);
  @override
  Widget build(BuildContext context) {
    final result = purchases;
    final title = Theme.of(context).textTheme.titleMedium;
    return Scaffold(
        appBar: AppBar(title: const Text('AI Контроль'), actions: [
          IconButton(
              tooltip: 'Настройки',
              onPressed: loading || version == null ? null : configure,
              icon: const Icon(Icons.tune))
        ]),
        body: ListView(padding: const EdgeInsets.all(18), children: [
          Text(widget.name, style: Theme.of(context).textTheme.headlineSmall),
          Text(type),
          if (version != null)
            Text(enabled
                ? 'Фоновый контроль включён · $zone'
                : 'Фоновый контроль выключен'),
          if (enabled && version != null)
            Text(lastRun ?? 'Ожидается первая проверка'),
          if (warning != null) Text(warning!),
          const SizedBox(height: 16),
          if (loading) const LinearProgressIndicator(),
          Text("Закупки · ${result?['day'] ?? today}", style: title),
          Text('Рост свыше ${limits.first}% • цены в валюте ресторана'),
          if (purchaseError != null) Text(purchaseError!),
          if (result != null) ...[
            Text(
                'Проверено строк: ${result['checked']}. Мало истории: ${result['insufficient']}. Пропущено: ${result['skipped']}.'),
            if ((result['alerts'] as List).isEmpty)
              Text(result['checked'] == 0
                  ? 'Нет строк для сравнения.'
                  : 'По проверенным строкам превышений нет.'),
            for (final a in result['alerts'])
              Card(
                  child: ListTile(
                      title: Text("${a['productName']}  +${fmt(a['growth'])}%"),
                      subtitle: Text(
                          "${a['storeName']} · № ${a['invoice'] ?? '—'}\n${a['kind'] == 'recent' ? 'Средняя за 30 дней' : 'Средняя за 31–45 дней до сегодня'}\n${fmt(a['base'])} → ${fmt(a['price'])} × ${a['qty']}\nРазница по строке +${fmt(a['difference'])}"))),
          ],
          const Divider(height: 34),
          Text('Прогноз себестоимости', style: title),
          const Text(
              'На порцию по продажам за 30 дней с учётом новых цен. Складская оценка не меняется.'),
          if (result?['impactError'] != null) Text(result!['impactError']),
          if (result?['impact'] case final Map impact) ...[
            Text(impact['noBasis'] == true
                ? 'Нет сопоставимых закупок.'
                : "Изменилось блюд: ${impact['count']} · Пропусков: ${impact['skipped']}"),
            for (final d in impact['dishes'])
              Card(
                  child: ListTile(
                      title: Text("${d['name']} · ${fmt(d['percent'])}%"),
                      subtitle: Text(
                          "${d['category']} · лимит ${d['limit']}%\n${fmt(d['cost'])} → ${fmt(d['projected'])} за порцию\nСредняя цена продажи ${fmt(d['price'])}"),
                      trailing: d['above'] == true
                          ? const Icon(Icons.warning_amber_rounded,
                              color: Colors.orange)
                          : null)),
          ],
          const Divider(height: 34),
          Text('Продажи · $yesterday', style: title),
          Text('К $week • пороги падения ${limits[1]}% и ${limits[2]}%'),
          if (salesError != null) Text(salesError!),
          for (final line in sales ?? <String>[])
            Padding(padding: const EdgeInsets.only(top: 10), child: Text(line)),
          const SizedBox(height: 24),
          Text('Склад · $today', style: title),
          if (stockError != null) Text(stockError!),
          if (stock != null) ...[
            Text("Отрицательные и ниже минимума: ${stock!['count']}"),
            for (final row in (stock!['rows'] as List).take(10))
              ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                      "${row['productName']} · ${row['quantity']} ${row['unit']}"),
                  subtitle: Text(
                      "${row['storeName']} · ${row['severity'] == 'NEGATIVE' ? 'Отрицательный остаток' : 'Ниже минимума'}")),
            if ((stock!['rows'] as List).length > 10)
              const Text('Показаны первые 10 позиций.'),
          ],
          OutlinedButton.icon(
              onPressed: loading
                  ? null
                  : () async {
                      setState(() => loading = true);
                      await sync();
                      if (mounted) {
                        loading = false;
                        run();
                      }
                    },
              icon: const Icon(Icons.refresh),
              label: const Text('Проверить снова')),
          const Text(
              'Продажи и склад проверяются при открытии по времени устройства.'),
        ]));
  }
}
