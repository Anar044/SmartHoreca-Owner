import 'package:flutter/material.dart';

import '../core/owner_backend.dart';
import '../core/owner_l10n.dart';
import '../core/owner_state.dart';
import '../ui/owner_components.dart';
import '../ui/owner_date_range_picker.dart';
import '../ui/owner_text.dart';

DateTime? _date(Object? value) =>
    DateTime.tryParse('${value ?? ''}')?.toLocal();

String _time(DateTime? date) {
  if (date == null) return '—';
  return '${date.hour.toString().padLeft(2, '0')}:'
      '${date.minute.toString().padLeft(2, '0')}';
}

enum _SearchBy {
  receipt('Номер чека'),
  shift('Номер смены'),
  amount('Сумма');

  const _SearchBy(this.label);
  final String label;
}

String _number(Object? value) => '${value ?? ''}'
    .trim()
    .replaceFirst(RegExp(r'^#\s*'), '')
    .replaceFirst(RegExp(r'^0+(?=\d)'), '');

int? _cents(Object? value) {
  if (value is num && value.isFinite) return (value * 100).round();
  final input = '${value ?? ''}'.trim().replaceFirst(',', '.');
  if (!RegExp(r'^-?\d{1,10}(\.\d{1,2})?$').hasMatch(input)) return null;
  return (double.parse(input) * 100).round();
}

Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};
List<Map<String, dynamic>> _rows(Object? value) =>
    value is List ? value.whereType<Map<String, dynamic>>().toList() : [];

class OwnerCashArchiveScreen extends StatefulWidget {
  final String? shiftId;
  final String? receiptNumber;
  final bool search;

  const OwnerCashArchiveScreen({
    super.key,
    this.shiftId,
    this.receiptNumber,
    this.search = false,
  });

  @override
  State<OwnerCashArchiveScreen> createState() => _OwnerCashArchiveScreenState();
}

class _OwnerCashArchiveScreenState extends State<OwnerCashArchiveScreen> {
  String? _scope;
  int _generation = 0;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  String? _inputError;
  Map<String, dynamic>? _data;
  _SearchBy _by = _SearchBy.receipt;
  late final _input = TextEditingController(text: widget.receiptNumber);
  late DateTimeRange _period = _initialPeriod();

  bool get _shift => widget.shiftId != null;

  static DateTimeRange _initialPeriod() {
    final today = DateUtils.dateOnly(DateTime.now());
    return DateTimeRange(
      start: DateTime(today.year, today.month, today.day - 13),
      end: today,
    );
  }

  static String _scopeKey(OwnerState owner) =>
      '${owner.cashCacheKey}|${owner.cacheEpoch}';

