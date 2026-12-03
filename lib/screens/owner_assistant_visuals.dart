import 'package:flutter/material.dart';
import '../core/owner_brand_text.dart';
import '../core/owner_theme.dart';
import '../ui/owner_components.dart';

/// Server-grounded chart + report, rendered ONLY from a structured
/// authenticated AI response. No data is parsed or invented from prose.
class OwnerAssistantVisuals extends StatelessWidget {
  final Map<String, dynamic>? chart;
  final List<Map<String, dynamic>> charts;
  final Map<String, dynamic>? report;
  final VoidCallback? onCopy;
  final VoidCallback? onPdf;
  final String copyTooltip;
  final String pdfTooltip;
  const OwnerAssistantVisuals({
    super.key,
    this.chart,
    this.charts = const [],
    this.report,
    this.onCopy,
    this.onPdf,
    this.copyTooltip = 'Скопировать ответ',
    this.pdfTooltip = 'Экспорт в PDF',
  });

  static Map<String, dynamic>? structured(dynamic value) {
    if (value is! Map) return null;
    return Map<String, dynamic>.from(value);
  }

  @override
  Widget build(BuildContext context) {
    final visibleCharts = charts.isNotEmpty
        ? charts.take(3).toList()
        : chart == null ? <Map<String, dynamic>>[] : [chart!];
    return Column(children: [
    for (final graph in visibleCharts) ...[
      const SizedBox(height: 9),
      OwnerCard(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _OwnerChart(graph, showNotes: report == null),
          if (onCopy != null || onPdf != null)
            _VisualActions(
              onCopy: onCopy, onPdf: onPdf,
              copyTooltip: copyTooltip, pdfTooltip: pdfTooltip,
            ),
        ],
      )),
    ],
    if (report != null) ...[
      const SizedBox(height: 9),
      OwnerCard(child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _OwnerReport(report!),
          if (onCopy != null || onPdf != null)
            _VisualActions(
              onCopy: onCopy, onPdf: onPdf,
              copyTooltip: copyTooltip, pdfTooltip: pdfTooltip,
            ),
        ],
      )),
    ],
  ]);
  }
}

class _VisualActions extends StatelessWidget {
  final VoidCallback? onCopy;
  final VoidCallback? onPdf;
  final String copyTooltip;
  final String pdfTooltip;
  const _VisualActions({
    required this.onCopy,
    required this.onPdf,
    required this.copyTooltip,
    required this.pdfTooltip,
  });

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Wrap(spacing: 2, children: [
      if (onCopy != null)
        IconButton(
          tooltip: copyTooltip,
          icon: const Icon(Icons.copy_outlined, size: 20),
          onPressed: onCopy,
        ),
      if (onPdf != null)
        IconButton(
          tooltip: pdfTooltip,
          icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
          onPressed: onPdf,
        ),
    ]),
  );
}

class _PlotPoint {
  final String label;
  final double value;
  const _PlotPoint(this.label, this.value);
}

class _OwnerChart extends StatelessWidget {
  final Map<String, dynamic> data;
  final bool showNotes;
  const _OwnerChart(this.data,{required this.showNotes});

  List<_PlotPoint> points() {
    final result=< _PlotPoint >[];
    final series=data['series'];
    if(series is! List)return result;
    for(final entry in series.take(4)){
      if(entry is! Map || entry['data'] is! List)continue;
      final prefix=series.length>1 ? '${entry['name'] ?? ''} • ' : '';
      for(final item in (entry['data'] as List).take(24)){
        if(item is! Map)continue;
        final value=item['value'];
        if(value is! num || !value.isFinite)continue;
        result.add(_PlotPoint(ownerBrandText('$prefix${item['label'] ?? '—'}'),
          value.toDouble()));
      }
    }
    return result.take(24).toList(growable:false);
  }

