import '../core/control_rules.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/owner_backend.dart';
import '../core/owner_state.dart';
import '../core/owner_theme.dart';
import 'control_settings.dart';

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
    final flag = change < -limit - 1e-8 ? '↓ Падение больше $limit% · ' : '';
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
      required this.name,
      required this.choose,
      this.demo = false});
  final VoidCallback? choose;
  final bool demo;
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
  List<Map<String, dynamic>> categories = [];
  int? version;
  String? lastRun;
  Map<String, dynamic> rules = {...controlDefaults};
  Map? report;
  List<Map> history = [];
  bool expanded = false;
  bool supportsReport = false;
  String? reportError;
  Future<void> loadOperations() async {
    if (!supportsReport) return;
    try {
      final result = await OwnerBackend.getJson(controlPath,
          workspaceId: widget.workspace,
          departmentIds: [widget.restaurant],
          query: {'view': 'report'},
          retryTransient: false,
          timeout: const Duration(seconds: 100));
      if (result['report'] is! Map) throw const FormatException();
      if (mounted) setState(() => report = result['report']);
    } catch (_) {
      if (mounted) {
        setState(
            () => reportError = 'Не удалось обновить дополнительные проверки.');
      }
    }
  }

  Future<void> showHistory() async {
    await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => SafeArea(
                child: ConstrainedBox(
                    constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(ctx).height * .8),
                    child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                        children: [
                          const Text('История уведомлений',
                              style: TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 12),
                          if (history.isEmpty)
                            const Text(
                                'Здесь появятся уведомления фонового контроля и ежедневные сводки.'),
                          for (final h in history)
                            ExpansionTile(
                                leading: Icon(h['seen'] == null
                                    ? Icons.mark_email_unread_outlined
                                    : Icons.drafts_outlined),
                                title: Text(h['title']),
                                subtitle: Text(
                                    DateTime.fromMillisecondsSinceEpoch(
                                            h['created'])
                                        .toString()
                                        .substring(0, 16)),
                                onExpansionChanged: (opened) async {
                                  if (!opened || h['seen'] != null) return;
                                  try {
                                    if (!widget.demo) {
                                      await OwnerBackend.postJson(controlPath,
                                          workspaceId: widget.workspace,
                                          departmentIds: [
                                            widget.restaurant
                                          ],
                                          payload: {
                                            'action': 'seen',
                                            'id': h['id']
                                          });
                                    }
                                    if (mounted) setState(() => h['seen'] = 1);
                                    if (ctx.mounted) update(() {});
                                  } catch (_) {
                                    if (mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(const SnackBar(
                                              content: Text(
                                                  'Не удалось отметить прочитанным')));
                                    }
                                  }
                                },
                                children: [
                                  Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Text(h['body']))
                                ])
                        ])))));
  }

  static const controlPath = '/api/mobile/v1/control';
  String type = types.first;
  late final String prefKey;

  bool loading = false;
  bool syncing = false;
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
    if (widget.demo) {
      version = 0;
      sample();
      return;
    }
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
    if (mounted) await refresh();
  }

  Future<void> sync() async {
    try {
      final data = await OwnerBackend.getJson(controlPath,
          workspaceId: widget.workspace,
          departmentIds: [widget.restaurant],
          retryTransient: false);
      if (!mounted) return;
      final cfg = data['settings'] as Map?;
      supportsReport = data['history'] is List;
      history = (data['history'] as List? ?? []).cast<Map>();
      rules = {
        ...controlDefaults,
        ...?(cfg?['rules'] as Map?)?.cast<String, dynamic>()
      };
      if (cfg != null) {
        limits.setAll(0, (cfg['limits'] as List).cast<int>());
        type = types.contains(cfg['type']) ? cfg['type'] : types.first;
        enabled = cfg['enabled'] == true;
        zone = cfg['zone'];
        categories = (cfg['categories'] as List).cast<Map<String, dynamic>>();
      }
      version = data['version'] as int;
      final checked = data['checked'] as int?;
      final summary = data['summary'] as Map?;
      final status = const {
        'sent': 'push отправлен',
        'quiet': 'нет новых уведомлений',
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
      report = null;
      reportError = null;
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

    await Future.wait([read(true), read(false), readStock(), loadOperations()]);
    if (mounted) setState(() => loading = false);
  }

  void sample() {
    enabled = true;
    lastRun = '2026-12-15 11:48 · без отклонений в закупках';
    today = '2026-12-15';
    yesterday = '2026-12-14';
    week = '2026-12-07';
    purchases = {
      'day': today,
      'checked': 0,
      'insufficient': 0,
      'skipped': 0,
      'alerts': [],
      'impact': {'noBasis': true, 'count': 0, 'dishes': [], 'skipped': 0}
    };
    stock = {
      'count': 4,
      'rows': [
        for (final name in ['Кола', 'Фанта', 'Кофе', 'Молоко'])
          {
            'productName': name,
            'storeName': 'Бар',
            'quantity': -3,
            'unit': 'шт.',
            'severity': 'NEGATIVE'
          }
      ]
    };
    sales = salesReview({}, 15, 10);
    supportsReport = true;
    report = {
      'digest': [
        'Итоги за 14.12',
        'Выручка · 3 280 ₼',
        'Средний чек · 20,50 ₼',
        'Склад · 4 предупреждения'
      ],
      'checks': {
        for (final e in {
          'categories': 'Категории меню',
          'cash': 'Касса',
          'writeoffs': 'Списания',
          'shortages': 'Недостачи'
        }.entries)
          e.key: {
            'title': e.value,
            'summary': 'В пределах лимита',
            'count': 0,
            'details': ['Демонстрационные данные']
          }
      }
    };
    history = [
      {
        'title': 'Склад · 4 позиции',
        'body': 'Отрицательные остатки в баре.',
        'created': DateTime(2026, 12, 15, 11, 48).millisecondsSinceEpoch
      }
    ];
  }

  Future<void> refresh() async {
    if (widget.demo || syncing || loading) return;
    setState(() => syncing = true);
    await sync();
    if (!mounted) return;
    syncing = false;
    await run();
  }

  Future<void> configure() async {
    final ok = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) => ControlSettings(
                name: widget.name,
                types: types,
                labels: labels,
                initial: {
                  'limits': limits,
                  'rules': rules,
                  'categories': categories,
                  'type': type,
                  'enabled': enabled,
                  'zone': zone
                },
                save: (settings) async {
                  if (widget.demo) {
                    setState(() {
                      enabled = settings['enabled'];
                      rules = settings['rules'];
                      type = settings['type'];
                      zone = settings['zone'];
                      limits.setAll(0, settings['limits']);
                      categories = settings['categories'];
                    });
                    return;
                  }
                  try {
                    await OwnerBackend.postJson(controlPath,
                        workspaceId: widget.workspace,
                        departmentIds: [widget.restaurant],
                        payload: {'version': version, 'settings': settings},
                        timeoutMessage:
                            'Проверьте сохранение настроек после обновления.');
                  } catch (e) {
                    throw ownerErrorMessage(e,
                        'Не удалось сохранить настройки. Повторите попытку.');
                  }
                })));
    if (mounted && ok == true) await refresh();
  }

  String fmt(num n) => n.toStringAsFixed(2).replaceAll('.', ',');
  String date(String? day) =>
      day == null || day.length != 10 ? '' : day.split('-').reversed.join('.');
  Future<void> details(String title, String caption, List<Widget> rows) =>
      showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          backgroundColor: OwnerPalette.surface(context),
          builder: (ctx) => SafeArea(
              child: ConstrainedBox(
                  constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(ctx).height * .78),
                  child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                      children: [
                        Row(children: [
                          Expanded(
                              child: Text(title,
                                  style: const TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w700))),
                          IconButton(
                              tooltip: 'Закрыть',
                              onPressed: () => Navigator.pop(ctx),
                              icon: const Icon(Icons.close))
                        ]),
                        Text(caption,
                            style: TextStyle(
                                color: OwnerPalette.muted(ctx), height: 1.45)),
                        for (final w in rows) ...[const Divider(height: 28), w]
                      ]))));

  @override
  Widget build(BuildContext context) {
    final muted = OwnerPalette.muted(context),
        accent = OwnerPalette.accent(context);
    final busy = loading || syncing;
    final p = purchases, impact = p?['impact'] as Map?;
    final alerts = (p?['alerts'] as List?) ?? [],
        dishes = (impact?['dishes'] as List?) ?? [],
        items = (stock?['rows'] as List?) ?? [];
    final nStock = (stock?['count'] as int?) ?? 0;
    final nDishes = dishes.where((d) => d['above'] == true).length;
    final nSales = sales?.where((s) => s.startsWith('↓')).length ?? 0;
    final comparable =
        sales?.where((s) => !s.contains('нет сопоставимых')).length ?? 0;
    final extra = <String, IconData>{
      'categories': Icons.pie_chart_outline,
      'writeoffs': Icons.receipt_long_outlined,
      'shortages': Icons.fact_check_outlined,
      'cash': Icons.point_of_sale_outlined
    };
    final checks = report?['checks'] as Map? ?? {};
    final sections = <_Area>[
      _Area(
          'Закупки',
          Icons.shopping_bag_outlined,
          accent,
          alerts.length,
          purchaseError,
          p == null
              ? null
              : alerts.isNotEmpty
                  ? 'Рост цены выше ${limits.first}%'
                  : p['checked'] == 0
                      ? 'Пока нет закупок для сравнения'
                      : "Проверено строк: ${p['checked']}",
          () => details(
                  'Закупки',
                  "${date(p?['day'])} · Порог роста ${limits.first}%\nПроверено: ${p?['checked']} · Мало истории: ${p?['insufficient']} · Пропущено: ${p?['skipped']}",
                  [
                    if (alerts.isEmpty)
                      Text(p?['checked'] == 0
                          ? 'Сравнение появится, когда накопятся сопоставимые закупки.'
                          : 'Превышений порога нет.'),
                    for (final a in alerts)
                      entry(a['productName'], "+${fmt(a['growth'])}%",
                          "№ ${a['invoice'] ?? '—'} · ${a['storeName']}\n${a['kind'] == 'recent' ? 'Средняя за 30 дней' : 'За 31–45 дней до закупки'} → новая цена\n${fmt(a['base'])} → ${fmt(a['price'])} × ${a['qty']}\nРазница +${fmt(a['difference'])}")
                  ])),
      _Area(
          'Себестоимость',
          Icons.restaurant_outlined,
          const Color(0xff8055ce),
          nDishes,
          purchaseError ?? p?['impactError'],
          impact == null
              ? null
              : impact['noBasis'] == true
                  ? 'Нет сопоставимых закупок'
                  : nDishes > 0
                      ? 'Прогноз выше лимита'
                      : "Изменилось блюд: ${impact['count']}",
          () => details(
                  'Себестоимость',
                  'Прогноз на порцию по продажам за 30 дней и новым ценам. Стоимость остатков не меняется.',
                  [
                    if (dishes.isEmpty)
                      Text(impact?['noBasis'] == true
                          ? 'Нужны сопоставимые закупки ингредиентов.'
                          : 'Изменений по рассчитанным блюдам нет.'),
                    if ((impact?['skipped'] ?? 0) > 0)
                      Text("Пропущено при расчёте: ${impact?['skipped']}"),
                    if ((impact?['count'] ?? 0) > dishes.length)
                      Text("Показано ${dishes.length} из ${impact?['count']}"),
                    for (final d in dishes)
                      entry(d['name'], "${fmt(d['percent'])}%",
                          "${d['category']} · лимит ${d['limit']}%\n${fmt(d['cost'])} → ${fmt(d['projected'])} за порцию\nСредняя цена продажи ${fmt(d['price'])}")
                  ])),
      _Area(
          'Продажи',
          Icons.insights_rounded,
          const Color(0xff008770),
          nSales,
          salesError,
          sales == null
              ? null
              : comparable == 0
                  ? 'Нет данных для сравнения'
                  : nSales > 0
                      ? 'Снижение выше порога'
                      : comparable == 1
                          ? 'Частичные данные'
                          : 'Выручка и средний чек',
          () => details(
              'Продажи',
              '${date(yesterday)} и ${date(week)}\nПорог снижения выручки ${limits[1]}%, среднего чека ${limits[2]}%.',
              [for (final line in sales ?? <String>[]) Text(line)])),
      _Area(
          'Склад',
          Icons.inventory_2_outlined,
          const Color(0xffbc6416),
          nStock,
          stockError,
          stock == null
              ? null
              : nStock == 0
                  ? 'Предупреждений нет'
                  : 'Остатки ниже нормы',
          () => details(
                  'Склад',
                  '${date(today)} · Отрицательные остатки и товары ниже минимума',
                  [
                    if (items.isEmpty)
                      const Text('Складских предупреждений нет.'),
                    if (nStock > items.length)
                      Text('Показано ${items.length} из $nStock'),
                    for (final row in items)
                      entry(
                          row['productName'],
                          "${row['quantity']} ${row['unit']}",
                          "${row['storeName']} · ${row['severity'] == 'NEGATIVE' ? 'Отрицательный остаток' : 'Ниже минимума'}")
                  ])),
      for (final spec in extra.entries)
        if (checks[spec.key] != null)
          _Area(
              checks[spec.key]['title'],
              spec.value,
              accent,
              checks[spec.key]['count'],
              null,
              checks[spec.key]['summary'],
              () => details(
                      checks[spec.key]['title'], checks[spec.key]['summary'], [
                    Text(switch (spec.key) {
                      'cash' => 'Сегодня',
                      'shortages' => 'Последние 7 дней',
                      _ => 'Вчера'
                    }),
                    for (final d in checks[spec.key]['details']) Text(d)
                  ])),
    ];
    final problems = sections.where((s) => s.count > 0).toList();
    final regular = sections.where((s) => s.count == 0).toList();
    Widget tile(_Area a) {
      final color = a.count > 0 ? Theme.of(context).colorScheme.error : a.color;
      final subtitle = a.error != null
          ? 'Не удалось проверить'
          : a.subtitle ?? (busy ? 'Проверяем…' : 'Нет данных');
      return ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          leading: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(13)),
              child: Icon(a.icon, color: color, size: 23)),
          title: Text(a.title,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle,
              style: TextStyle(
                  fontSize: 13, color: muted, fontWeight: FontWeight.w400)),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (a.count > 0)
              Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                      color: color.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(10)),
                  child: Text('${a.count}',
                      style: TextStyle(
                          fontSize: 15,
                          color: color,
                          fontWeight: FontWeight.bold))),
            if (a.error != null)
              Icon(Icons.info_outline, size: 18, color: muted),
            Icon(Icons.chevron_right, size: 20, color: muted)
          ]),
          onTap: a.error != null
              ? () => details(a.title, a.error!, [])
              : a.subtitle == null
                  ? null
                  : a.open);
    }

    Widget group(String title, List<_Area> rows) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 20),
          Text(title,
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Material(
              color: OwnerPalette.surface(context),
              borderRadius: BorderRadius.circular(19),
              clipBehavior: Clip.antiAlias,
              child: Column(children: [
                for (final a in rows) ...[
                  if (a != rows.first) const Divider(height: 1, indent: 72),
                  tile(a)
                ]
              ]))
        ]);
    final active = version != null && enabled;
    return RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Row(children: [
                const Expanded(
                    child: Text('AI Контроль',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 25,
                            letterSpacing: -.6))),
                IconButton(
                    tooltip: 'Обновить',
                    onPressed: busy || widget.demo ? null : refresh,
                    icon: busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.refresh)),
                IconButton(
                    tooltip: 'Настройки контроля',
                    onPressed: version == null || busy ? null : configure,
                    icon: const Icon(Icons.tune_rounded))
              ]),
              if (widget.demo) const Text('Демонстрация · данные для примера'),
              const SizedBox(height: 6),
              Material(
                  color: OwnerPalette.surface(context),
                  borderRadius: BorderRadius.circular(15),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                      leading: Icon(Icons.storefront_outlined, color: accent),
                      title: Text(widget.name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 16)),
                      trailing: widget.choose == null
                          ? null
                          : const Icon(Icons.expand_more),
                      onTap: widget.choose)),
              const SizedBox(height: 12),
              Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: const LinearGradient(
                          colors: [Color(0xff12264e), Color(0xff2047a4)],
                          end: Alignment.bottomRight)),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Icon(
                              active
                                  ? Icons.sensors_rounded
                                  : Icons.sensors_off_rounded,
                              color: active
                                  ? const Color(0xff67efc2)
                                  : Colors.white70),
                          const SizedBox(width: 9),
                          Expanded(
                              child: Text(
                                  version == null
                                      ? (syncing
                                          ? 'Загрузка настроек'
                                          : 'Статус неизвестен')
                                      : active
                                          ? 'Фоновый контроль включён'
                                          : 'Фоновый контроль выключен',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16)))
                        ]),
                        const SizedBox(height: 8),
                        Text(
                            active
                                ? 'Проверки каждые 15 минут'
                                : 'Закупки и себестоимость',
                            style: const TextStyle(
                                color: Color(0xffd5e2ff), fontSize: 13)),
                        if (active)
                          Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                  lastRun == null
                                      ? 'Ожидается первая проверка'
                                      : '${lastRun!.substring(8, 10)}.${lastRun!.substring(5, 7)} · ${lastRun!.substring(11)}',
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 13))),
                        if (!active && version != null)
                          TextButton(
                              onPressed: busy ? null : configure,
                              style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  padding: EdgeInsets.zero),
                              child: const Text('Настроить мониторинг →'))
                      ])),
              if (supportsReport)
                Row(children: [
                  Expanded(
                      child: TextButton.icon(
                          icon: const Icon(Icons.summarize_outlined),
                          label: const Text('Сводка'),
                          onPressed: report == null
                              ? null
                              : () => details('Сводка', widget.name, [
                                    for (final line in report!['digest'])
                                      Text(line)
                                  ]))),
                  Expanded(
                      child: TextButton.icon(
                          icon: Badge(
                              isLabelVisible:
                                  history.any((h) => h['seen'] == null),
                              child: const Icon(Icons.history)),
                          label: const Text('История'),
                          onPressed: showHistory)),
                ]),
              if (warning != null) Text(warning!),
              if (reportError != null) Text(reportError!),
              if (problems.isNotEmpty) group('Требуют внимания', problems),
              if (regular.isNotEmpty)
                group(problems.isEmpty ? 'Проверки' : 'Остальные проверки',
                    expanded ? regular : regular.take(3).toList()),
              if (regular.length > 3)
                TextButton.icon(
                    onPressed: () => setState(() => expanded = !expanded),
                    icon:
                        Icon(expanded ? Icons.expand_less : Icons.expand_more),
                    label: Text(expanded
                        ? 'Свернуть'
                        : 'Все проверки (${sections.length})')),
              const SizedBox(height: 14),
              Text('Для обновления потяните вниз.',
                  style: TextStyle(fontSize: 13, color: muted)),
            ]));
  }

  Widget entry(String title, String value, String description) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 10, children: [
          Text(title,
              style:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          Text(value,
              style: TextStyle(
                  color: OwnerPalette.accent(context),
                  fontWeight: FontWeight.bold))
        ]),
        const SizedBox(height: 5),
        Text(description,
            style: TextStyle(height: 1.45, color: OwnerPalette.muted(context)))
      ]);
}

