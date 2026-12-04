import 'package:flutter/material.dart';
import '../core/owner_backend.dart';
import '../core/owner_state.dart';
import '../ui/owner_components.dart';
import '../ui/owner_text.dart';

String _archiveDate(Object? value) {
  final date = DateTime.tryParse('${value ?? ''}')?.toLocal();
  if (date == null) return '—';
  final time = TimeOfDay.fromDateTime(date);
  return '${OwnerState.formatDate(date)} '
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
}

class OwnerCashArchiveScreen extends StatefulWidget {
  final String? shiftId;
  const OwnerCashArchiveScreen({super.key, this.shiftId});

  @override
  State<OwnerCashArchiveScreen> createState() => _OwnerCashArchiveScreenState();
}

class _OwnerCashArchiveScreenState extends State<OwnerCashArchiveScreen> {
  String? _scope;
  int _generation = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  Map<String, dynamic>? _data;

  static String _scopeKey(OwnerState owner) => '${owner.cashCacheKey}|${owner.cacheEpoch}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final key = _scopeKey(OwnerScope.of(context));
    if (key == _scope) return;
    _scope = key;
    ++_generation;
    _data = null;
    _error = null;
    _loading = true;
    _loadingMore = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scope == key) _load();
    });
  }

  Future<void> _load({bool more = false}) async {
    if (more && _loadingMore) return;
    final next = _data?['next'] as Map?;
    final existing = _data?['shifts'] as List? ?? [];
    final owner = OwnerScope.of(context);
    final generation = ++_generation;
    setState(() { _loading = !more; _loadingMore = more; _error = null; });
    try {
      final result = await OwnerBackend.getJson('/api/mobile/v1/cash-archive',
        workspaceId: owner.workspaceId, departmentIds: owner.selectedRestaurantIds,
        query: widget.shiftId != null ? {'shiftId': widget.shiftId!}
          : more && next != null ? {'before': '${next['before']}', 'beforeId': '${next['beforeId']}'} : null,
        retryTransient: false);
      if (!mounted || generation != _generation) return;
      setState(() {
        _data = more ? {...result, 'shifts': [...existing, ...(result['shifts'] as List? ?? [])]} : result;
        _loading = false;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        if (!more || (error is OwnerApiException && (error.status == 401 || error.status == 403))) _data = null;
        _loading = false;
        _loadingMore = false;
        _error = ownerErrorMessage(error, 'Не удалось загрузить архив смен.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final shift = (_data?['shift'] as Map?) ?? {};
    final shifts = _data?['shifts'];
    final records = widget.shiftId == null ? shifts : shift['orders'];
    final entries = (records as List? ?? [])
        .whereType<Map<String, dynamic>>().toList();
    final extraPage = _data?['next'] != null;
    return Scaffold(
      appBar: AppBar(title: OwnerText(widget.shiftId == null ? 'Архив закрытых смен' : 'Заказы закрытой смены')),
      body: _loading ? const Center(child: CircularProgressIndicator())
        : _error != null && _data == null ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            OwnerText(_error!), TextButton(onPressed: () => _load(), child: const OwnerText('Повторить')),
          ]))
        : entries.isEmpty ? Center(child: OwnerText(widget.shiftId == null
            ? 'Для выбранных ресторанов нет сохранённых смен.' : 'В архивной смене нет сохранённых заказов.'))
        : RefreshIndicator(onRefresh: () => _load(), child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16), itemCount: entries.length + (extraPage ? 1 : 0),
            itemBuilder: (context, index) {
              if(index==entries.length){
                return TextButton(onPressed: _loadingMore ? null : () => _load(more:true),
                  child: OwnerText(_error ?? (_loadingMore ? 'Обновляем…' : 'Показать ещё')));
              }
              final entry = entries[index];
              return Card(child: widget.shiftId == null
                ? ListTile(
                    title: Text('${entry['registerName'] ?? entry['departmentId']}'),
                    subtitle: Text('${_archiveDate(entry['openedAt'])} — ${_archiveDate(entry['closedAt'])}'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => OwnerCashArchiveScreen(shiftId: '${entry['id']}'))),
                  )
                : ListTile(
                    title: Text('#${entry['number']}'),
                    subtitle: Text(_archiveDate(entry['closedAt'])),
                    trailing: Text('${entry['amount'] ?? '—'} ${shift['currency'] ?? ''}'),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => _ArchiveReceipt(order: entry, scope: _scope!))),
                  ));
            },
          )),
    );
  }
}

class _ArchiveReceipt extends StatelessWidget {
  final Map<String, dynamic> order;
  final String scope;
  const _ArchiveReceipt({required this.order, required this.scope});

  @override
  Widget build(BuildContext context) {
    final owner = OwnerScope.of(context);
    final allowed = _OwnerCashArchiveScreenState._scopeKey(owner) == scope;
    final items = (order['items'] as List? ?? []).whereType<Map<String, dynamic>>();
    final payments = (order['payments'] as List? ?? []).whereType<Map<String, dynamic>>();
    return Scaffold(
      appBar: AppBar(title: Text(allowed ? '#${order['number']}' : '')),
      body: !allowed ? const Center(child: OwnerText('Доступ изменился. Обновите данные.'))
        : OwnerScreenFrame(children: [
            const OwnerHeading('Архивный состав заказа'),
            const SizedBox(height: 10),
            if (items.isEmpty) const OwnerText('Состав этого заказа в архиве отсутствует.'),
            for (final item in items) OwnerCard(child: ListTile(
              title: Text('${item['name'] ?? '—'}'),
              subtitle: Text('× ${item['quantity'] ?? '—'}'),
              trailing: Text('${item['amount'] ?? '—'}'),
            )),
            if (payments.isNotEmpty) const OwnerHeading('Оплаты'),
            for (final payment in payments) ListTile(title: Text('${payment['name']}'),
              trailing: Text('${payment['amount'] ?? '—'}')),
          ]),
    );
  }
}
