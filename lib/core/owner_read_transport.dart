import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

/// Reuses the connection and coalesces only concurrent, identical GETs.
/// Completed responses are never cached here; each refresh rechecks access.
class OwnerReadTransport {
  OwnerReadTransport({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, Future<http.Response>> _pending = {};

  Future<http.Response> get(Uri uri, {
    required Map<String, String> headers,
    Duration timeout = const Duration(seconds: 50),
    bool streamReport = false,
  }) {
    final names = headers.keys.toList()..sort();
    // Includes authentication, workspace and restaurants. Never log this key.
    final key = jsonEncode([uri.toString(), timeout.inMilliseconds, streamReport, [
      for (final name in names) [name, headers[name]],
    ]]);
    final existing = _pending[key];
    if (existing != null) return existing;
    late final Future<http.Response> pending;
    final request = streamReport
        ? _report('GET', uri, headers, timeout)
        : _client.get(uri, headers: Map.of(headers)).timeout(timeout);
    pending = request.whenComplete(() {
      if (identical(_pending[key], pending)) _pending.remove(key);
    });
    _pending[key] = pending;
    return pending;
  }

  Future<http.Response> post(Uri uri, {
    required Map<String, String> headers, required String body,
    Duration timeout = const Duration(seconds: 120), bool streamReport = false,
  }) => streamReport
      ? _report('POST', uri, headers, timeout, body: body)
      : _client.post(uri, headers: headers, body: body).timeout(timeout);

  Future<http.Response> cash(Uri uri, {
    required Map<String, String> headers,
    required Future<void> abortTrigger,
    required void Function(Map<String, dynamic>) onProgress,
  }) async {
    final timeout = Completer<void>();
    final request = http.AbortableRequest('GET', uri,
      abortTrigger: Future.any([abortTrigger, timeout.future]));
    request.headers.addAll({...headers, 'X-SH-Cash-Stream': '1'});
    const idleTimeout = Duration(seconds: 80);
    try {
      final reply = await _client.send(request).timeout(idleTimeout);
      if (reply.headers['x-sh-cash-stream'] != '1') {
        return await http.Response.fromStream(reply).timeout(idleTimeout);
      }
      final registers = <String, Map<String, dynamic>>{};
      final lines = reply.stream.timeout(idleTimeout)
          .transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in lines) {
        if (line.isEmpty) continue;
        final event = jsonDecode(line);
        if (event is! Map<String, dynamic> ||
            event['data'] is! Map<String, dynamic>) {
          break;
        }
        final data = event['data'] as Map<String, dynamic>;
        switch (event['type']) {
          case 'snapshot':
            registers.clear();
            for (final register in (data['registers'] as List)
                .whereType<Map<String, dynamic>>()) {
              registers[register['id'].toString()] = register;
            }
            onProgress(data);
          case 'progress':
            final register = event['register'];
            if (register is Map<String, dynamic>) {
              final id = register['id'].toString();
              registers.remove(id);
              registers[id] = register;
            }
            onProgress({...data, 'registers': [
              ...registers.values.where((register) => register['online'] == true),
              ...registers.values.where((register) => register['online'] != true),
            ]});
          case 'complete':
          case 'error':
            return http.Response(jsonEncode(data), (event['status'] as int?) ?? 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
      }
    } on FormatException {
      // A truncated response may have delivered valid partial data already.
    } on TimeoutException {
      timeout.complete();
      rethrow;
    }
    throw http.ClientException('Incomplete cash response.', uri);
  }

  Future<http.Response> _report(
    String method, Uri uri, Map<String, String> headers, Duration timeout,
    {String? body}
  ) async {
    final request = http.Request(method, uri);
    request.headers.addAll({...headers, 'X-SH-Report-Stream': '1'});
    if (body != null) request.body = body;
    final reply = await _client.send(request).timeout(timeout);
    if (reply.headers['x-sh-report-stream'] != '1') {
      return http.Response.fromStream(reply).timeout(timeout);
    }
    final envelope = await utf8.decoder
        .bind(reply.stream.timeout(const Duration(seconds: 45))).join();
    try {
      final result = jsonDecode(envelope);
      if (result is Map && result['status'] is int && result['body'] is String) {
        return http.Response(result['body'] as String, result['status'] as int,
          headers: {'content-type': 'application/json; charset=utf-8'});
      }
    } on FormatException {
      // The last chunk is required before any report data is displayed.
    }
    throw http.ClientException('Incomplete report response.', uri);
  }

  void close() {
    _pending.clear();
    _client.close();
  }
}
