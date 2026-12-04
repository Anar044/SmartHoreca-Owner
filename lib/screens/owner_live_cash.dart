import 'dart:async';
import 'package:flutter/material.dart';
import '../core/owner_backend.dart';
import '../core/owner_l10n.dart';
import '../core/owner_state.dart';
import '../core/owner_theme.dart';
import '../ui/owner_components.dart';
import '../ui/owner_text.dart';
import '../ui/owner_data_freshness.dart';
import 'owner_cash_archive.dart';
import 'owner_live_reports.dart';

/// POS operational cash status: uses /api/mobile/v1/cash, the same source as
/// the website's /cash endpoint.
class OwnerLiveCashScreen extends StatefulWidget {
  const OwnerLiveCashScreen({super.key});
  @override
  State<OwnerLiveCashScreen> createState() => _OwnerLiveCashScreenState();
}

class _OwnerLiveCashScreenState extends State<OwnerLiveCashScreen> {
  String scope = '';
  int _cacheEpoch = -1;
  int generation = 0;
  Completer<void>? _cashLoad;
  bool loading = true;
  double? lastLoadSeconds;
  String? error;
  Map<String, dynamic>? data;
  String filter = 'Все';
  String search = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final owner = OwnerScope.of(context);
    final key = owner.cashCacheKey;
    if (key != scope || _cacheEpoch != owner.cacheEpoch) {
      final accessChanged = key == scope &&
          _cacheEpoch >= 0 && _cacheEpoch != owner.cacheEpoch;
      _cacheEpoch = owner.cacheEpoch;
      scope = key;
      // Use a same-tenant, same-department recent snapshot when revisiting
      // Cash. Never flash previous organization data during a scope change.
      ++generation;
      _cashLoad?.complete();
      _cashLoad = null;
      data = owner.cachedResponse(key);
      error = accessChanged ? 'Доступ изменился. Обновите данные.' : null;
      loading = data == null && !accessChanged;
      if (!accessChanged && owner.cachedResponse(key,
          maxAge: const Duration(seconds: 30)) == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && scope == key) _load();
        });
      }
    }
  }

  @override
  void dispose() {
    _cashLoad?.complete();
    super.dispose();
  }

  Future<void> _load() async {
    if (_cashLoad != null) return;
    final owner = OwnerScope.of(context);
    final workspace = owner.workspaceId;
    final ids = owner.selectedRestaurantIds;
    if (workspace == null || ids.isEmpty) {
      setState(() { loading = false; error = 'Выберите рестораны.'; data = null; });
      return;
    }
    final seq = ++generation;
    final request = Completer<void>();
    _cashLoad = request;
    final watch=Stopwatch()..start();
    // Retain the last verified snapshot during a manual refresh. It is only
    // retained for the same selected restaurant scope.
    setState(() { loading = true; error = null; });
    try {
      final payload = await OwnerBackend.cash(workspaceId: workspace,
        departmentIds: ids, abortTrigger: request.future,
        onProgress: (snapshot) {
          if (!mounted || seq != generation) return;
          setState(() => data = snapshot);
        });
      if (!mounted || seq != generation) return;
      owner.rememberResponse(scope, payload);
      setState(() {
        loading = false;
        lastLoadSeconds = watch.elapsedMilliseconds / 1000;
        data = payload;
      });
    } catch (e) {
      if (!mounted || seq != generation) return;
      if (e is OwnerApiException && (e.status == 401 || e.status == 403)) {
        owner.discardUnauthorizedSnapshots();
        data = null;
      }
      if ((data?['registers'] as List?)?.isEmpty == true) data = null;
      setState(() { loading = false;
        lastLoadSeconds = watch.elapsedMilliseconds / 1000;
        error = ownerErrorMessage(e, 'Не удалось загрузить кассы.');
      });
    } finally {
      if (identical(_cashLoad, request)) _cashLoad = null;
    }
  }

  static String money(dynamic value) =>
      value is num ? '${value.toStringAsFixed(2)} AZN' : '—';

  static String lastSeen(dynamic value) {
    final raw=(value??'').toString().trim();
    if(raw.isEmpty)return 'Время связи неизвестно';
    final date=DateTime.tryParse(raw)?.toLocal();
    if(date==null)return raw;
    return '${date.day.toString().padLeft(2, '0')}.'
        '${date.month.toString().padLeft(2, '0')}.'
        '${date.year} '
        '${date.hour.toString().padLeft(2, '0')}:'
        '${date.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final state = OwnerScope.of(context);
    final registers = (data?['registers'] as List? ?? [])
      .whereType<Map<String, dynamic>>().toList();
    final pending = (data?['pendingRegisterIds'] as List? ?? []).length;
    final noResponse = (data?['noResponseCount'] as int? ?? 0) +
        (loading ? 0 : pending);
    final online = registers.where((register) => register['online'] == true).length;
    final offline = registers.where((register) => register['status'] == 'OFFLINE' ||
        (register['online'] == false && register['status'] == null)).length;
    final language = state.language;
    final counts = [
      '$online ${OwnerL10n.tr(language, 'онлайн')}',
      '$offline ${OwnerL10n.tr(language, 'офлайн')}',
      if (loading && pending > 0)
        '${OwnerL10n.tr(language, 'Ожидаем ответ от касс')} $pending',
      if (noResponse > 0) '${OwnerL10n.tr(language, 'Без ответа')} $noResponse',
    ];
    final partial = data?['partial'] == true;
    final totals = (data?['totals'] as Map?) ??
        (data?['availableTotals'] as Map?) ?? {};
    final coverageSuffix = partial ? ' (доступные кассы)' : '';
    final restaurants = <String,String>{
      for (final entry in state.restaurantIdsByName.entries)
        entry.value: entry.key
    };
    return OwnerScreenFrame(onRefresh: _load, children: [
      const OwnerHeading('Кассы', caption: 'Оперативные заказы подключённых касс', prominent: true),
      const SizedBox(height: 12),
      const OwnerRestaurantPicker(),
      const SizedBox(height: 9),
      TextButton.icon(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => const OwnerCashArchiveScreen())),
        icon: const Icon(Icons.archive_outlined),
        label: const OwnerText('Архив закрытых смен'),
      ),
      if (data != null) ...[
        OwnerDataFreshness(data: data!, updating: loading),
      ],
      if (loading && data == null)
        const OwnerCard(child: Padding(
          padding: EdgeInsets.all(24),
          child: Column(children: [
            Center(child: CircularProgressIndicator()),
            SizedBox(height: 10),
            OwnerText('Получаем данные подключённых касс…'),
          ]),
        ))
      else if (error != null && data == null)
        OwnerCard(child: Column(children: [
          const Icon(Icons.cloud_off_outlined, size: 30,
            color: OwnerPalette.error),
          const SizedBox(height: 12),
          Text(error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(onPressed: _load,
            icon: const Icon(Icons.refresh), label: const OwnerText('Повторить')),
        ]))
      else ...[
        if (data?['feedAvailable'] == false)
          const OwnerText('Не удалось получить список подключённых касс.',
            style: TextStyle(color: OwnerPalette.warning)),
        if (error != null) ...[
          const OwnerCard(child: OwnerText('Не удалось обновить данные. '
            'Ниже оставлены результаты последнего успешного запроса.',
            style: TextStyle(color: OwnerPalette.warning))),
          const SizedBox(height: 12),
        ],
        Row(children: [
          Expanded(child: OwnerMetric('Закрытые$coverageSuffix',
            money(totals['closedSum']))),
          const SizedBox(width: 10),
          Expanded(child: OwnerMetric('Открытые$coverageSuffix',
            money(totals['openSum']))),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OwnerMetric('Ожидаемая выручка$coverageSuffix',
            money(totals['expectedSum']))),
          const SizedBox(width: 10),
          Expanded(child: OwnerMetric('Всего заказов$coverageSuffix',
            (totals['totalOrders'] ?? '—').toString())),
        ]),
        const SizedBox(height: 9),
        Text(partial
          ? 'Итоги выше — только по кассам онлайн. '
            'Офлайн-снимки в них не включены.'
          : 'Текущие показатели касс онлайн.',
          style: TextStyle(fontSize: 11,
            color: OwnerPalette.muted(context))),
        const SizedBox(height: 13),
        Row(children: [
          Expanded(child: Text(counts.join(' · '),
            style: const TextStyle(fontWeight: FontWeight.bold))),
          TextButton.icon(onPressed: loading ? null : _load,
            icon: const Icon(Icons.refresh), label: const OwnerText('Обновить')),
        ]),
        const SizedBox(height: 9),
        for (final register in registers) ...[
          Builder(builder: (context) {
            final offline=register['online']==false;
            final lastSeenTime=lastSeen(register['lastSeenAt']);
            final lastFetched=DateTime.tryParse(
              '${register['lastSeenAt'] ?? data?['updatedAt'] ?? ''}');
            final statusIsStale=lastFetched==null ||
                DateTime.now().difference(lastFetched) > const Duration(seconds:90);
            return Padding(
              padding:const EdgeInsets.only(bottom:9),
              child:OwnerCard(
                onTap:()=>Navigator.push(context,MaterialPageRoute<void>(
                  builder:(_)=>_RegisterDetail(
                    register:register,
                    restaurant:restaurants[register['departmentId']?.toString()]
                      ?? 'Ресторан',
                  ))),
                child:Row(children:[
                  Icon(offline
                    ? Icons.point_of_sale_outlined
                    : Icons.point_of_sale_outlined,
                    color:offline
                      ? OwnerPalette.warning
                      : OwnerPalette.accent(context)),
                  const SizedBox(width:12),
                  Expanded(child:Column(
                    crossAxisAlignment:CrossAxisAlignment.start,
                    children:[
                      Text((register['name']??'Касса').toString(),
                        style:const TextStyle(fontWeight:FontWeight.w700)),
                      const SizedBox(height:3),
                      Text(restaurants[register['departmentId']?.toString()] ?? '—',
                        style:TextStyle(fontSize:12,color:OwnerPalette.muted(context))),
                      if(offline) ...[
                        OwnerText(switch (register['status']) {
                          'PENDING' when loading => '● Ожидаем ответ · сохранённые показатели',
                          'UNAVAILABLE' when register['connected'] == true => '● Была на связи · заказы не обновились',
                          'PENDING' || 'UNAVAILABLE' => '● Нет ответа · сохранённые показатели',
                          _ => '● Офлайн · сохранённые показатели',
                        }, style: const TextStyle(fontSize:11,color:OwnerPalette.warning)),
                        Text('Последняя связь: $lastSeenTime',
                          style:TextStyle(fontSize:11,color:OwnerPalette.muted(context))),
                      ] else
                        Text(statusIsStale
                          ?'● Был онлайн при последней загрузке'
                          :'● Онлайн (последняя проверка)',
                          style:TextStyle(fontSize:11,
                            color:statusIsStale
                              ?OwnerPalette.muted(context)
                              :OwnerPalette.green)),
                    ],
                  )),
                  Column(crossAxisAlignment:CrossAxisAlignment.end,children:[
                    Text(money((register['totals'] as Map?)?['expectedSum']),
                      style:const TextStyle(fontWeight:FontWeight.bold)),
                    Text(
                      '${(register['totals'] as Map?)?['totalOrders'] ?? '—'} заказов'
                      '${offline ? ' (снимок)' : ''}',
                      style:TextStyle(fontSize:11,
                        color:OwnerPalette.muted(context))),
                  ]),
                  const Icon(Icons.chevron_right),
                ]),
              ),
            );
          }),
        ],
        for (final item in (data?['unavailableRegisters'] as List? ?? [])
            .whereType<Map<String, dynamic>>()) ...[
          OwnerCard(child: Row(children: [
            const Icon(Icons.warning_amber_outlined,
              color: OwnerPalette.warning),
            const SizedBox(width: 10),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text((item['name'] ?? 'Касса').toString(),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('Нет ответа от кассы · ${restaurants[item['departmentId']?.toString()] ?? 'Ресторан'}',
                  style: const TextStyle(fontSize: 12)),
              ],
            )),
          ])),
          const SizedBox(height: 9),
        ],
      ],
    ]);
  }
}