class _Area {
  const _Area(this.title, this.icon, this.color, this.count, this.error,
      this.subtitle, this.open);
  final String title;
  final IconData icon;
  final Color color;
  final int count;
  final String? error, subtitle;
  final VoidCallback open;
}

class OwnerControlTab extends StatefulWidget {
  const OwnerControlTab({super.key});
  @override
  State<OwnerControlTab> createState() => _OwnerControlTabState();
}

class _OwnerControlTabState extends State<OwnerControlTab> {
  String? chosen;
  @override
  Widget build(BuildContext context) {
    final state = OwnerScope.of(context);
    final choices = state.availableRestaurants
        .where((r) =>
            !state.live || state.restaurantIdsByName[r]?.isNotEmpty == true)
        .toList();
    final selected = choices.where(state.selectedRestaurants.contains).toList();
    final name = choices.contains(chosen)
        ? chosen
        : selected.length == 1
            ? selected.single
            : choices.length == 1 || !state.live && choices.isNotEmpty
                ? choices.first
                : null;
    Widget option(String r, {bool pop = false}) => ListTile(
        leading: const Icon(Icons.storefront_outlined),
        title: Text(r),
        trailing: Icon(r == name ? Icons.check : Icons.chevron_right),
        onTap: () {
          setState(() => chosen = r);
          if (pop) Navigator.pop(context);
        });
    if (name == null) {
      return ListView(padding: const EdgeInsets.all(16), children: [
        const Text('AI Контроль',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 25)),
        const SizedBox(height: 12),
        Text(choices.isEmpty
            ? 'Нет доступных ресторанов'
            : 'Выберите ресторан для проверки'),
        for (final r in choices) option(r)
      ]);
    }
    final id = state.restaurantIdsByName[name] ?? name;
    return OwnerControl(
        key: ValueKey(
            '${state.live}:${state.workspaceId}:$id:${state.controlRevision}'),
        workspace: state.workspaceId ?? '',
        restaurant: id,
        name: name,
        demo: !state.live,
        choose: choices.length <= 1
            ? null
            : () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                builder: (_) => SafeArea(
                        child: ListView(shrinkWrap: true, children: [
                      for (final r in choices) option(r, pop: true)
                    ]))));
  }
}