  @override
  Widget build(BuildContext context){
    final pointsList=points();
    final muted=TextStyle(fontSize:11,color:OwnerPalette.muted(context));
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(ownerBrandText((data['title']??'Диаграмма').toString()),
        style:const TextStyle(fontWeight:FontWeight.bold,fontSize:16)),
      if((data['subtitle']??'').toString().trim().isNotEmpty) ...[
        const SizedBox(height:4),
        Text(ownerBrandText(data['subtitle'].toString()),style:muted),
      ],
      const SizedBox(height:12),
      if(pointsList.isEmpty)
        const Text('Сервер не вернул числовые точки для диаграммы.')
      else
        OwnerRevenueDiagram(
          labelWidth:112,
          values:pointsList.map((p)=>p.value).toList(),
          labels:pointsList.map((p)=>p.label).toList(),
          valueLabels:pointsList.map((p)=>p.value.toStringAsFixed(2)).toList(),
        ),
      for(final note in (showNotes && data['notes'] is List
        ?(data['notes'] as List).take(2):<dynamic>[])) ...[
        const SizedBox(height:4),
        Text(ownerBrandText(note.toString()), style:muted),
      ],
    ]);
  }
}

class _OwnerReport extends StatefulWidget {
  final Map<String, dynamic> data;
  const _OwnerReport(this.data);

  @override
  State<_OwnerReport> createState() => _OwnerReportState();
}

class _OwnerReportState extends State<_OwnerReport> {
  static const _pageSize = 20;
  int _offset = 0;

  @override
  void didUpdateWidget(covariant _OwnerReport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.data, widget.data)) _offset = 0;
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final cols = data['columns'] is List
        ? (data['columns'] as List).take(12).toList()
        : <dynamic>[];
    final rows = data['rows'] is List
        ? (data['rows'] as List).whereType<List>().toList()
        : <List>[];
    final paged = rows.length > 45;
    final page = paged ? rows.skip(_offset).take(_pageSize).toList() : rows;
    final localizations = MaterialLocalizations.of(context);
    final notes = data['notes'] is List
        ? (data['notes'] as List).take(6).toList()
        : <dynamic>[];
    final kpis = data['kpis'] is List
        ? (data['kpis'] as List).take(8).toList()
        : <dynamic>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(ownerBrandText((data['title'] ?? 'AI Report').toString()),
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      if ((data['subtitle'] ?? '').toString().trim().isNotEmpty) ...[
        const SizedBox(height: 5),
        Text(ownerBrandText(data['subtitle'].toString()),
          style: TextStyle(color: OwnerPalette.muted(context))),
      ],
      const SizedBox(height: 10),
      for (final kpi in kpis)
        if (kpi is Map)
          Padding(padding: const EdgeInsets.only(bottom: 7),
            child: Row(children: [
              Expanded(child: Text(ownerBrandText((kpi['label'] ?? '').toString()))),
              Text(ownerBrandText((kpi['value'] ?? '').toString()),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            ])),
      if (cols.isNotEmpty) ...[
        const SizedBox(height: 8),
        if (paged)
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                tooltip: localizations.previousPageTooltip,
                onPressed: _offset == 0
                    ? null
                    : () => setState(() => _offset -= _pageSize),
                icon: const Icon(Icons.chevron_left),
              ),
              Flexible(
                child: Text(
                  '${_offset + 1}–${_offset + page.length} / ${rows.length}',
                  textAlign: TextAlign.center,
                ),
              ),
              IconButton(
                tooltip: localizations.nextPageTooltip,
                onPressed: _offset + page.length == rows.length
                    ? null
                    : () => setState(() => _offset += _pageSize),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        SingleChildScrollView(scrollDirection: Axis.horizontal,
          child: DataTable(
            horizontalMargin: 12,
            columnSpacing: 20,
            columns: [
              for (final col in cols)
                DataColumn(numeric: col is Map && col['align'] == 'right', label: Text(
                  ownerBrandText(col is Map ? (col['label'] ?? '').toString() :
                      col.toString()),
                  style: const TextStyle(fontWeight: FontWeight.bold))),
            ],
            rows: [
              for (final row in page)
                DataRow(cells: [
                  for (var i = 0; i < cols.length; i++)
                    DataCell(Text(i < row.length ? ownerBrandText(row[i].toString()) : '')),
                ]),
            ],
          ),
        ),
      ],
      if (notes.isNotEmpty) ...[
        const SizedBox(height: 7),
        Divider(color: Theme.of(context).dividerColor),
        for (final note in notes.toSet().take(3))
          Padding(padding: const EdgeInsets.only(top: 5),
            child: Text(ownerBrandText(note.toString()),
              style: TextStyle(fontSize: 12, height: 1.35,
                color: OwnerPalette.muted(context)))),
      ],
    ]);
  }
}