class _RegisterDetail extends StatefulWidget {
  final Map<String, dynamic> register;
  final String restaurant;
  const _RegisterDetail({required this.register, required this.restaurant});
  @override
  State<_RegisterDetail> createState() => _RegisterDetailState();
}

class _RegisterDetailState extends State<_RegisterDetail> {
  String filter = 'Все';
  String search = '';

  String _time(dynamic value) {
    final raw = (value ?? '').toString().trim();
    if (raw.isEmpty) return '—';
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    final date = parsed.toLocal();
    return '${date.day.toString().padLeft(2, '0')}.'
        '${date.month.toString().padLeft(2, '0')} '
        '${date.hour.toString().padLeft(2, '0')}:'
        '${date.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final name = (widget.register['name'] ?? 'Касса').toString();
    final offline = widget.register['online'] == false;
    final orders = (widget.register['orders'] as List? ?? [])
      .whereType<Map<String, dynamic>>().where((row) {
        if (filter != 'Все' && row['status'] != filter) return false;
        if (search.isEmpty) return true;
        return [
          row['number'], row['waiter'], row['cashier'], row['table'],
          row['floor'], row['openedAt'], row['closedAt']
        ].any((v) => v.toString().toLowerCase().contains(search.toLowerCase()));
      }).toList()
      ..sort((a,b) => (b['openedAt'] ?? '').toString()
          .compareTo((a['openedAt'] ?? '').toString()));
    final totals = widget.register['totals'] as Map? ?? {};
    final pluginId = (widget.register['id'] ?? '').toString();
    final departmentId = (widget.register['departmentId'] ?? '').toString();
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: OwnerScreenFrame(children: [
        OwnerHeading(widget.restaurant,caption:offline
          ?'Сохранённое состояние на момент последнего ответа кассы'
          :'Заказы кассы • открытые и закрытые'),
        const SizedBox(height:12),
        if(offline) ...[
          OwnerCard(child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,
            children:[
              Text('Последняя связь: ${_OwnerLiveCashScreenState.lastSeen(widget.register['lastSeenAt'])}',
                style:const TextStyle(fontWeight:FontWeight.w700)),
              const SizedBox(height:6),
              const OwnerText('Значения и заказы сохранены с последнего '
                'успешного ответа кассы. Новые операции не учитываются.'),
              if(widget.register['ordersTruncated']==true)
                Text('Показаны последние ${orders.length} сохранённых записей '
                  'из ${widget.register['savedOrderCount'] ?? '—'} заказов.',
                  style:TextStyle(color:OwnerPalette.muted(context),fontSize:11)),
            ],
          )),
          const SizedBox(height:12),
        ],
        Row(children: [
          Expanded(child: OwnerMetric(
            offline?'Закрытые (снимок)':'Закрытые заказы',
            _OwnerLiveCashScreenState.money(totals['closedSum']))),
          const SizedBox(width: 10),
          Expanded(child: OwnerMetric(
            offline?'Открытые (снимок)':'Открытые заказы',
            _OwnerLiveCashScreenState.money(totals['openSum']))),
        ]),
        const SizedBox(height: 10),
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search), hintText: 'Поиск заказа, стола или зала...'),
          onChanged: (v) => setState(() => search = v.trim()),
        ),
        const SizedBox(height: 9),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final entry in [
            ('Все', 'Все'), ('Открытые', 'OPEN'), ('Закрытые', 'CLOSED'),
          ])
            ChoiceChip(label: Text(entry.$1), selected: filter == entry.$2,
              onSelected: (_) => setState(() => filter = entry.$2)),
        ]),
        const SizedBox(height: 12),
        if (orders.isEmpty) const OwnerCard(child: OwnerText('Заказы не найдены.')),
        for (final order in orders)
          Padding(padding: const EdgeInsets.only(bottom: 8),
            child: OwnerCard(
              // Audit history is stored by VPS independently of POS status.
              // An offline order opens in historical read-only mode: no live
              // detail fetch or guessed receipt positions.
              onTap: () => Navigator.push(context, MaterialPageRoute<void>(
                builder: (_) => OwnerLivePosOrderScreen(
                  order: order,
                  pluginId: pluginId,
                  departmentId: departmentId,
                  restaurant: widget.restaurant,
                  registerName: name,
                  offlineSnapshot: offline,
                ),
              )),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Заказ №${order['number']}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${order['status'] == 'OPEN' ? 'Открыт' : order['status'] == 'CLOSED' ? 'Закрыт' : order['status'] ?? 'Статус не указан'}'
                      '${(order['floor'] ?? '').toString().trim().isNotEmpty ? ' · Зал: ${order['floor']}' : ''}'
                      '${(order['table'] ?? '').toString().trim().isNotEmpty ? ' · Стол: ${order['table']}' : ''}'),
                    Text('Время открытия: ${_time(order['openedAt'])}',
                      style: TextStyle(fontSize: 11,
                        color: OwnerPalette.muted(context))),
                    Text('Время закрытия: ${_time(order['closedAt'])}',
                      style: TextStyle(fontSize: 11,
                        color: OwnerPalette.muted(context))),
                  ],
                ),
                trailing: SizedBox(
                  width: 95,
                  child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Flexible(child: Text(
                      _OwnerLiveCashScreenState.money(order['amount']),
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.bold))),
                    const Icon(Icons.chevron_right, size: 18),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