  String _tr(String label) =>
      OwnerL10n.tr(OwnerScope.of(context).language, label);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final key = _scopeKey(OwnerScope.of(context));
    if (key == _scope) return;
    _scope = key;
    ++_generation;
    _data = null;
    _error = null;
    _inputError = null;
    _loading = !widget.search;
    _loadingMore = false;
    if (widget.search) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scope == key) _load();
    });
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _editSearch() {
    _inputError = null;
    if (!widget.search) return;
    ++_generation;
    _loading = false;
    _error = null;
    _data = null;
  }

  Future<void> _pickPeriod() async {
    final period =
        await showOwnerDateRangePicker(context, initialRange: _period);
    if (!mounted || period == null) return;
    setState(() {
      _period = period;
      _editSearch();
    });
  }

  void _submitSearch() {
    final value = _input.text.trim();
    final valid = _by == _SearchBy.amount
        ? _cents(value) != null
        : RegExp(r'^\d{1,20}$').hasMatch(_number(value));
    DateTime utcDate(DateTime date) =>
        DateTime.utc(date.year, date.month, date.day);
    if (!valid ||
        utcDate(_period.end).difference(utcDate(_period.start)).inDays >= 31) {
      setState(() => _inputError = !valid
          ? (_by == _SearchBy.amount ? 'Введите сумму' : 'Введите номер')
          : 'Выберите период до 31 дня');
      return;
    }
    FocusScope.of(context).unfocus();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (more && _loadingMore) return;
    final next = _map(_data?['next']);
    final existing = _rows(_data?['shifts']);
    final owner = OwnerScope.of(context);
    final generation = ++_generation;
    final query = widget.search
        ? {
            'searchBy': _by.name,
            'q': _input.text.trim(),
            'from': OwnerState.formatDate(_period.start),
            'to': OwnerState.formatDate(_period.end),
          }
        : _shift
            ? {'shiftId': widget.shiftId!}
            : more && next.isNotEmpty
                ? {
                    'before': '${next['before']}',
                    'beforeId': '${next['beforeId']}'
                  }
                : null;
    setState(() {
      _loading = !more;
      _loadingMore = more;
      _error = null;
      _inputError = null;
    });
    try {
      final result = await OwnerBackend.getJson(
        '/api/mobile/v1/cash-archive',
        workspaceId: owner.workspaceId,
        departmentIds: owner.selectedRestaurantIds,
        query: query,
        retryTransient: false,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _data = more
            ? {
                ...result,
                'shifts': [...existing, ..._rows(result['shifts'])]
              }
            : result;
        _loading = false;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        if (!more ||
            (error is OwnerApiException &&
                (error.status == 401 || error.status == 403))) {
          _data = null;
        }
        _loading = false;
        _loadingMore = false;
        _error = ownerErrorMessage(error, 'Не удалось загрузить архив смен.');
      });
    }
  }

  Widget _searchControls() {
    final options = widget.search
        ? _SearchBy.values
        : [_SearchBy.receipt, _SearchBy.amount];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final option in options)
                ChoiceChip(
                  label: OwnerText(option.label),
                  selected: _by == option,
                  onSelected: (selected) {
                    if (!selected || _by == option) return;
                    setState(() {
                      _by = option;
                      _input.clear();
                      _editSearch();
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _input,
            keyboardType: TextInputType.numberWithOptions(
              decimal: _by == _SearchBy.amount,
              signed: _by == _SearchBy.amount,
            ),
            textInputAction:
                widget.search ? TextInputAction.search : TextInputAction.done,
            onChanged: (_) => setState(_editSearch),
            onSubmitted: widget.search ? (_) => _submitSearch() : null,
            decoration: InputDecoration(
              labelText: _tr(_by.label),
              hintText: _by == _SearchBy.amount ? '26,40' : null,
              prefixIcon: const Icon(Icons.search),
              errorText: _inputError == null ? null : _tr(_inputError!),
              suffixIcon: _input.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: _tr('Очистить поиск'),
                      onPressed: () => setState(() {
                        _input.clear();
                        _editSearch();
                      }),
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
          if (widget.search)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickPeriod,
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(ownerDisplayDateRange(_period)),
                  ),
                  FilledButton(
                    onPressed: _loading || _input.text.trim().isEmpty
                        ? null
                        : _submitSearch,
                    child: const OwnerText('Найти'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _shiftLabel(Map<String, dynamic> shift) {
    final register = '${shift['registerName'] ?? shift['departmentId'] ?? ''}';
    final number = shift['number'];
    if (number == null || '$number'.isEmpty) return register;
    return '${_tr('Смена')} №$number · $register';
  }

  void _openShift(Map<String, dynamic> shift, {String? receipt}) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => OwnerCashArchiveScreen(
        shiftId: '${shift['id']}',
        receiptNumber: receipt,
      ),
    ));
  }

  bool _matchesOrder(Map<String, dynamic> order) {
    final term = _input.text.trim();
    if (term.isEmpty) return true;
    if (_by == _SearchBy.amount) {
      final amount = _cents(term);
      return amount != null && _cents(order['amount']) == amount;
    }
    final number = _number(term);
    if (number.isEmpty) return false;
    return term == widget.receiptNumber
        ? _number(order['number']) == number
        : _number(order['number']).contains(number);
  }

  Widget _entryTile(
      Map<String, dynamic> entry, Map<String, dynamic> currentShift) {
    final shift = widget.search ? _map(entry['shift']) : currentShift;
    final order = widget.search
        ? _map(entry['order'])
        : _shift
            ? entry
            : const <String, dynamic>{};
    if (order.isNotEmpty) {
      final time = _time(_date(order['closedAt']));
      final currency = '${shift['currency'] ?? ''}';
      return Card(
        child: ListTile(
          title: Text('#${order['number']}'),
          subtitle:
              Text(widget.search ? '$time · ${_shiftLabel(shift)}' : time),
          trailing: Text('${order['amount'] ?? '—'} $currency'.trim()),
          onTap: widget.search
              ? () => _openShift(shift, receipt: '${order['number']}')
              : () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) =>
                        _ArchiveReceipt(order: entry, scope: _scope!),
                  )),
        ),
      );
    }
    final data = widget.search ? shift : entry;
    final opened = _date(data['openedAt']);
    final closed = _date(data['closedAt']);
    final openedAt =
        opened != null && closed != null && !DateUtils.isSameDay(opened, closed)
            ? '${ownerDisplayDate(opened)} ${_time(opened)}'
            : _time(opened);
    return Card(
      child: ListTile(
        title: Text(_shiftLabel(data)),
        subtitle: Text('$openedAt – ${_time(closed)}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _openShift(data),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shift = _map(_data?['shift']);
    final entries = widget.search
        ? _rows(_data?['results'])
        : _shift
            ? _rows(shift['orders']).where(_matchesOrder).toList()
            : _rows(_data?['shifts']);
    DateTime? timeOf(Map<String, dynamic> entry) {
      if (!widget.search) return _date(entry['closedAt']);
      return _date(
          _map(entry['order'])['closedAt'] ?? _map(entry['shift'])['closedAt']);
    }

    entries.sort((a, b) => (timeOf(b)?.millisecondsSinceEpoch ?? 0)
        .compareTo(timeOf(a)?.millisecondsSinceEpoch ?? 0));
    final grouped = <({String? date, Map<String, dynamic>? entry})>[];
    String? lastDate;
    if (!_loading) {
      for (final entry in entries) {
        final time = timeOf(entry);
        final date = time == null ? '' : ownerDisplayDate(time);
        if (date != lastDate) grouped.add((date: date, entry: null));
        grouped.add((date: null, entry: entry));
        lastDate = date;
      }
    }
    final filters = _shift || widget.search;
    final Widget? footer;
    if (_loading) {
      footer = const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (_error != null && _data == null) {
      footer = Column(
        children: [
          OwnerText(_error!, textAlign: TextAlign.center),
          TextButton(
              onPressed: () => _load(), child: const OwnerText('Повторить')),
        ],
      );
    } else if (_data?['moreResults'] == true) {
      footer = const Padding(
        padding: EdgeInsets.all(12),
        child: OwnerText('Сузьте период, чтобы увидеть остальные совпадения.'),
      );
    } else if (_data?['next'] != null) {
      footer = TextButton(
        onPressed: _loadingMore ? null : () => _load(more: true),
        child:
            OwnerText(_error ?? (_loadingMore ? 'Обновляем…' : 'Показать ещё')),
      );
    } else if (entries.isEmpty && (!widget.search || _data != null)) {
      footer = Padding(
        padding: const EdgeInsets.all(16),
        child: OwnerText(
          widget.search || (_shift && _input.text.isNotEmpty)
              ? 'Совпадений нет'
              : _shift
                  ? 'В архивной смене нет сохранённых заказов.'
                  : 'Для выбранных ресторанов нет сохранённых смен.',
          textAlign: TextAlign.center,
        ),
      );
    } else {
      footer = null;
    }
    return Scaffold(
      appBar: AppBar(
        title: OwnerText(widget.search
            ? 'Поиск по архиву'
            : _shift
                ? 'Заказы закрытой смены'
                : 'Архив закрытых смен'),
        actions: [
          if (!filters)
            IconButton(
              tooltip: _tr('Поиск по архиву'),
              icon: const Icon(Icons.search),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const OwnerCashArchiveScreen(search: true),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: () async {
            if (!widget.search || _data != null) await _load();
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              if (filters)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  sliver: SliverToBoxAdapter(child: _searchControls()),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16, filters ? 0 : 8, 16, 8),
                sliver: SliverList.builder(
                  itemCount: grouped.length,
                  itemBuilder: (context, index) {
                    final row = grouped[index];
                    if (row.entry != null) return _entryTile(row.entry!, shift);
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                      child: row.date!.isEmpty
                          ? const OwnerText('Дата неизвестна')
                          : Text(row.date!,
                              style: Theme.of(context).textTheme.titleSmall),
                    );
                  },
                ),
              ),
              if (footer != null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  sliver: SliverToBoxAdapter(child: footer),
                ),
            ],
          ),
        ),
      ),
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
    final items =
        (order['items'] as List? ?? []).whereType<Map<String, dynamic>>();
    final payments =
        (order['payments'] as List? ?? []).whereType<Map<String, dynamic>>();
    return Scaffold(
      appBar: AppBar(title: Text(allowed ? '#${order['number']}' : '')),
      body: !allowed
          ? const Center(child: OwnerText('Доступ изменился. Обновите данные.'))
          : OwnerScreenFrame(children: [
              const OwnerHeading('Архивный состав заказа'),
              const SizedBox(height: 10),
              if (items.isEmpty)
                const OwnerText('Состав этого заказа в архиве отсутствует.'),
              for (final item in items)
                OwnerCard(
                    child: ListTile(
                  title: Text('${item['name'] ?? '—'}'),
                  subtitle: Text('× ${item['quantity'] ?? '—'}'),
                  trailing: Text('${item['amount'] ?? '—'}'),
                )),
              if (payments.isNotEmpty) const OwnerHeading('Оплаты'),
              for (final payment in payments)
                ListTile(
                    title: Text('${payment['name']}'),
                    trailing: Text('${payment['amount'] ?? '—'}')),
            ]),
    );
  }
}