Future<void> configureRestaurantControl(
    BuildContext context, OwnerState owner) async {
  final workspace = owner.workspaceId!;
  final id = owner.selectedRestaurantIds.single;
  final name = owner.selectedRestaurants.first;
  bool current() =>
      context.mounted &&
      owner.workspaceId == workspace &&
      owner.selectedRestaurantIds.length == 1 &&
      owner.selectedRestaurantIds.contains(id) &&
      owner.stage != OwnerStage.shell;
  try {
    final data = await OwnerBackend.getJson(controlEndpoint,
        workspaceId: workspace, departmentIds: [id], retryTransient: false);
    if (!context.mounted || !current()) return;
    final cfg = data['settings'] as Map?;
    final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) => ControlSettings(
                name: name,
                types: _OwnerControlState.types,
                labels: _OwnerControlState.labels,
                initial: {
                  'type': cfg?['type'] ?? 'Без шаблона',
                  'zone': cfg?['zone'] ?? 'Asia/Baku',
                  'enabled': cfg?['enabled'] == true,
                  'limits': cfg?['limits'] ?? [10, 15, 10, 35],
                  'categories': cfg?['categories'] ?? [],
                  'rules': {
                    ...controlDefaults,
                    ...?(cfg?['rules'] as Map?)?.cast<String, dynamic>()
                  }
                },
                save: (settings) async {
                  if (!current()) throw StateError('Ресторан изменился');
                  try {
                    await OwnerBackend.postJson(controlEndpoint,
                        workspaceId: workspace,
                        departmentIds: [id],
                        payload: {
                          'version': data['version'],
                          'settings': settings
                        },
                        timeoutMessage: 'Проверьте сохранение в настройках.');
                  } catch (e) {
                    throw ownerErrorMessage(
                        e, 'Не удалось сохранить настройки.');
                  }
                })));
    if (context.mounted && current() && saved == true) {
      owner.controlChanged();
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Настройки контроля сохранены')));
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text(ownerErrorMessage(e, 'Не удалось загрузить настройки.'))));
    }
  }
}
